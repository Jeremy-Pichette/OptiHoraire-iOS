import SwiftUI
import OptiKit

/// A real week of the personal agenda: dated columns, events at the minute,
/// and overlaps the user hasn't settled marked with a warning sign and a
/// red outline (never the color alone).
///
/// Accessibility mirrors `WeekGrid`: one VoiceOver container per day, read
/// heading first then events in time order; a "Jours" rotor and a "Conflits"
/// rotor; times read in words; actions from `actions(_:)` in the Actions
/// rotor and the context menu; the hour height follows Dynamic Type and
/// `.automatic` falls back to a list per day when columns get too narrow.
public struct AgendaGrid: View {
    public var events: [AgendaEvent]
    public var weekStart: Date
    public var conflicting: Set<UUID>
    public var hourHeight: CGFloat
    public var layout: ScheduleLayout
    public var onSelect: ((AgendaEvent) -> Void)?
    private var actionProvider: ((AgendaEvent) -> [ScheduleAction])?

    @ScaledMetric(relativeTo: .caption2) private var typeScale: CGFloat = 1
    @ScaledMetric(relativeTo: .caption2) private var minimumColumnWidth: CGFloat = 56
    @ScaledMetric(relativeTo: .caption2) private var labelInset: CGFloat = 10
    @Namespace private var dayRotor
    @Namespace private var conflictRotor

    public init(
        events: [AgendaEvent],
        weekStart: Date,
        conflicting: Set<UUID> = [],
        hourHeight: CGFloat = AgendaGrid.defaultHourHeight,
        layout: ScheduleLayout = .automatic,
        onSelect: ((AgendaEvent) -> Void)? = nil
    ) {
        self.events = events
        self.weekStart = weekStart
        self.conflicting = conflicting
        self.hourHeight = hourHeight
        self.layout = layout
        self.onSelect = onSelect
    }

    public static var defaultHourHeight: CGFloat {
        #if os(tvOS)
        68
        #elseif os(macOS)
        52
        #else
        58
        #endif
    }

    /// Adds actions to every event (context menu and VoiceOver actions).
    public func actions(_ provider: @escaping (AgendaEvent) -> [ScheduleAction]) -> AgendaGrid {
        var copy = self
        copy.actionProvider = provider
        return copy
    }

    /// Weekends appear only when something happens on them.
    private var days: [Int] {
        events.contains { $0.day >= 5 } ? Array(0..<7) : Array(0..<5)
    }

    /// From 8:00 to 18:00 at least, widened to fit the earliest and latest event.
    private var hours: ClosedRange<Int> {
        let first = events.map(\.startMinute).min().map { $0 / 60 } ?? 8
        let last = events.map(\.endMinute).max().map { ($0 + 59) / 60 } ?? 18
        return min(first, 8)...max(last, 18)
    }

    private var scaledHourHeight: CGFloat {
        hourHeight * min(max(typeScale, 0.85), 2.5)
    }

    private func date(of day: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: day, to: weekStart) ?? weekStart
    }

    private func sortedEvents(on day: Int) -> [AgendaEvent] {
        events
            .filter { $0.day == day }
            .sorted { ($0.startMinute, $0.endMinute, $0.title) < ($1.startMinute, $1.endMinute, $1.title) }
    }

    public var body: some View {
        let days = days
        let conflicts = events
            .filter { conflicting.contains($0.id) }
            .sorted { ($0.day, $0.startMinute) < ($1.day, $1.startMinute) }
        AdaptiveSchedule(layout: layout, minimumGridWidth: minimumColumnWidth * CGFloat(days.count) + 40) {
            grid(days: days)
        } list: {
            AgendaDayList(
                days: days.map { AgendaListDay(day: $0, date: date(of: $0), events: sortedEvents(on: $0)) },
                conflicting: conflicting,
                dayRotor: dayRotor,
                conflictRotor: conflictRotor,
                onSelect: onSelect,
                actions: actionProvider)
        }
        .accessibilityRotor(Text("Jours", bundle: .module, comment: "Rotor VoiceOver des jours de la semaine")) {
            ForEach(days, id: \.self) { day in
                AccessibilityRotorEntry(Text(verbatim: Agenda.dayNames[day]), id: day, in: dayRotor)
            }
        }
        .accessibilityRotor(Text("Conflits", bundle: .module, comment: "Rotor VoiceOver des événements en conflit")) {
            ForEach(conflicts, id: \.id) { event in
                AccessibilityRotorEntry(Text(verbatim: event.title), id: event.id, in: conflictRotor)
            }
        }
    }

    private func grid(days: [Int]) -> some View {
        let hours = hours
        let hourHeight = scaledHourHeight
        return HStack(alignment: .top, spacing: 0) {
            hourLabels(hours, hourHeight: hourHeight)
            ForEach(days, id: \.self) { day in
                VStack(spacing: 0) {
                    AgendaDayHeader(day: day, date: date(of: day))
                        .accessibilityRotorEntry(id: day, in: dayRotor)
                    Color.clear.frame(height: labelInset)
                    AgendaDayColumn(
                        date: date(of: day),
                        events: sortedEvents(on: day),
                        conflicting: conflicting,
                        hours: hours,
                        hourHeight: hourHeight,
                        conflictRotor: conflictRotor,
                        onSelect: onSelect,
                        actions: actionProvider)
                }
                .accessibilityElement(children: .contain)
            }
        }
    }

    private func hourLabels(_ hours: ClosedRange<Int>, hourHeight: CGFloat) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            // Same height as the day headings, so the hours line up.
            AgendaDayHeader.sizer
            Color.clear.frame(width: 1, height: labelInset)
            ForEach(Array(hours.dropLast()), id: \.self) { hour in
                Text(verbatim: SpokenTime.hourLabel(hour * 60))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(Palette.secondaryStyle)
                    .fixedSize()
                    .alignmentGuide(.top) { $0[VerticalAlignment.center] }
                    .frame(height: hourHeight, alignment: .top)
            }
        }
        .padding(.trailing, 8)
        .accessibilityHidden(true)
    }
}

// MARK: - Grid pieces

/// Weekday above the date, today's date on an ink disc.
private struct AgendaDayHeader: View {
    let day: Int
    let date: Date

    static var sizer: some View {
        AgendaDayHeaderContent(day: 0, date: .now, isToday: true).hidden()
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
            let isToday = Calendar.current.isDate(date, inSameDayAs: context.date)
            let spoken = date.formatted(.dateTime.weekday(.wide).day().month(.wide))
            AgendaDayHeaderContent(day: day, date: date, isToday: isToday)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(todayLabel(isToday: isToday, name: spoken))
                .accessibilityAddTraits(.isHeader)
        }
    }
}

private struct AgendaDayHeaderContent: View {
    let day: Int
    let date: Date
    let isToday: Bool

    @ScaledMetric(relativeTo: .title3) private var disc: CGFloat = 30

    var body: some View {
        VStack(spacing: 2) {
            DayName(full: Agenda.dayNames[day], short: Agenda.shortDayNames[day])
                .font(.caption.weight(.medium))
                .foregroundStyle(Palette.secondaryStyle)
            Text(date, format: .dateTime.day())
                .font(.title3.weight(isToday ? .bold : .regular).monospacedDigit())
                .lineLimit(1)
                .foregroundStyle(isToday ? AnyShapeStyle(.background) : AnyShapeStyle(.primary))
                .frame(minWidth: disc, minHeight: disc)
                .background {
                    if isToday { Circle().fill(.tint) }
                }
        }
        .padding(.bottom, 8)
    }
}

private struct AgendaDayColumn: View {
    let date: Date
    let events: [AgendaEvent]
    let conflicting: Set<UUID>
    let hours: ClosedRange<Int>
    let hourHeight: CGFloat
    let conflictRotor: Namespace.ID
    let onSelect: ((AgendaEvent) -> Void)?
    let actions: ((AgendaEvent) -> [ScheduleAction])?

    private var perMinute: CGFloat { hourHeight / 60 }
    private var origin: Int { hours.lowerBound * 60 }

    var body: some View {
        let lanes = LaneLayout(events.map { (id: $0.id.uuidString, start: $0.startMinute, end: $0.endMinute) })
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .topLeading) {
                GridLines(rows: hours.count - 1)
                ForEach(events) { event in
                    let lane = lanes.position(of: event.id.uuidString)
                    let laneWidth = width / CGFloat(lane.count)
                    let height = max(CGFloat(event.duration) * perMinute, 18)
                    GridEntry(action: bound(onSelect, event), actions: actions?(event) ?? []) {
                        EventBlock(
                            event: event,
                            isConflicting: conflicting.contains(event.id),
                            compact: lane.count > 1 || height < 36,
                            date: date)
                    }
                    .accessibilityRotorEntry(id: event.id, in: conflictRotor)
                    .frame(width: max(laneWidth - BlockSpacing.horizontal, 0), height: max(height - BlockSpacing.vertical, 0))
                    .offset(x: CGFloat(lane.index) * laneWidth + BlockSpacing.horizontal / 2, y: CGFloat(event.startMinute - origin) * perMinute + BlockSpacing.vertical / 2)
                }
                AgendaNowLine(date: date, origin: origin, span: hours.count - 1, perMinute: perMinute)
            }
        }
        .frame(height: CGFloat(hours.count - 1) * hourHeight)
        .frame(maxWidth: .infinity)
    }
}

extension AgendaEvent {
    /// « lundi chaque semaine », « every Monday ».
    static func weekly(_ dayName: String) -> String {
        String(localized: "\(dayName) chaque semaine", bundle: .module, comment: "Événement hebdomadaire; %@ est le jour en milieu de phrase")
    }

    /// Everything VoiceOver needs about an event, in reading order:
    /// "Soccer, mardi 9 décembre, de 18 h à 19 h 30, Parc Jarry,
    /// calendrier Sports, en conflit".
    public func spokenDescription(isConflicting: Bool = false, on date: Date? = nil, includesDay: Bool = true) -> String {
        var parts = [title]
        if includesDay {
            if let when = date ?? self.date {
                parts.append(when.formatted(.dateTime.weekday(.wide).day().month(.wide)))
            } else {
                parts.append(Self.weekly(SpokenTime.day(day)))
            }
        }
        parts.append(SpokenTime.range(startMinute, endMinute))
        if !location.isEmpty { parts.append(location) }
        if !calendar.isEmpty {
            let name = calendar
            parts.append(String(localized: "calendrier \(name)", bundle: .module, comment: "Calendrier d’un événement, lu par VoiceOver"))
        }
        if isConflicting {
            parts.append(String(localized: "en conflit", bundle: .module, comment: "État d’un événement, lu par VoiceOver"))
        } else if allowsOverlap {
            parts.append(String(localized: "chevauchement permis", bundle: .module, comment: "État d’un événement, lu par VoiceOver"))
        }
        return parts.joined(separator: ", ")
    }
}

/// One agenda event: the calendar's color, and, while it overlaps something
/// unresolved, a warning sign and a red outline.
public struct EventBlock: View {
    public var event: AgendaEvent
    public var isConflicting: Bool
    public var compact: Bool
    /// The day the block stands for, read by VoiceOver.
    public var date: Date?

    @Environment(\.colorSchemeContrast) private var contrast

    public init(event: AgendaEvent, isConflicting: Bool = false, compact: Bool = false, date: Date? = nil) {
        self.event = event
        self.isConflicting = isConflicting
        self.compact = compact
        self.date = date
    }

    @ViewBuilder
    private func glyph(color: Color) -> some View {
        if isConflicting {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Palette.signal)
                .imageScale(.small)
        } else {
            ColorGlyph(color: color, symbol: Palette.calendarSymbol(event.colorIndex))
        }
    }

    public var body: some View {
        let color = Palette.calendarColor(event.colorIndex)
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let high = contrast == .increased
        HStack(spacing: 0) {
            color.frame(width: high ? 4 : 3)
            VStack(alignment: .leading, spacing: 2) {
                // Trop étroit pour lire le titre (chevauchement sur iPhone) :
                // l’icône seule plutôt qu’une lettre coupée.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        glyph(color: color)
                        Text(event.title)
                            .font(.caption2.weight(.semibold))
                            .lineLimit(compact ? 1 : 2)
                    }
                    .frame(minWidth: 48, alignment: .leading)
                    glyph(color: color)
                        .font(.caption2)
                }
                if !compact {
                    Text(event.location.isEmpty ? event.timeRange : event.location)
                        .font(.caption2)
                        .foregroundStyle(Palette.secondaryStyle)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .foregroundStyle(.primary)
        .background {
            BlockBackground(color: color, opacity: event.allowsOverlap ? 0.1 : (high ? 0.24 : 0.18))
        }
        .clipShape(shape)
        .overlay {
            if isConflicting {
                shape.strokeBorder(Palette.signal, lineWidth: high ? 2.5 : 2)
            } else if event.allowsOverlap {
                shape.strokeBorder(color.opacity(high ? 1 : 0.7), style: StrokeStyle(lineWidth: high ? 1.5 : 1, dash: [3, 3]))
            } else if high {
                shape.strokeBorder(color, lineWidth: 1)
            }
        }
        .contentShape(shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(event.spokenDescription(isConflicting: isConflicting, on: date))
    }
}

private struct AgendaNowLine: View {
    let date: Date
    let origin: Int
    let span: Int
    let perMinute: CGFloat

    var body: some View {
        TimelineView(.everyMinute) { context in
            let minute = Agenda.minuteOfDay(context.date) - origin
            if Calendar.current.isDate(date, inSameDayAs: context.date), (0..<(span * 60)).contains(minute) {
                NowMarker(minute: minute, y: CGFloat(minute) * perMinute)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - List fallback

private struct AgendaListDay: Identifiable {
    let day: Int
    let date: Date
    let events: [AgendaEvent]
    var id: Int { day }
}

private struct AgendaDayList: View {
    let days: [AgendaListDay]
    let conflicting: Set<UUID>
    let dayRotor: Namespace.ID
    let conflictRotor: Namespace.ID
    let onSelect: ((AgendaEvent) -> Void)?
    let actions: ((AgendaEvent) -> [ScheduleAction])?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(days) { entry in
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: entry.date.formatted(.dateTime.weekday(.wide).day().month(.wide)).capitalizedSentence)
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityRotorEntry(id: entry.day, in: dayRotor)
                    if entry.events.isEmpty {
                        Text("Rien ce jour-là", bundle: .module)
                            .font(.subheadline)
                            .foregroundStyle(Palette.secondaryStyle)
                    }
                    ForEach(entry.events) { event in
                        GridEntry(action: bound(onSelect, event), actions: actions?(event) ?? []) {
                            EventRow(event: event, isConflicting: conflicting.contains(event.id))
                                .frame(maxWidth: .infinity, minHeight: Metrics.minimumHitTarget, alignment: .leading)
                                .padding(12)
                                .background { CardBackground() }
                        }
                        .accessibilityRotorEntry(id: event.id, in: conflictRotor)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

private extension String {
    /// "mardi 9 décembre" → "Mardi 9 décembre".
    var capitalizedSentence: String {
        guard let first else { return self }
        return first.uppercased() + dropFirst()
    }
}

/// A row for lists of agenda events: on the watch, in conflicts, in imports.
public struct EventRow: View {
    public var event: AgendaEvent
    public var showsDay: Bool
    /// Adds a "Conflit" badge (icon and word) and says so to VoiceOver.
    public var isConflicting: Bool

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var barWidth: CGFloat = 4

    public init(event: AgendaEvent, showsDay: Bool = false, isConflicting: Bool = false) {
        self.event = event
        self.showsDay = showsDay
        self.isConflicting = isConflicting
    }

    public var body: some View {
        let color = Palette.calendarColor(event.colorIndex)
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(color)
                .frame(width: contrast == .increased ? barWidth * 1.5 : barWidth)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    ColorGlyph(color: color, symbol: Palette.calendarSymbol(event.colorIndex))
                    Text(event.title)
                        .font(.body.weight(.medium))
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                }
                Text(verbatim: subtitle)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Palette.secondaryStyle)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                if isConflicting {
                    StatusBadge("Conflit", bundle: .module, systemImage: "exclamationmark.triangle.fill")
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(event.spokenDescription(isConflicting: isConflicting, includesDay: showsDay))
    }

    private var subtitle: String {
        var parts: [String] = []
        if showsDay {
            if let date = event.date {
                parts.append(date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
            } else {
                parts.append(AgendaEvent.weekly(SpokenTime.day(event.day)))
            }
        }
        parts.append(event.timeRange)
        if !event.location.isEmpty { parts.append(event.location) }
        return parts.joined(separator: " · ")
    }
}
