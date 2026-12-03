import AppIntents
import OptiKit

/// What Siri can answer without opening the app. App Intents is also the
/// way into Siri AI (iOS 27.3 and later) and into Shortcuts and Spotlight.

nonisolated struct NextLessonIntent: AppIntent {
    static let title: LocalizedStringResource = "Prochain cours"
    static let description = IntentDescription("Indique ce qui est en cours ou ce qui suit, avec le lieu et l’heure.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let library = LibraryStore.load() ?? Library()
        let now = Date.now
        guard let next = library.next(after: now, scope: LibraryStore.scope, mode: LibraryStore.mode) else {
            return .result(dialog: "Rien de prévu dans OptiHoraire pour les prochains jours.")
        }
        let item = next.occurrence
        let place = item.place.isEmpty ? "" : ", \(item.place)"
        if next.isNow {
            return .result(dialog: "\(item.title) est en cours\(place), jusqu’à \(item.end.formatted(date: .omitted, time: .shortened)).")
        }
        let day = Calendar.current.isDateInToday(item.start)
            ? "aujourd’hui"
            : Calendar.current.isDateInTomorrow(item.start)
                ? "demain"
                : item.start.formatted(.dateTime.weekday(.wide))
        return .result(dialog: "Prochain : \(item.title), \(day) à \(item.start.formatted(date: .omitted, time: .shortened))\(place).")
    }
}

nonisolated struct TodayIntent: AppIntent {
    static let title: LocalizedStringResource = "Horaire d’aujourd’hui"
    static let description = IntentDescription("Énumère ce qui reste dans la journée, dans l’ordre.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let library = LibraryStore.load() ?? Library()
        let scope = LibraryStore.scope
        let mode = LibraryStore.mode
        guard library.hasTimetable(scope: scope, mode: mode) else {
            return .result(dialog: "Aucun horaire dans OptiHoraire pour l’instant.")
        }
        let items = library.remaining(on: .now, scope: scope, mode: mode)
        guard !items.isEmpty else {
            return .result(dialog: "Plus rien aujourd’hui.")
        }
        let list = items
            .map { item in
                let time = item.start.formatted(date: .omitted, time: .shortened)
                return item.place.isEmpty ? "\(item.title) à \(time)" : "\(item.title) à \(time), \(item.place)"
            }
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
                "Mon programme d’aujourd’hui dans \(.applicationName)",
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
