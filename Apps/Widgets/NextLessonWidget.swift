import SwiftUI
import WidgetKit
import OptiKit
import OptiInterface

/// "Next class" on the Home Screen, in StandBy, on the Lock Screen — and on
/// Apple HomeView and CarPlay, which show widgets from the paired iPhone.
@main
struct OptiHoraireWidgets: WidgetBundle {
    var body: some Widget {
        NextLessonWidget()
    }
}

struct NextLessonWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ProchainCours", provider: NextLessonProvider()) { entry in
            NextLessonView(entry: entry)
        }
        .configurationDisplayName("Prochain cours")
        .description("Le cours en cours ou le suivant, avec son local.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

nonisolated struct NextLessonEntry: TimelineEntry {
    var date: Date
    var library: Library
    var lessons: [Lesson]

    var next: (lesson: Lesson, isNow: Bool)? {
        Agenda.next(after: date, in: lessons)
    }

    /// The lessons left today after the next one.
    var later: [Lesson] {
        guard let next, let today = Agenda.weekday(of: date) else { return [] }
        return lessons.filter { $0.day == today && $0.start > next.lesson.start }
    }
}

nonisolated struct NextLessonProvider: TimelineProvider {
    func placeholder(in context: Context) -> NextLessonEntry {
        let library = Library(dataset: .sample)
        return NextLessonEntry(date: .now, library: library, lessons: [])
    }

    func getSnapshot(in context: Context, completion: @escaping (NextLessonEntry) -> Void) {
        completion(entry(at: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NextLessonEntry>) -> Void) {
        let now = Date.now
        let first = entry(at: now)
        // A new entry at every start and end of class over the next day,
        // so the widget flips from "next" to "now" on time.
        let horizon = now.addingTimeInterval(24 * 3600)
        let boundaries = first.lessons.flatMap { lesson -> [Date] in
            let start = Agenda.startDate(of: lesson, after: now)
            return [start, start.addingTimeInterval(TimeInterval(lesson.length * Week.minutesPerSlot * 60))]
        }
        let dates = Set(boundaries.filter { $0 > now && $0 <= horizon }).sorted()
        let entries = [first] + dates.map { NextLessonEntry(date: $0, library: first.library, lessons: first.lessons) }
        completion(Timeline(entries: entries, policy: .after(horizon)))
    }

    private func entry(at date: Date) -> NextLessonEntry {
        let library = LibraryStore.load() ?? Library()
        return NextLessonEntry(date: date, library: library, lessons: library.lessons(for: LibraryStore.scope))
    }
}

struct NextLessonView: View {
    let entry: NextLessonEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let palette = Palette(entry.library.dataset)
        Group {
            if let next = entry.next {
                let color = palette.color(for: next.lesson.courseName)
                switch family {
                case .accessoryInline:
                    Text("\(Week.time(atSlot: next.lesson.start)) · \(next.lesson.courseName)")
                case .accessoryRectangular:
                    VStack(alignment: .leading) {
                        Text(next.lesson.courseName).font(.headline).widgetAccentable()
                        Text(next.lesson.roomName)
                        Text(next.isNow ? "Jusqu’à \(Week.time(atSlot: next.lesson.end))" : caption(for: next.lesson))
                            .foregroundStyle(.secondary)
                    }
                case .systemMedium:
                    HStack(alignment: .top, spacing: 16) {
                        card(next.lesson, color: color, isNow: next.isNow)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Ensuite")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            if entry.later.isEmpty {
                                Text("Rien d’autre aujourd’hui")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            ForEach(entry.later.prefix(3)) { lesson in
                                HStack(spacing: 6) {
                                    Capsule().fill(palette.color(for: lesson.courseName)).frame(width: 3, height: 26)
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(lesson.courseName).font(.caption.weight(.medium)).lineLimit(1)
                                        Text(lesson.timeRange).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                default:
                    card(next.lesson, color: color, isNow: next.isNow)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Image(systemName: "calendar")
                        .foregroundStyle(.tint)
                    Text("Aucun horaire")
                        .font(.headline)
                    Text("Générez-le dans OptiHoraire.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private func card(_ lesson: Lesson, color: Color, isNow: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(isNow ? "EN COURS" : "À VENIR")
                .font(.caption2.weight(.bold))
                .foregroundStyle(color)
            Text(lesson.courseName)
                .font(.headline)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Text(lesson.roomName)
                .font(.subheadline.weight(.semibold))
            Text(isNow ? "Jusqu’à \(Week.time(atSlot: lesson.end))" : caption(for: lesson))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func caption(for lesson: Lesson) -> String {
        let today = Agenda.weekday(of: entry.date)
        let day = lesson.day == today ? "Aujourd’hui" : Week.dayNames[lesson.day]
        return "\(day), \(Week.time(atSlot: lesson.start))"
    }
}
