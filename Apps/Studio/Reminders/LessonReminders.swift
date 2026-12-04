import Foundation
import SwiftUI
import UserNotifications
import OptiKit
import OptiInterface

// Rappels avant les cours (gratuit pour tous) : une notification locale
// quelques minutes avant chaque séance à venir, cours de l’horaire généré ou
// événement de l’emploi du temps, selon le mode (`Library.occurrences`).
//
// iOS garde au plus 64 notifications en attente par app : on planifie une
// fenêtre glissante des 7 prochains jours (60 rappels au plus), recalculée
// quand la bibliothèque, le mode, la portée ou les réglages changent, et au
// retour au premier plan.
//
// Sur Apple Watch, les notifications de l’iPhone se relaient d’elles-mêmes :
// rien n’est planifié sur la montre. Pas d’Apple TV.
//
// Les appels au centre de notifications passent par les variantes à
// fonction de rappel : seules des valeurs `Sendable` (identifiants, états)
// traversent les frontières d’isolation.

nonisolated enum LessonReminders {
    /// Clés des réglages (UserDefaults de l’appareil : chaque appareil
    /// choisit s’il sonne).
    static let enabledKey = "rappels.actifs"
    static let leadKey = "rappels.delai"
    static let timeSensitiveKey = "rappels.urgents"

    /// Délais proposés, en minutes.
    static let leads = [5, 10, 15, 30]
    static let defaultLead = 10

    /// La fenêtre planifiée, en jours, et le plafond sous la limite de 64.
    static let windowDays = 7
    static let maximumPending = 60

    private static let identifierPrefix = "rappel-seance."
    private static let threadIdentifier = "rappels-seances"

    struct Settings: Equatable, Sendable {
        var isEnabled: Bool
        var lead: Int
        var isTimeSensitive: Bool
    }

    /// Un délai valide : une valeur inconnue (ancienne version) revient au
    /// délai par défaut.
    static func validLead(_ minutes: Int) -> Int {
        leads.contains(minutes) ? minutes : defaultLead
    }

    // MARK: Planification

    /// Remplace les rappels en attente par ceux de la fenêtre à venir. Rappels
    /// désactivés ou notifications refusées : retire simplement les anciens.
    static func reschedule(_ occurrences: [Occurrence], settings: Settings, now: Date = .now) async {
        var requests: [UNNotificationRequest] = []
        if settings.isEnabled, await isAuthorized() {
            requests = makeRequests(for: occurrences, settings: settings, now: now)
        }
        let stale = await pendingIdentifiers()
        // Une planification plus récente a pris le relais.
        guard !Task.isCancelled else { return }
        let center = UNUserNotificationCenter.current()
        if !stale.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: stale)
        }
        for request in requests {
            // Même identifiant : la demande remplace l’ancienne.
            center.add(request, withCompletionHandler: nil)
        }
    }

    static func makeRequests(
        for occurrences: [Occurrence],
        settings: Settings,
        now: Date,
        calendar: Calendar = .current
    ) -> [UNNotificationRequest] {
        let lead = validLead(settings.lead)
        let horizon = calendar.date(byAdding: .day, value: windowDays, to: now) ?? now
        var result: [UNNotificationRequest] = []
        // `occurrences` arrive triées par début : les plus proches d’abord.
        for occurrence in occurrences {
            guard result.count < maximumPending else { break }
            guard occurrence.start <= horizon,
                  let fire = calendar.date(byAdding: .minute, value: -lead, to: occurrence.start),
                  fire > now
            else { continue }

            let content = UNMutableNotificationContent()
            content.title = lead == 1 ? "Dans 1\u{00A0}minute" : "Dans \(lead)\u{00A0}minutes"
            content.body = message(for: occurrence, calendar: calendar)
            content.sound = .default
            content.threadIdentifier = threadIdentifier
            content.interruptionLevel = settings.isTimeSensitive ? .timeSensitive : .active

            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            let identifier = identifierPrefix + occurrence.id + "." + String(Int(occurrence.start.timeIntervalSince1970))
            result.append(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
        }
        return result
    }

    /// « Chimie à 8 h 30, local C-305 » ; un événement d’agenda garde son
    /// lieu tel quel (« Réunion à 13 h, Bibliothèque »).
    static func message(for occurrence: Occurrence, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: occurrence.start)
        let clock = SpokenTime.clock((parts.hour ?? 0) * 60 + (parts.minute ?? 0))
        var text = "\(occurrence.title) à \(clock)"
        let place = occurrence.place.trimmingCharacters(in: .whitespacesAndNewlines)
        if !place.isEmpty {
            if case .course = occurrence.tint {
                text += ", local \(place)"
            } else {
                text += ", \(place)"
            }
        }
        return text
    }

    // MARK: Autorisation

    /// Demande la permission (alerte et son). Appelée seulement quand
    /// l’utilisateur active les rappels, jamais au lancement.
    static func requestAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
                continuation.resume(returning: granted)
            }
        }
    }

    static func authorizationStatus() async -> UNAuthorizationStatus {
        await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().getNotificationSettings { settings in
                continuation.resume(returning: settings.authorizationStatus)
            }
        }
    }

    static func isAuthorized() async -> Bool {
        let status = await authorizationStatus()
        return status == .authorized || status == .provisional
    }

    /// Les rappels d’OptiHoraire en attente (et eux seuls).
    private static func pendingIdentifiers() async -> [String] {
        await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().getPendingNotificationRequests { requests in
                let identifiers = requests
                    .map { $0.identifier }
                    .filter { $0.hasPrefix(LessonReminders.identifierPrefix) }
                continuation.resume(returning: identifiers)
            }
        }
    }
}

// MARK: - Replanification automatique

/// Ce qui change la fenêtre planifiée.
private nonisolated struct ReminderInputs: Equatable, Sendable {
    var modifiedAt: Date
    var mode: AppMode?
    var scope: Scope
    var settings: LessonReminders.Settings
    var isActive: Bool
}

/// Replanifie les rappels quand la bibliothèque, le mode, la portée ou les
/// réglages changent, et au retour au premier plan (le jour a pu changer).
/// `task(id:)` annule la planification précédente si une autre arrive.
private struct LessonReminderScheduler: ViewModifier {
    @Environment(Store.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(LessonReminders.enabledKey) private var isEnabled = false
    @AppStorage(LessonReminders.leadKey) private var lead = LessonReminders.defaultLead
    @AppStorage(LessonReminders.timeSensitiveKey) private var isTimeSensitive = false

    func body(content: Content) -> some View {
        content.task(id: inputs) {
            guard !ScreenshotSupport.isActive else { return }
            let current = inputs
            let occurrences = current.settings.isEnabled
                ? store.library.occurrences(
                    from: .now, days: LessonReminders.windowDays + 1,
                    scope: current.scope, mode: current.mode)
                : []
            await LessonReminders.reschedule(occurrences, settings: current.settings)
        }
    }

    private var inputs: ReminderInputs {
        ReminderInputs(
            modifiedAt: store.library.modifiedAt,
            mode: store.mode,
            scope: store.scope,
            settings: LessonReminders.Settings(
                isEnabled: isEnabled,
                lead: LessonReminders.validLead(lead),
                isTimeSensitive: isTimeSensitive),
            isActive: scenePhase == .active)
    }
}

extension View {
    /// Garde les rappels avant les cours à jour. À poser une fois, à la
    /// racine de l’app (RootView).
    func lessonReminders() -> some View {
        modifier(LessonReminderScheduler())
    }
}
