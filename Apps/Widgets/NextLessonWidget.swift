import SwiftUI
import WidgetKit
import OptiKit
import OptiInterface

/// "What's next" on the Home Screen, in StandBy, on the Lock Screen — and on
/// Apple HomeView and CarPlay, which show widgets from the paired iPhone.
/// It follows the personal agenda when there is one, the generated schedule
/// otherwise.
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
        .configurationDisplayName("À venir")
        .description("Ce qui est en cours ou ce qui suit, avec le lieu.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

nonisolated struct NextLessonEntry: TimelineEntry {
    var date: Date
    var library: Library
    var items: [Occurrence]

    var next: (occurrence: Occurrence, isNow: Bool)? {
        items.first { $0.end > date }.map { (occurrence: $0, isNow: $0.start <= date) }
    }

    /// What is left today after the next item.
    var later: [Occurrence] {
        guard let next else { return [] }
        return items.filter {
            $0.start > next.occurrence.start && Calendar.current.isDate($0.start, inSameDayAs: date)
        }
    }
}

nonisolated struct NextLessonProvider: TimelineProvider {
    func placeholder(in context: Context) -> NextLessonEntry {
        NextLessonEntry(date: .now, library: Library(), items: [])
    }

    func getSnapshot(in context: Context, completion: @escaping (NextLessonEntry) -> Void) {
        completion(entry(at: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NextLessonEntry>) -> Void) {
        let now = Date.now
        let first = entry(at: now)
        // A new entry at every start and end over the next day, so the
        // widget flips from "next" to "now" on time.
        let horizon = now.addingTimeInterval(24 * 3600)
        let boundaries = first.items.flatMap { [$0.start, $0.end] }
        let dates = Set(boundaries.filter { $0 > now && $0 <= horizon }).sorted()
        let entries = [first] + dates.map { NextLessonEntry(date: $0, library: first.library, items: first.items) }
        completion(Timeline(entries: entries, policy: .after(horizon)))
    }

    private func entry(at date: Date) -> NextLessonEntry {
        let library = LibraryStore.load() ?? Library()
        let items = library.occurrences(from: date, days: 8, scope: LibraryStore.scope, mode: LibraryStore.mode)
        return NextLessonEntry(date: date, library: library, items: items)
    }
}

struct NextLessonView: View {
    let entry: NextLessonEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let palette = Palette(entry.library.dataset)
        Group {
            if let next = entry.next {
                let item = next.occurrence
                let color = palette.color(for: item.tint)
                switch family {
                case .accessoryInline:
                    Text("\(time(item.start)) · \(item.title)")
                case .accessoryRectangular:
                    VStack(alignment: .leading) {
                        Text(item.title).font(.headline).widgetAccentable()
                        if !item.place.isEmpty { Text(item.place) }
                        Text(next.isNow ? "Jusqu’à \(time(item.end))" : caption(for: item))
                            .foregroundStyle(.secondary)
                    }
                case .systemMedium:
                    HStack(alignment: .top, spacing: 16) {
                        card(item, color: color, isNow: next.isNow)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Ensuite")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            if entry.later.isEmpty {
                                Text("Rien d’autre aujourd’hui")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            ForEach(entry.later.prefix(3)) { later in
                                HStack(spacing: 6) {
                                    Capsule().fill(palette.color(for: later.tint)).frame(width: 3, height: 26)
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(later.title).font(.caption.weight(.medium)).lineLimit(1)
                                        Text(later.timeRange).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                default:
                    card(item, color: color, isNow: next.isNow)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Image(systemName: "calendar")
                        .foregroundStyle(.tint)
                    Text("Rien de prévu")
                        .font(.headline)
                    Text("Importez ou générez un horaire dans OptiHoraire.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private func card(_ item: Occurrence, color: Color, isNow: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(isNow ? "EN COURS" : "À VENIR")
                .font(.caption2.weight(.bold))
                .foregroundStyle(color)
            Text(item.title)
                .font(.headline)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if !item.place.isEmpty {
                Text(item.place)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            Text(isNow ? "Jusqu’à \(time(item.end))" : caption(for: item))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    private func caption(for item: Occurrence) -> String {
        let calendar = Calendar.current
        let day = calendar.isDate(item.start, inSameDayAs: entry.date)
            ? "Aujourd’hui"
            : item.start.formatted(.dateTime.weekday(.wide)).capitalized
        return "\(day), \(time(item.start))"
    }
}
