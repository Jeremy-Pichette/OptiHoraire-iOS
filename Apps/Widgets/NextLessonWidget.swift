import SwiftUI
import WidgetKit
import OptiKit
import OptiInterface

/// "What's next" on the Home Screen, in StandBy, on the Lock Screen, on the
/// Mac desktop (iPhone widgets) — and on Apple HomeView and CarPlay, which
/// show widgets from the paired iPhone. It follows the personal agenda when
/// there is one, the generated schedule otherwise.
///
/// The file also builds for watchOS, so a watch widget extension can reuse
/// it for complications (accessoryCorner and the Smart Stack).
@main
struct OptiHoraireWidgets: WidgetBundle {
    var body: some Widget {
        NextLessonWidget()
        // Devoirs et examens (AssignmentsWidget.swift).
        AssignmentsWidget()
        #if os(iOS)
        OpenScheduleControl()
        #endif
        #if os(iOS) && canImport(ActivityKit)
        // Activité en direct pendant les cours (LessonActivity.swift).
        LessonActivity()
        #endif
    }
}

struct NextLessonWidget: Widget {
    static let kind = "ProchainCours"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: NextLessonProvider()) { entry in
            NextLessonView(entry: entry)
        }
        .configurationDisplayName("À venir")
        .description("Ce qui est en cours ou ce qui suit, avec le lieu, puis le reste de la journée.")
        .supportedFamilies(Self.families)
    }

    private static var families: [WidgetFamily] {
        #if os(watchOS)
        return [.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner]
        #else
        return [
            .systemSmall, .systemMedium, .systemLarge, .systemExtraLarge,
            .accessoryCircular, .accessoryRectangular, .accessoryInline,
        ]
        #endif
    }
}

// MARK: - Timeline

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

    /// Smart Stack ranking: top while a class is on or about to start.
    var relevance: TimelineEntryRelevance? {
        guard let next else { return TimelineEntryRelevance(score: 0, duration: 0) }
        let item = next.occurrence
        if next.isNow {
            return TimelineEntryRelevance(score: 100, duration: item.end.timeIntervalSince(date))
        }
        let wait = item.start.timeIntervalSince(date)
        if wait <= 30 * 60 {
            return TimelineEntryRelevance(score: 80, duration: wait)
        }
        return TimelineEntryRelevance(score: 10, duration: wait - 30 * 60)
    }

    /// Opens the app on the day of the item shown.
    var url: URL {
        Self.url(for: next?.occurrence.start ?? date)
    }

    /// optihoraire://horaire?jour=2026-12-04
    static func url(for day: Date) -> URL {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: day)
        let stamp = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        // Only ASCII letters, digits and dashes: always a valid URL.
        return URL(string: "optihoraire://horaire?jour=\(stamp)")!
    }

    /// A believable week for the widget gallery, placeholders and previews.
    static func sample(at date: Date = .now) -> NextLessonEntry {
        let week: [(String, String, Int, Int, Int)] = [
            (String(localized: "Chimie générale", comment: "Exemple de cours (galerie de widgets)"), "B-204", 8 * 60 + 30, 10 * 60 + 30, 0),
            (String(localized: "Littérature québécoise", comment: "Exemple de cours (galerie de widgets)"), "A-110", 10 * 60 + 45, 12 * 60 + 15, 1),
            (String(localized: "Calcul différentiel", comment: "Exemple de cours (galerie de widgets)"), "C-302", 13 * 60 + 15, 15 * 60 + 15, 2),
            (String(localized: "Éducation physique", comment: "Exemple de cours (galerie de widgets)"),
             String(localized: "Gymnase", comment: "Exemple de lieu (galerie de widgets)"), 15 * 60 + 30, 17 * 60, 3),
        ]
        var events: [AgendaEvent] = []
        for day in 0..<7 {
            for (title, place, start, end, color) in week {
                events.append(AgendaEvent(
                    title: title, location: place, day: day,
                    startMinute: start, endMinute: end,
                    calendar: String(localized: "Cégep", comment: "Exemple de nom de calendrier (galerie de widgets)"),
                    colorIndex: color))
            }
        }
        let library = Library(agenda: AgendaBook(events: events))
        let items = library.occurrences(from: date, days: 8, scope: .everyone, mode: .agenda)
        return NextLessonEntry(date: date, library: library, items: items)
    }
}

nonisolated struct NextLessonProvider: TimelineProvider {
    func placeholder(in context: Context) -> NextLessonEntry {
        .sample()
    }

    func getSnapshot(in context: Context, completion: @escaping (NextLessonEntry) -> Void) {
        let current = entry(at: .now)
        // The gallery shows a real-looking week until the user has one.
        completion(context.isPreview && current.items.isEmpty ? .sample() : current)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NextLessonEntry>) -> Void) {
        let now = Date.now
        let first = entry(at: now)
        // A new entry at every start and end over the next day, so the
        // widget flips from "next" to "now" on time, and half an hour
        // before each start, when it climbs the Smart Stack.
        let horizon = now.addingTimeInterval(24 * 3600)
        let boundaries = first.items.flatMap { [$0.start.addingTimeInterval(-30 * 60), $0.start, $0.end] }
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

// MARK: - Views

struct NextLessonView: View {
    let entry: NextLessonEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.showsWidgetContainerBackground) private var showsBackground

    var body: some View {
        let palette = Palette(entry.library.dataset)
        content(palette: palette)
            .widgetURL(entry.url)
            .containerBackground(.fill.tertiary, for: .widget)
    }

    @ViewBuilder
    private func content(palette: Palette) -> some View {
        if let next = entry.next {
            let item = next.occurrence
            let color = palette.color(for: item.tint)
            switch family {
            case .accessoryInline:
                inline(item, isNow: next.isNow)
            case .accessoryCircular:
                circular(item, isNow: next.isNow)
            case .accessoryRectangular:
                rectangular(item, isNow: next.isNow)
            #if os(watchOS)
            case .accessoryCorner:
                corner(item, isNow: next.isNow)
            #else
            case .systemMedium:
                medium(item, isNow: next.isNow, color: color, palette: palette)
            case .systemLarge, .systemExtraLarge:
                large(item, isNow: next.isNow, color: color, palette: palette)
            #endif
            default:
                card(item, isNow: next.isNow, color: color)
            }
        } else {
            empty
        }
    }

    // MARK: Lock Screen, watch complications

    private func inline(_ item: Occurrence, isNow: Bool) -> some View {
        Label {
            if isNow {
                Text("Jusqu’à \(time(item.end)) · \(item.title)")
            } else {
                Text(verbatim: "\(time(item.start)) · \(item.title)")
            }
        } icon: {
            Image(systemName: isNow ? "record.circle" : "clock")
        }
        .privacySensitive(isPersonal(item))
        .accessibilityLabel(summary(item, isNow: isNow))
    }

    @ViewBuilder
    private func circular(_ item: Occurrence, isNow: Bool) -> some View {
        if isNow {
            // Fills as the class goes by; the system keeps it live.
            ProgressView(timerInterval: item.start...max(item.start, item.end), countsDown: false) {
                Text(item.title)
            } currentValueLabel: {
                Text(time(item.end))
                    .minimumScaleFactor(0.5)
            }
            .progressViewStyle(.circular)
            .widgetAccentable()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(summary(item, isNow: true))
        } else {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: "clock")
                        .font(.caption.weight(.semibold))
                        .widgetAccentable()
                    Text(time(item.start))
                        .font(.headline)
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                }
                .padding(4)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(summary(item, isNow: false))
        }
    }

    private func rectangular(_ item: Occurrence, isNow: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(item.title)
                .font(.headline)
                .lineLimit(1)
                .widgetAccentable()
                .privacySensitive(isPersonal(item))
            Text(isNow ? untilLine(item) : caption(for: item))
                .lineLimit(1)
            if !item.place.isEmpty {
                Text(item.place)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .privacySensitive(isPersonal(item))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary(item, isNow: isNow))
    }

    #if os(watchOS)
    private func corner(_ item: Occurrence, isNow: Bool) -> some View {
        Image(systemName: isNow ? "record.circle" : "clock")
            .font(.title2)
            .widgetAccentable()
            .widgetLabel {
                Text(isNow ? untilLine(item) : "\(time(item.start)) \(item.title)")
            }
            .accessibilityLabel(summary(item, isNow: isNow))
    }
    #endif

    // MARK: Home Screen, StandBy, Mac desktop

    /// The next item, large. In StandBy (no container background) the type
    /// grows so it reads from across the room.
    private func card(_ item: Occurrence, isNow: Bool, color: Color) -> some View {
        let standBy = !showsBackground
        return VStack(alignment: .leading, spacing: 4) {
            stateLabel(isNow: isNow, color: color)
            Text(item.title)
                .font(standBy ? Font.title2.bold() : Font.headline)
                .lineLimit(standBy ? 2 : 3)
                .minimumScaleFactor(0.8)
                .privacySensitive(isPersonal(item))
            Spacer(minLength: 0)
            if !item.place.isEmpty {
                Text(item.place)
                    .font(standBy ? Font.title3.weight(.semibold) : Font.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .privacySensitive(isPersonal(item))
            }
            Text(isNow ? untilLine(item) : caption(for: item))
                .font((standBy ? Font.title3 : .caption).monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary(item, isNow: isNow))
    }

    #if !os(watchOS)
    private func medium(_ item: Occurrence, isNow: Bool, color: Color, palette: Palette) -> some View {
        HStack(alignment: .top, spacing: 16) {
            card(item, isNow: isNow, color: color)
            VStack(alignment: .leading, spacing: 6) {
                Text("Ensuite")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                if entry.later.isEmpty {
                    Text("Rien d’autre aujourd’hui")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(entry.later.prefix(3)) { later in
                    row(later, palette: palette)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func large(_ item: Occurrence, isNow: Bool, color: Color, palette: Palette) -> some View {
        let limit = family == .systemExtraLarge ? 8 : 5
        return VStack(alignment: .leading, spacing: 12) {
            card(item, isNow: isNow, color: color)
                .frame(maxHeight: 110)
            Divider()
            Text("Plus tard aujourd’hui")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            if entry.later.isEmpty {
                Text("Rien d’autre aujourd’hui")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(entry.later.prefix(limit)) { later in
                row(later, palette: palette)
            }
            if entry.later.count > limit {
                Text("Et \(entry.later.count - limit) autres")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// A later item. Each row opens its own day in the app.
    private func row(_ item: Occurrence, palette: Palette) -> some View {
        Link(destination: NextLessonEntry.url(for: item.start)) {
            HStack(spacing: 8) {
                Capsule()
                    .fill(fill(palette.color(for: item.tint)))
                    .frame(width: 4)
                    .widgetAccentable()
                VStack(alignment: .leading, spacing: 0) {
                    Text(item.title)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .privacySensitive(isPersonal(item))
                    Text(item.place.isEmpty ? item.timeRange : "\(item.timeRange) · \(item.place)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary(item, isNow: false))
        .accessibilityAddTraits(.isLink)
    }
    #endif

    /// « En cours » with a red dot, « À venir » with a clock: words and
    /// shapes carry the state, the course colour only decorates.
    private func stateLabel(isNow: Bool, color: Color) -> some View {
        HStack(spacing: 5) {
            Capsule()
                .fill(fill(color))
                .frame(width: 14, height: 4)
                .widgetAccentable()
            Image(systemName: isNow ? "circle.fill" : "clock")
                .font(.system(size: isNow ? 7 : 10, weight: .bold))
                .foregroundStyle(isNow && renderingMode == .fullColor ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                .widgetAccentable()
            (isNow ? Text("En cours") : Text("À venir"))
                .font(.caption2.weight(.bold))
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var empty: some View {
        switch family {
        case .accessoryInline:
            Label("Rien de prévu", systemImage: "calendar")
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "calendar")
                    .font(.title3)
                    .widgetAccentable()
            }
            .accessibilityLabel("Rien de prévu")
        case .accessoryRectangular:
            VStack(alignment: .leading) {
                Text("Rien de prévu")
                    .font(.headline)
                    .widgetAccentable()
                Text("Ajoutez un horaire dans OptiHoraire.")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        default:
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "calendar")
                    .foregroundStyle(.tint)
                    .widgetAccentable()
                    .accessibilityHidden(true)
                Text("Rien de prévu")
                    .font(.headline)
                Text("Importez ou générez un horaire dans OptiHoraire.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Helpers

    /// Course colours in full colour; in tinted, clear or Lock Screen
    /// rendering, a plain shape the system tints.
    private func fill(_ color: Color) -> AnyShapeStyle {
        renderingMode == .fullColor ? AnyShapeStyle(color) : AnyShapeStyle(.primary)
    }

    /// Personal agenda events are hidden on a locked device when the user
    /// asks for it; generated class schedules are not private.
    private func isPersonal(_ item: Occurrence) -> Bool {
        if case .calendar = item.tint { true } else { false }
    }

    private func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    private func dayWord(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: entry.date) {
            return String(localized: "aujourd’hui", comment: "Jour relatif, en milieu de phrase")
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: entry.date),
           calendar.isDate(date, inSameDayAs: tomorrow) {
            return String(localized: "demain", comment: "Jour relatif, en milieu de phrase")
        }
        return date.formatted(.dateTime.weekday(.wide))
    }

    /// « Jusqu’à 10 h 30 ».
    private func untilLine(_ item: Occurrence) -> String {
        String(localized: "Jusqu’à \(time(item.end))", comment: "Heure de fin de ce qui est en cours")
    }

    private func caption(for item: Occurrence) -> String {
        let day = dayWord(item.start)
        return "\(day.prefix(1).uppercased())\(day.dropFirst()), \(time(item.start))"
    }

    /// What VoiceOver reads: hours in full, « de 8 h 30 à 10 h 30 ».
    private func summary(_ item: Occurrence, isNow: Bool) -> String {
        let day = dayWord(item.start)
        let start = time(item.start)
        let end = time(item.end)
        switch (isNow, item.place.isEmpty) {
        case (true, true):
            return String(localized: "En cours\u{00A0}: \(item.title), jusqu’à \(end)",
                          comment: "VoiceOver, widget : en cours (titre, heure de fin)")
        case (true, false):
            return String(localized: "En cours\u{00A0}: \(item.title), \(item.place), jusqu’à \(end)",
                          comment: "VoiceOver, widget : en cours (titre, lieu, heure de fin)")
        case (false, true):
            return String(localized: "À venir\u{00A0}: \(item.title), \(day) de \(start) à \(end)",
                          comment: "VoiceOver, widget : à venir (titre, jour relatif, début, fin)")
        case (false, false):
            return String(localized: "À venir\u{00A0}: \(item.title), \(day) de \(start) à \(end), \(item.place)",
                          comment: "VoiceOver, widget : à venir (titre, jour relatif, début, fin, lieu)")
        }
    }
}

// MARK: - Previews

#if os(iOS)
#Preview(as: .systemSmall) {
    NextLessonWidget()
} timeline: {
    NextLessonEntry.sample()
    NextLessonEntry.sample(at: .now.addingTimeInterval(90 * 60))
}

#Preview(as: .systemMedium) {
    NextLessonWidget()
} timeline: {
    NextLessonEntry.sample()
}

#Preview(as: .systemLarge) {
    NextLessonWidget()
} timeline: {
    NextLessonEntry.sample()
}

#Preview(as: .accessoryRectangular) {
    NextLessonWidget()
} timeline: {
    NextLessonEntry.sample()
}

#Preview(as: .accessoryCircular) {
    NextLessonWidget()
} timeline: {
    NextLessonEntry.sample()
}

#Preview(as: .accessoryInline) {
    NextLessonWidget()
} timeline: {
    NextLessonEntry.sample()
}
#endif
