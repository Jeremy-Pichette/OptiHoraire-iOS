import SwiftUI
import UserNotifications
import OptiKit
import OptiInterface

// Rappels de devoirs et d’examens (OptiHoraire Plus) : la veille à une heure
// choisie et/ou le jour même, pour chaque travail non fait. Ils partagent la
// fenêtre de 7 jours et le plafond de notifications des rappels de cours
// (`LessonReminders.reschedule`), qui les planifie avec eux.

nonisolated enum AssignmentReminders {
    /// Clés des réglages (UserDefaults de l’appareil).
    static let enabledKey = "devoirs.rappels.actifs"
    static let eveKey = "devoirs.rappels.veille"
    static let eveTimeKey = "devoirs.rappels.veille.heure"
    static let sameDayKey = "devoirs.rappels.jour"
    static let sameDayTimeKey = "devoirs.rappels.jour.heure"

    /// Minutes depuis minuit.
    static let defaultEveTime = 19 * 60
    static let defaultSameDayTime = 7 * 60
    /// Heures proposées : chaque demi-heure de 6 h à 23 h.
    static let times = Array(stride(from: 6 * 60, through: 23 * 60, by: 30))

    static let identifierPrefix = "rappel-devoir."
    static let threadIdentifier = "rappels-devoirs"

    struct Settings: Equatable, Sendable {
        var isEnabled: Bool
        var remindsEve: Bool
        var eveTime: Int
        var remindsSameDay: Bool
        var sameDayTime: Int
    }

    /// Un rappel prêt à planifier : des valeurs seulement, pour traverser
    /// les frontières d’isolation.
    struct Item: Equatable, Sendable {
        var identifier: String
        var fire: Date
        var title: String
        var body: String
    }

    /// Une heure valide : une valeur inconnue revient à l’heure par défaut.
    static func validTime(_ minute: Int, default fallback: Int) -> Int {
        times.contains(minute) ? minute : fallback
    }

    /// Les rappels à venir des travaux non faits. Le plafond commun et la
    /// fenêtre de 7 jours s’appliquent ensuite, avec les rappels de cours.
    static func items(
        for library: Library,
        settings: Settings,
        now: Date,
        calendar: Calendar = .current
    ) -> [Item] {
        guard settings.isEnabled, settings.remindsEve || settings.remindsSameDay else { return [] }
        var result: [Item] = []
        for assignment in library.pendingAssignments() where assignment.due > now {
            let day = calendar.startOfDay(for: assignment.due)
            let course = library.assignmentCourse(assignment.courseID)?.name
            if settings.remindsEve,
               let eve = calendar.date(byAdding: .day, value: -1, to: day),
               let fire = calendar.date(byAdding: .minute, value: settings.eveTime, to: eve),
               fire > now, fire < assignment.due {
                result.append(Item(
                    identifier: identifierPrefix + assignment.id.uuidString + ".veille",
                    fire: fire,
                    title: title(for: assignment.kind, tomorrow: true),
                    body: body(for: assignment, course: course, calendar: calendar)))
            }
            if settings.remindsSameDay,
               let fire = calendar.date(byAdding: .minute, value: settings.sameDayTime, to: day),
               fire > now, fire < assignment.due {
                result.append(Item(
                    identifier: identifierPrefix + assignment.id.uuidString + ".jour",
                    fire: fire,
                    title: title(for: assignment.kind, tomorrow: false),
                    body: body(for: assignment, course: course, calendar: calendar)))
            }
        }
        return result.sorted { $0.fire < $1.fire }
    }

    /// « Examen demain », « À remettre aujourd’hui »… Localisé au moment
    /// de planifier, dans la langue de l’appareil.
    static func title(for kind: Assignment.Kind, tomorrow: Bool) -> String {
        switch (kind, tomorrow) {
        case (.exam, true): String(localized: "Examen demain")
        case (.exam, false): String(localized: "Examen aujourd’hui")
        case (.reading, true): String(localized: "Lecture pour demain")
        case (.reading, false): String(localized: "Lecture pour aujourd’hui")
        case (.homework, true), (.project, true): String(localized: "À remettre demain")
        case (.homework, false), (.project, false): String(localized: "À remettre aujourd’hui")
        }
    }

    /// « Rapport de labo, Chimie, à 23 h 59 » (« at 11:59 PM » en anglais).
    static func body(for assignment: Assignment, course: String?, calendar: Calendar = .current) -> String {
        let title = assignment.title
        let time = assignment.due.formatted(
            Date.FormatStyle(date: .omitted, time: .shortened, calendar: calendar, timeZone: calendar.timeZone))
        if let course, !course.isEmpty {
            return String(localized: "\(title), \(course), à \(time)", comment: "Rappel de devoir : titre, cours, heure de remise")
        }
        return String(localized: "\(title), à \(time)", comment: "Rappel de devoir : titre, heure de remise")
    }

    /// Une heure de la liste (minutes depuis minuit), au format de l’appareil.
    static func timeLabel(_ minute: Int, calendar: Calendar = .current) -> String {
        let day = calendar.startOfDay(for: .now)
        guard let date = calendar.date(byAdding: .minute, value: minute, to: day) else { return "" }
        return date.formatted(
            Date.FormatStyle(date: .omitted, time: .shortened, calendar: calendar, timeZone: calendar.timeZone))
    }
}

// MARK: - Réglages

/// La section « Rappels de devoirs » des Réglages. Réservée à OptiHoraire
/// Plus : sans abonnement, l’interrupteur ouvre l’offre par `offer` (l’écran
/// hôte porte `.upgradeOffer($offer)`). La permission n’est demandée qu’au
/// moment où l’utilisateur active les rappels.
struct AssignmentReminderSettingsSection: View {
    @Binding var offer: UpgradeReason?

    @Environment(Entitlements.self) private var entitlements
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AssignmentReminders.enabledKey) private var isEnabled = false
    @AppStorage(AssignmentReminders.eveKey) private var remindsEve = true
    @AppStorage(AssignmentReminders.eveTimeKey) private var eveTime = AssignmentReminders.defaultEveTime
    @AppStorage(AssignmentReminders.sameDayKey) private var remindsSameDay = false
    @AppStorage(AssignmentReminders.sameDayTimeKey) private var sameDayTime = AssignmentReminders.defaultSameDayTime
    @State private var status: UNAuthorizationStatus?
    @State private var isRequesting = false

    var body: some View {
        Section {
            Toggle(isOn: enabledBinding) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Rappels de devoirs et d’examens", systemImage: "checklist")
                    if !isAllowed {
                        Text(Capability.assignments.minimumTier.title)
                            .font(.caption)
                            .foregroundStyle(Palette.secondaryStyle)
                    }
                }
            }
            .disabled(isRequesting)
            .accessibilityHint(isAllowed
                ? String(localized: "Une notification avant chaque travail à remettre ou examen.")
                : String(localized: "Demande \(Capability.assignments.minimumTier.title). Ouvre l’offre."))
            .accessibilityInputLabels([Text("Rappels de devoirs"), Text("Rappels d’examens")])
            .task { await refreshStatus() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    Task { await refreshStatus() }
                }
            }

            if isEnabled, isAllowed, status != .denied {
                Toggle("La veille", isOn: $remindsEve)
                    .accessibilityInputLabels([Text("La veille"), Text("Rappel la veille")])
                if remindsEve {
                    timePicker("Heure, la veille", selection: eveBinding)
                        .accessibilityInputLabels([Text("Heure de la veille")])
                }
                Toggle("Le jour même", isOn: $remindsSameDay)
                    .accessibilityInputLabels([Text("Le jour même"), Text("Rappel le jour même")])
                if remindsSameDay {
                    timePicker("Heure, le jour même", selection: sameDayBinding)
                        .accessibilityInputLabels([Text("Heure du jour même")])
                }
            }
        } header: {
            Text("Rappels de devoirs")
        } footer: {
            Text(footer)
        }
    }

    private func timePicker(_ title: LocalizedStringKey, selection: Binding<Int>) -> some View {
        Picker(selection: selection) {
            ForEach(AssignmentReminders.times, id: \.self) { minute in
                Text(AssignmentReminders.timeLabel(minute)).tag(minute)
            }
        } label: {
            Label(title, systemImage: "clock")
        }
    }

    private var isAllowed: Bool { entitlements.allows(.assignments) }

    private var footer: String {
        if !isAllowed {
            return String(localized: "Recevez un rappel la veille ou le jour même de chaque remise et de chaque examen, avec OptiHoraire Plus.")
        }
        if status == .denied, isEnabled {
            return String(localized: "Les notifications d’OptiHoraire sont désactivées dans les réglages du système.")
        }
        if isEnabled, !remindsEve, !remindsSameDay {
            return String(localized: "Choisissez la veille, le jour même ou les deux pour recevoir des rappels.")
        }
        let days = LessonReminders.windowDays
        return String(localized: "Pour chaque travail non fait des \(days)\u{00A0}prochains jours. Les rappels de cours et de devoirs partagent la limite de notifications du système\u{00A0}: les plus proches passent d’abord.")
    }

    private var enabledBinding: Binding<Bool> {
        Binding {
            isEnabled && isAllowed && status != .denied
        } set: { on in
            if on, !isAllowed {
                offer = .capability(.assignments)
            } else if on {
                Task { await enable() }
            } else {
                isEnabled = false
            }
        }
    }

    private var eveBinding: Binding<Int> {
        Binding {
            AssignmentReminders.validTime(eveTime, default: AssignmentReminders.defaultEveTime)
        } set: { eveTime = $0 }
    }

    private var sameDayBinding: Binding<Int> {
        Binding {
            AssignmentReminders.validTime(sameDayTime, default: AssignmentReminders.defaultSameDayTime)
        } set: { sameDayTime = $0 }
    }

    private func enable() async {
        isRequesting = true
        let granted = await LessonReminders.requestAuthorization()
        status = await LessonReminders.authorizationStatus()
        isRequesting = false
        isEnabled = granted
        Spoken.announce(granted
            ? String(localized: "Rappels de devoirs activés.")
            : String(localized: "Les notifications sont désactivées pour OptiHoraire."))
    }

    private func refreshStatus() async {
        status = await LessonReminders.authorizationStatus()
    }
}
