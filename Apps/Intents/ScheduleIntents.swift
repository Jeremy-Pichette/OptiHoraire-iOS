import AppIntents
import OptiKit

/// What Siri can answer without opening the app. App Intents is also the
/// way into Siri AI (iOS 27.3 and later) and into Shortcuts and Spotlight.

nonisolated struct NextLessonIntent: AppIntent {
    static let title: LocalizedStringResource = "Prochain cours"
    static let description = IntentDescription("Indique le cours en cours ou le suivant, avec son local et son heure.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let library = LibraryStore.load() ?? Library()
        let lessons = library.lessons(for: LibraryStore.scope)
        let now = Date.now
        guard let next = Agenda.next(after: now, in: lessons) else {
            return .result(dialog: "Aucun horaire n’a encore été généré dans OptiHoraire.")
        }
        let lesson = next.lesson
        if next.isNow {
            return .result(dialog: "\(lesson.courseName) est en cours en \(lesson.roomName), jusqu’à \(Week.time(atSlot: lesson.end)).")
        }
        let day = lesson.day == Agenda.weekday(of: now) ? "aujourd’hui" : Week.dayNames[lesson.day].lowercased()
        return .result(dialog: "Prochain cours : \(lesson.courseName), \(day) à \(Week.time(atSlot: lesson.start)), en \(lesson.roomName).")
    }
}

nonisolated struct TodayIntent: AppIntent {
    static let title: LocalizedStringResource = "Cours d’aujourd’hui"
    static let description = IntentDescription("Énumère les cours de la journée, dans l’ordre.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let library = LibraryStore.load() ?? Library()
        guard library.schedule != nil else {
            return .result(dialog: "Aucun horaire n’a encore été généré dans OptiHoraire.")
        }
        guard let today = Agenda.weekday(of: .now) else {
            return .result(dialog: "Aucun cours la fin de semaine.")
        }
        let lessons = library.lessons(for: LibraryStore.scope).filter { $0.day == today }
        guard !lessons.isEmpty else {
            return .result(dialog: "Aucun cours aujourd’hui.")
        }
        let list = lessons
            .map { "\($0.courseName) à \(Week.time(atSlot: $0.start)) en \($0.roomName)" }
            .formatted(.list(type: .and).locale(Locale(identifier: "fr_CA")))
        return .result(dialog: "Aujourd’hui : \(list).")
    }
}

nonisolated struct OpenScheduleIntent: AppIntent {
    static let title: LocalizedStringResource = "Ouvrir l’horaire"
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        .result()
    }
}

nonisolated struct OptiHoraireShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: NextLessonIntent(),
            phrases: [
                "Prochain cours dans \(.applicationName)",
                "Quel est mon prochain cours dans \(.applicationName)",
                "Où est mon prochain cours dans \(.applicationName)",
            ],
            shortTitle: "Prochain cours",
            systemImageName: "clock")
        AppShortcut(
            intent: TodayIntent(),
            phrases: [
                "Cours d’aujourd’hui dans \(.applicationName)",
                "Mon horaire d’aujourd’hui dans \(.applicationName)",
            ],
            shortTitle: "Aujourd’hui",
            systemImageName: "calendar")
        AppShortcut(
            intent: OpenScheduleIntent(),
            phrases: ["Ouvre \(.applicationName)", "Affiche mon horaire dans \(.applicationName)"],
            shortTitle: "Ouvrir l’horaire",
            systemImageName: "calendar.day.timeline.left")
    }
}
