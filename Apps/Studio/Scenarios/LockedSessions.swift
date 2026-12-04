import SwiftUI
import OptiKit
import OptiInterface

/// Locking a session (OptiHoraire Pro) pins its day, time and room; « Régénérer
/// le reste » then rebuilds everything around it. Unlocking stays open to
/// everyone, so a lock made under a subscription that has ended can always
/// be undone.
enum SessionLock {
    static func title(isLocked: Bool) -> String {
        isLocked ? String(localized: "Déverrouiller la séance") : String(localized: "Verrouiller la séance")
    }

    static func systemImage(isLocked: Bool) -> String {
        isLocked ? "lock.open" : "lock"
    }

    /// Flips the lock, or returns the offer to show when locking needs Pro.
    static func toggle(_ lesson: Lesson, store: Store, entitlements: Entitlements) -> UpgradeReason? {
        let locked = store.isLocked(lesson.id)
        if !locked, !entitlements.allows(.scenarios) {
            return .capability(.scenarios)
        }
        store.setLocked(!locked, placementID: lesson.id)
        let course = lesson.courseName
        AccessibilityNotification.Announcement(
            locked
                ? String(localized: "\(course) déverrouillée.")
                : String(localized: "\(course) verrouillée\u{00A0}: elle gardera ce jour, cette heure et ce local.")).post()
        return nil
    }

    /// The grid's context menu and VoiceOver action for a lesson.
    static func action(for lesson: Lesson, store: Store, entitlements: Entitlements, offer: @escaping (UpgradeReason) -> Void) -> ScheduleAction {
        let locked = store.isLocked(lesson.id)
        return ScheduleAction(title(isLocked: locked), systemImage: systemImage(isLocked: locked)) {
            if let reason = toggle(lesson, store: store, entitlements: entitlements) {
                offer(reason)
            }
        }
    }
}

/// « Verrouillée », with the padlock: never the color alone.
struct LockBadge: View {
    var body: some View {
        StatusBadge(String(localized: "Verrouillée"), systemImage: "lock.fill", tint: .primary)
    }
}

/// In a lesson's sheet: whether it is locked, what that means, and the
/// button to change it.
struct LessonLockSection: View {
    let lesson: Lesson
    let offer: (UpgradeReason) -> Void

    @Environment(Store.self) private var store
    @Environment(Entitlements.self) private var entitlements
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let locked = store.isLocked(lesson.id)
        VStack(alignment: .leading, spacing: 12) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(locked ? String(localized: "Séance verrouillée") : String(localized: "Séance libre"))
                        .font(.headline)
                    Text(locked
                         ? String(localized: "Elle garde ce jour, cette heure et ce local quand vous régénérez le reste de l’horaire.")
                         : String(localized: "Verrouillez-la pour la garder en place quand vous régénérez le reste de l’horaire."))
                        .font(.subheadline)
                        .foregroundStyle(Palette.secondaryStyle)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } icon: {
                Image(systemName: locked ? "lock.fill" : "lock.open")
            }
            .accessibilityElement(children: .combine)

            Button {
                if let reason = SessionLock.toggle(lesson, store: store, entitlements: entitlements) {
                    offer(reason)
                }
            } label: {
                Label(SessionLock.title(isLocked: locked), systemImage: SessionLock.systemImage(isLocked: locked))
                    .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil)
            }
            .buttonStyle(.bordered)
            #if !os(macOS)
            .controlSize(.large)
            #endif
            .accessibilityHint(!locked && !entitlements.allows(.scenarios)
                               ? String(localized: "Fait partie d’OptiHoraire Pro\u{00A0}: ouvre l’offre.")
                               : "")
            .accessibilityInputLabels([locked ? Text("Déverrouiller") : Text("Verrouiller")])
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { CardSurface() }
    }
}

/// The locked sessions of the scenario on display, each with a button to
/// free it, and « Tout déverrouiller ».
struct LockedLessonsCard: View {
    let lessons: [Lesson]

    @Environment(Store.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text("\(lessons.count) séances verrouillées")
            } icon: {
                Image(systemName: "lock.fill")
            }
            .font(.headline)
            .accessibilityAddTraits(.isHeader)

            Text("Elles restent en place quand vous régénérez le reste.")
                .font(.subheadline)
                .foregroundStyle(Palette.secondaryStyle)
                .fixedSize(horizontal: false, vertical: true)

            ForEach(lessons) { lesson in
                row(lesson)
            }

            if lessons.count > 1 {
                Button("Tout déverrouiller", systemImage: "lock.open") {
                    store.unlockAll()
                    AccessibilityNotification.Announcement(String(localized: "Toutes les séances sont déverrouillées.")).post()
                }
                .buttonStyle(.borderless)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { CardSurface() }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func row(_ lesson: Lesson) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        layout {
            VStack(alignment: .leading, spacing: 1) {
                Text(lesson.courseName)
                    .font(.subheadline.weight(.semibold))
                Text("\(Week.dayNames[lesson.day]) · \(lesson.timeRange) · \(lesson.roomName)")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Palette.secondaryStyle)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(lesson.spokenDescription()), \(String(localized: "verrouillée"))")
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            Button("Déverrouiller") {
                store.setLocked(false, placementID: lesson.id)
                AccessibilityNotification.Announcement(String(localized: "\(lesson.courseName) déverrouillée.")).post()
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Déverrouiller \(lesson.courseName), \(SpokenTime.day(lesson.day))")
            .accessibilityInputLabels([Text("Déverrouiller \(lesson.courseName)")])
        }
    }
}

/// An opaque card with Reduce Transparency, outlined with Increase Contrast.
struct CardSurface: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        ZStack {
            if reduceTransparency {
                shape.fill(Palette.opaqueSurface)
            } else {
                shape.fill(.fill.quinary)
            }
            if reduceTransparency || contrast == .increased {
                shape.strokeBorder(.separator, lineWidth: 1)
            }
        }
    }
}
