import SwiftUI
import OptiKit
import OptiInterface
#if os(iOS) && canImport(ActivityKit)
import ActivityKit
import UIKit
#endif

// Activité en direct pendant les cours (OptiHoraire Plus), iPhone seulement.
// Sans serveur ni push ActivityKit : l’app démarre l’activité quand elle est
// au premier plan peu avant ou pendant une séance, la met à jour à chaque
// retour au premier plan et à chaque changement de séance tant qu’elle y
// reste, et la termine quand la journée est finie. Entre-temps, les vues
// tiennent seules : minuteries du système et `staleDate` (voir
// Apps/Shared/LessonActivityAttributes.swift).

extension View {
    /// Garde l’activité en direct à jour. À poser une fois, à la racine de
    /// l’app (RootView). Sans effet ailleurs que sur iPhone.
    func lessonLiveActivity() -> some View {
        #if os(iOS) && canImport(ActivityKit)
        modifier(LessonActivityUpdater())
        #else
        self
        #endif
    }
}

/// Le réglage, partagé par le contrôleur et la section des Réglages.
nonisolated enum LessonActivityPreference {
    static let enabledKey = "activiteEnDirect"
    /// Démarrer au plus tôt ce délai avant la première séance à venir.
    static let lead: TimeInterval = 30 * 60
}

#if os(iOS) && canImport(ActivityKit)

/// Démarre, met à jour et termine l’activité. Une seule à la fois.
enum LessonActivityController {
    typealias Item = LessonActivityAttributes.Item
    typealias State = LessonActivityAttributes.ContentState

    nonisolated enum Access: Equatable, Sendable {
        case allowed, denied
        /// Lecture des droits en cours, au lancement : on ne touche à rien.
        case unknown
    }

    /// Les activités en direct existent-elles sur cet appareil ? (iPhone ;
    /// l’iPad n’en affiche pas.)
    static var isSupportedDevice: Bool {
        UIDevice.current.userInterfaceIdiom == .phone
    }

    /// Ce qu’il faut montrer maintenant, et quand y revenir.
    struct Plan {
        var state: State?
        var staleDate: Date?
        /// Assez près d’une séance pour démarrer une nouvelle activité.
        var shouldStart: Bool
        /// Prochain moment où l’affichage change (fin, début, approche).
        var wake: Date?

        init(store: Store, now: Date) {
            let items = store.library.remaining(on: now, scope: store.scope, mode: store.mode)
            let palette = Palette(store.dataset)
            func item(_ occurrence: Occurrence) -> Item {
                let slot: Int
                let isCourse: Bool
                switch occurrence.tint {
                case .course(let name):
                    slot = palette.index(for: name)
                    isCourse = true
                case .calendar(let index):
                    slot = index
                    isCourse = false
                }
                return Item(
                    title: occurrence.title, place: occurrence.place,
                    start: occurrence.start, end: occurrence.end,
                    colorSlot: slot, isCourse: isCourse)
            }
            let current = items.first { $0.start <= now }
            let next = items.first { $0.start > now && $0.id != current?.id }
            guard current != nil || next != nil else {
                // Journée terminée.
                state = nil
                staleDate = nil
                shouldStart = false
                wake = nil
                return
            }
            state = State(current: current.map(item), next: next.map(item), updatedAt: now)
            staleDate = current?.end ?? next?.start
            if current != nil {
                shouldStart = true
                wake = staleDate
            } else if let next {
                let approach = next.start.addingTimeInterval(-LessonActivityPreference.lead)
                shouldStart = approach <= now
                wake = shouldStart ? next.start : approach
            } else {
                shouldStart = false
                wake = nil
            }
        }
    }

    /// Met l’activité en accord avec l’horaire. Rend le prochain moment où
    /// revenir (nil : rien à suivre aujourd’hui).
    @discardableResult
    static func refresh(store: Store, access: Access, isEnabled: Bool, now: Date = .now) async -> Date? {
        guard access != .unknown, isSupportedDevice else { return nil }
        let running = Activity<LessonActivityAttributes>.activities.filter {
            $0.activityState != .ended && $0.activityState != .dismissed
        }
        guard access == .allowed, isEnabled, ActivityAuthorizationInfo().areActivitiesEnabled else {
            await endAll()
            return nil
        }
        let plan = Plan(store: store, now: now)
        guard let state = plan.state else {
            await endAll()
            return nil
        }
        let content = ActivityContent(state: state, staleDate: plan.staleDate)
        if let activity = running.first {
            let keptID = activity.id
            let extraIDs = running.dropFirst().map(\.id)
            let shown = activity.content
            let needsUpdate = !shown.state.showsSameItems(as: state) || shown.staleDate != plan.staleDate
            for id in extraIDs {
                await end(id: id)
            }
            if needsUpdate {
                await update(id: keptID, with: content)
            }
        } else if plan.shouldStart {
            // Refus possibles (activités coupées, trop d’activités) : sans
            // conséquence, l’horaire reste dans l’app et les widgets.
            _ = try? Activity<LessonActivityAttributes>.request(
                attributes: LessonActivityAttributes(), content: content, pushType: nil)
        }
        return plan.wake
    }

    /// Termine toute activité en cours (réglage coupé, fin de journée, fin
    /// de l’abonnement).
    static func endAll() async {
        for activity in Activity<LessonActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    // `Activity` is not Sendable: each call looks the activity up afresh,
    // so the value handed to ActivityKit belongs to nobody else.

    private static func end(id: String) async {
        for activity in Activity<LessonActivityAttributes>.activities where activity.id == id {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    private static func update(id: String, with content: ActivityContent<LessonActivityAttributes.ContentState>) async {
        for activity in Activity<LessonActivityAttributes>.activities where activity.id == id {
            await activity.update(content)
        }
    }
}

/// Ce qui change l’activité.
private nonisolated struct LessonActivityInputs: Equatable, Sendable {
    var modifiedAt: Date
    var mode: AppMode?
    var scope: Scope
    var isEnabled: Bool
    var access: LessonActivityController.Access
    var isActive: Bool
}

/// Au premier plan : met l’activité à jour, puis revient à chaque fin,
/// début ou approche de séance tant que l’app reste ouverte. `task(id:)`
/// recommence dès qu’une entrée change (données, réglage, abonnement).
private struct LessonActivityUpdater: ViewModifier {
    @Environment(Store.self) private var store
    @Environment(Entitlements.self) private var entitlements
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(LessonActivityPreference.enabledKey) private var isEnabled = false

    func body(content: Content) -> some View {
        content.task(id: inputs) {
            let current = inputs
            // En arrière-plan, l’activité reste telle quelle : ses
            // minuteries et sa date de péremption suffisent.
            guard current.isActive, !ScreenshotSupport.isActive else { return }
            while !Task.isCancelled {
                let wake = await LessonActivityController.refresh(
                    store: store, access: current.access, isEnabled: current.isEnabled)
                guard let wake else { return }
                let delay = max(wake.timeIntervalSinceNow, 1) + 1
                do {
                    try await Task.sleep(for: .seconds(delay))
                } catch {
                    return
                }
            }
        }
    }

    private var inputs: LessonActivityInputs {
        LessonActivityInputs(
            modifiedAt: store.library.modifiedAt,
            mode: store.mode,
            scope: store.scope,
            isEnabled: isEnabled,
            access: access,
            isActive: scenePhase == .active)
    }

    private var access: LessonActivityController.Access {
        switch entitlements.status {
        case .checking: .unknown
        case .free, .subscribed: entitlements.allows(.liveActivity) ? .allowed : .denied
        }
    }
}
#endif
