import AppIntents
import SwiftUI
import OptiKit
import OptiInterface

/// What Siri can answer without opening the app. App Intents is also the
/// way into Siri AI (iOS 27.3 and later) and into Shortcuts and Spotlight.
///
/// Each answer is spoken (the dialog) and, where there is a screen, shown as
/// a small snippet that VoiceOver reads as one sentence per item.

// MARK: - Intents

nonisolated struct NextLessonIntent: AppIntent {
    static let title: LocalizedStringResource = "Prochain cours"
    static let description = IntentDescription("Indique ce qui est en cours ou ce qui suit, avec le lieu et l’heure.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let library = LibraryStore.load() ?? Library()
        let now = Date.now
        let palette = Palette(library.dataset)
        guard let next = library.next(after: now, scope: LibraryStore.scope, mode: LibraryStore.mode) else {
            return .result(
                dialog: "Rien de prévu dans OptiHoraire pour les prochains jours.",
                view: ScheduleSnippet(items: [], now: now, palette: palette))
        }
        let sentence = SpokenOccurrence.sentence(for: next.occurrence, isNow: next.isNow, now: now)
        return .result(
            dialog: "\(sentence)",
            view: ScheduleSnippet(items: [next.occurrence], now: now, palette: palette))
    }
}

nonisolated struct TodayIntent: AppIntent {
    static let title: LocalizedStringResource = "Horaire d’aujourd’hui"
    static let description = IntentDescription("Énumère ce qui reste dans la journée, dans l’ordre.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let library = LibraryStore.load() ?? Library()
        let scope = LibraryStore.scope
        let mode = LibraryStore.mode
        let now = Date.now
        let palette = Palette(library.dataset)
        guard library.hasTimetable(scope: scope, mode: mode) else {
            return .result(
                dialog: "Aucun horaire dans OptiHoraire pour l’instant.",
                view: ScheduleSnippet(items: [], now: now, palette: palette))
        }
        let items = library.remaining(on: now, scope: scope, mode: mode)
        let snippet = ScheduleSnippet(items: items, now: now, palette: palette)
        guard !items.isEmpty else {
            return .result(dialog: "Plus rien aujourd’hui.", view: snippet)
        }
        let list = items
            .map { item in
                let time = SpokenOccurrence.time(item.start)
                return item.place.isEmpty
                    ? String(localized: "\(item.title) à \(time)", comment: "Siri : un élément de la liste du jour (titre, heure)")
                    : String(localized: "\(item.title) à \(time), \(item.place)", comment: "Siri : un élément de la liste du jour (titre, heure, lieu)")
            }
            .formatted(.list(type: .and))
        return .result(dialog: "Aujourd’hui\u{00A0}: \(list).", view: snippet)
    }
}

/// « Quand est mon prochain cours de chimie ? » — one course, its next session.
// Main-actor isolated: `nonisolated` cannot carry the mutable @Parameter.
struct NextCourseSessionIntent: AppIntent {
    static let title: LocalizedStringResource = "Prochaine séance d’un cours"
    static let description = IntentDescription("Indique quand a lieu la prochaine séance du cours choisi, et où.")

    @Parameter(title: LocalizedStringResource("course.singular", defaultValue: "Cours", comment: "Un seul cours : champ ou paramètre"), requestValueDialog: IntentDialog("Quel cours\u{00A0}?"))
    var course: CourseEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Prochaine séance de \(\.$course)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let library = LibraryStore.load() ?? Library()
        let now = Date.now
        let palette = Palette(library.dataset)
        let name = course.id
        let items = library.occurrences(from: now, days: 8, scope: LibraryStore.scope, mode: LibraryStore.mode)
        guard let match = items.first(where: { $0.title == name && $0.end > now }) else {
            return .result(
                dialog: "Aucune séance de \(name) dans les prochains jours.",
                view: ScheduleSnippet(items: [], now: now, palette: palette))
        }
        let sentence = SpokenOccurrence.sentence(for: match, isNow: match.start <= now, now: now)
        return .result(
            dialog: "\(sentence)",
            view: ScheduleSnippet(items: [match], now: now, palette: palette))
    }
}

nonisolated struct OpenScheduleIntent: AppIntent {
    static let title: LocalizedStringResource = "Ouvrir l’horaire"
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        .result()
    }
}

// MARK: - Course entity (Shortcuts parameter, Siri phrase parameter)

/// A course, or an agenda activity, named as it appears in the timetable.
nonisolated struct CourseEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: LocalizedStringResource("course.singular", defaultValue: "Cours", comment: "Un seul cours : champ ou paramètre"))
    }

    static var defaultQuery: CourseQuery { CourseQuery() }

    /// The title, which is also what Siri hears and matches.
    var id: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(id)")
    }
}

nonisolated struct CourseQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [CourseEntity] {
        identifiers.map { CourseEntity(id: $0) }
    }

    func entities(matching string: String) async throws -> [CourseEntity] {
        Self.titles()
            .filter { $0.localizedStandardContains(string) }
            .map { CourseEntity(id: $0) }
    }

    func suggestedEntities() async throws -> [CourseEntity] {
        Self.titles().map { CourseEntity(id: $0) }
    }

    /// Every distinct title in the coming week, alphabetically.
    private static func titles() -> [String] {
        let library = LibraryStore.load() ?? Library()
        let items = library.occurrences(from: .now, days: 7, scope: LibraryStore.scope, mode: LibraryStore.mode)
        var seen = Set<String>()
        return items
            .map(\.title)
            .filter { seen.insert($0).inserted }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}

// MARK: - Siri phrases

nonisolated struct OptiHoraireShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: NextLessonIntent(),
            phrases: [
                "Quel est mon prochain cours dans \(.applicationName)",
                "Prochain cours dans \(.applicationName)",
                "Où est mon prochain cours dans \(.applicationName)",
                "C’est quoi mon prochain cours dans \(.applicationName)",
                "Qu’est-ce qui s’en vient dans \(.applicationName)",
            ],
            shortTitle: "Prochain cours",
            systemImageName: "clock")
        AppShortcut(
            intent: TodayIntent(),
            phrases: [
                "Mon horaire d’aujourd’hui dans \(.applicationName)",
                "Cours d’aujourd’hui dans \(.applicationName)",
                "Mon programme d’aujourd’hui dans \(.applicationName)",
                "Qu’est-ce que j’ai aujourd’hui dans \(.applicationName)",
            ],
            shortTitle: "Aujourd’hui",
            systemImageName: "calendar")
        AppShortcut(
            intent: NextCourseSessionIntent(),
            phrases: [
                "Quand est mon prochain cours de \(\.$course) dans \(.applicationName)",
                "Prochaine séance de \(\.$course) dans \(.applicationName)",
                "Prochaine séance d’un cours dans \(.applicationName)",
            ],
            shortTitle: "Séance d’un cours",
            systemImageName: "magnifyingglass")
        AppShortcut(
            intent: OpenScheduleIntent(),
            phrases: [
                "Ouvre \(.applicationName)",
                "Affiche mon horaire dans \(.applicationName)",
            ],
            shortTitle: "Ouvrir l’horaire",
            systemImageName: "calendar.day.timeline.left")
    }
}

// MARK: - Speech

/// Sentences Siri says and VoiceOver reads: « de 8 h 30 à 10 h 30 », never
/// the dash shown on screen. Also used by the watch app.
nonisolated enum SpokenOccurrence {
    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    static func range(_ item: Occurrence) -> String {
        String(localized: "de \(time(item.start)) à \(time(item.end))", comment: "Lecture d’une plage horaire (heure de début, heure de fin)")
    }

    /// « aujourd’hui », « demain » or the weekday.
    static func day(_ date: Date, relativeTo now: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) {
            return String(localized: "aujourd’hui", comment: "Jour relatif, en milieu de phrase")
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(date, inSameDayAs: tomorrow) {
            return String(localized: "demain", comment: "Jour relatif, en milieu de phrase")
        }
        return date.formatted(.dateTime.weekday(.wide))
    }

    /// The answer to « Quel est mon prochain cours ? ».
    static func sentence(for item: Occurrence, isNow: Bool, now: Date) -> String {
        let when = day(item.start, relativeTo: now)
        switch (isNow, item.place.isEmpty) {
        case (true, true):
            return String(localized: "\(item.title) est en cours, jusqu’à \(time(item.end)).",
                          comment: "Siri : ce qui est en cours (titre, heure de fin)")
        case (true, false):
            return String(localized: "\(item.title) est en cours, \(item.place), jusqu’à \(time(item.end)).",
                          comment: "Siri : ce qui est en cours (titre, lieu, heure de fin)")
        case (false, true):
            return String(localized: "Prochain\u{00A0}: \(item.title), \(when) à \(time(item.start)).",
                          comment: "Siri : ce qui suit (titre, jour relatif, heure)")
        case (false, false):
            return String(localized: "Prochain\u{00A0}: \(item.title), \(when) à \(time(item.start)), \(item.place).",
                          comment: "Siri : ce qui suit (titre, jour relatif, heure, lieu)")
        }
    }

    /// One VoiceOver element per item in a list.
    static func label(for item: Occurrence, isNow: Bool, now: Date) -> String {
        var parts = [item.title]
        if isNow {
            parts.append(String(localized: "en cours, jusqu’à \(time(item.end))", comment: "VoiceOver : élément en cours (heure de fin)"))
        } else {
            parts.append("\(day(item.start, relativeTo: now)) \(range(item))")
        }
        if !item.place.isEmpty { parts.append(item.place) }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Snippet

/// Shown under Siri's answer and in Shortcuts: the items, one per row.
struct ScheduleSnippet: View {
    let items: [Occurrence]
    let now: Date
    let palette: Palette

    private static let limit = 6

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if items.isEmpty {
                Label("Rien de prévu", systemImage: "calendar")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
            ForEach(items.prefix(Self.limit)) { item in
                SnippetRow(
                    item: item,
                    isNow: item.start <= now && item.end > now,
                    now: now,
                    color: palette.color(for: item.tint))
            }
            if items.count > Self.limit {
                Text("Et \(items.count - Self.limit) autres")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
    }
}

private struct SnippetRow: View {
    let item: Occurrence
    let isNow: Bool
    let now: Date
    let color: Color

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            // The course colour is a cue, never the only one: the title says it all.
            Capsule()
                .fill(color)
                .frame(width: 4)
            VStack(alignment: .leading, spacing: 2) {
                if isNow {
                    // A red dot and words: "now" never depends on colour alone.
                    HStack(spacing: 4) {
                        Circle()
                            .fill(.red)
                            .frame(width: 7, height: 7)
                        Text("En cours")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                }
                Text(item.title)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                Text(item.timeRange)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                if !item.place.isEmpty {
                    Label(item.place, systemImage: "mappin.and.ellipse")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SpokenOccurrence.label(for: item, isNow: isNow, now: now))
    }
}
