import SwiftUI
import OptiKit

/// A real week of the personal agenda: dated columns, events at the minute,
/// and overlaps the user hasn't settled outlined in red.
public struct AgendaGrid: View {
    public var events: [AgendaEvent]
    public var weekStart: Date
    public var conflicting: Set<UUID>
    public var hourHeight: CGFloat
    public var onSelect: ((AgendaEvent) -> Void)?

    public init(
        events: [AgendaEvent],
        weekStart: Date,
        conflicting: Set<UUID> = [],
        hourHeight: CGFloat = AgendaGrid.defaultHourHeight,
        onSelect: ((AgendaEvent) -> Void)? = nil
    ) {
        self.events = events
        self.weekStart = weekStart
        self.conflicting = conflicting
        self.hourHeight = hourHeight
        self.onSelect = onSelect
    }

    public static var defaultHourHeight: CGFloat {
        #if os(tvOS)
        68
        #elseif os(macOS)
        48
        #else
        52
        #endif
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

    private var gutterWidth: CGFloat { hourHeight * 0.9 }

    public var body: some View {
        let hours = hours
        VStack(spacing: 0) {
            header
            HStack(alignment: .top, spacing: 0) {
                hourLabels(hours)
                ForEach(days, id: \.self) { day in
                    AgendaDayColumn(
                        date: date(of: day),
                        events: events.filter { $0.day == day },
                        conflicting: conflicting,
                        hours: hours,
                        hourHeight: hourHeight,
                        onSelect: onSelect)
                }
            }
        }
    }

    private func date(of day: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: day, to: weekStart) ?? weekStart
    }

    private var header: some View {
        TimelineView(.everyMinute) { context in
            HStack(spacing: 0) {
                Color.clear.frame(width: gutterWidth, height: 1)
                ForEach(days, id: \.self) { day in
                    let date = date(of: day)
                    let isToday = Calendar.current.isDate(date, inSameDayAs: context.date)
                    VStack(spacing: 2) {
                        Text(Agenda.shortDayNames[day])
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Text(date, format: .dateTime.day())
                            .font(.title3.weight(isToday ? .bold : .regular).monospacedDigit())
                            .foregroundStyle(isToday ? AnyShapeStyle(.background) : AnyShapeStyle(.primary))
                            .frame(minWidth: 30, minHeight: 30)
                            .background {
                                if isToday { Circle().fill(.tint) }
                            }
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .accessibilityAddTraits(.isHeader)
                }
            }
            .padding(.bottom, 8)
        }
    }

    private func hourLabels(_ hours: ClosedRange<Int>) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            ForEach(Array(hours.dropLast()), id: \.self) { hour in
                Text(Agenda.clock(hour * 60))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(height: hourHeight, alignment: .top)
                    .offset(y: -6)
            }
        }
        .frame(width: gutterWidth, alignment: .trailing)
        .padding(.trailing, 6)
        .accessibilityHidden(true)
    }
}

private struct AgendaDayColumn: View {
    let date: Date
    let events: [AgendaEvent]
    let conflicting: Set<UUID>
    let hours: ClosedRange<Int>
    let hourHeight: CGFloat
    let onSelect: ((AgendaEvent) -> Void)?

    private var perMinute: CGFloat { hourHeight / 60 }
    private var origin: Int { hours.lowerBound * 60 }

    var body: some View {
        let lanes = LaneLayout(events.map { (id: $0.id.uuidString, start: $0.startMinute, end: $0.endMinute) })
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .topLeading) {
                gridLines
                ForEach(events) { event in
                    let lane = lanes.position(of: event.id.uuidString)
                    let laneWidth = width / CGFloat(lane.count)
                    let height = max(CGFloat(event.duration) * perMinute, 18)
                    EventBlock(event: event, isConflicting: conflicting.contains(event.id), compact: lane.count > 1 || height < 36)
                        .frame(width: laneWidth - 2, height: height - 2)
                        .offset(x: CGFloat(lane.index) * laneWidth + 1, y: CGFloat(event.startMinute - origin) * perMinute + 1)
                        .onTapGesture { onSelect?(event) }
                }
                AgendaNowLine(date: date, origin: origin, span: hours.count - 1, perMinute: perMinute)
            }
        }
        .frame(height: CGFloat(hours.count - 1) * hourHeight)
        .frame(maxWidth: .infinity)
    }

    private var gridLines: some View {
        VStack(spacing: 0) {
            ForEach(Array(hours.dropLast()), id: \.self) { _ in
                Rectangle()
                    .fill(.separator.opacity(0.8))
                    .frame(height: 0.5)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .overlay(alignment: .leading) {
            Rectangle().fill(.separator.opacity(0.6)).frame(width: 0.5)
        }
    }
}

/// One agenda event: the calendar's colour, and a red outline while it
/// overlaps something unresolved.
public struct EventBlock: View {
    public var event: AgendaEvent
    public var isConflicting: Bool
    public var compact: Bool

    public init(event: AgendaEvent, isConflicting: Bool = false, compact: Bool = false) {
        self.event = event
        self.isConflicting = isConflicting
        self.compact = compact
    }

    public var body: some View {
        let color = Palette.calendarColor(event.colorIndex)
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        HStack(spacing: 0) {
            color.frame(width: 3)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 3) {
                    if isConflicting {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .imageScale(.small)
                    }
                    Text(event.title)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(compact ? 1 : 2)
                }
                if !compact {
                    Text(event.location.isEmpty ? event.timeRange : event.location)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(color.opacity(event.allowsOverlap ? 0.1 : 0.2))
        .clipShape(shape)
        .overlay {
            if isConflicting {
                shape.strokeBorder(.red, lineWidth: 1.5)
            } else if event.allowsOverlap {
                shape.strokeBorder(color.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
        }
        .contentShape(shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(.isButton)
    }

    private var accessibilityText: String {
        var parts = [event.title, Agenda.dayNames[event.day], event.timeRange]
        if !event.location.isEmpty { parts.append(event.location) }
        if isConflicting { parts.append("en conflit") }
        return parts.joined(separator: ", ")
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
                HStack(spacing: 0) {
                    Circle().fill(.red).frame(width: 7, height: 7)
                    Rectangle().fill(.red).frame(height: 1.5)
                }
                .offset(x: -3.5, y: CGFloat(minute) * perMinute - 3.5)
                .accessibilityHidden(true)
            }
        }
        .allowsHitTesting(false)
    }
}

/// A row for lists of agenda events: on the watch, in conflicts, in imports.
public struct EventRow: View {
    public var event: AgendaEvent
    public var showsDay: Bool

    public init(event: AgendaEvent, showsDay: Bool = false) {
        self.event = event
        self.showsDay = showsDay
    }

    public var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(Palette.calendarColor(event.colorIndex))
                .frame(width: 4)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .font(.body.weight(.medium))
                    .lineLimit(2)
                Text(subtitle)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        var parts: [String] = []
        if showsDay {
            if let date = event.date {
                parts.append(date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
            } else {
                parts.append("\(Agenda.dayNames[event.day].lowercased()) chaque semaine")
            }
        }
        parts.append(event.timeRange)
        if !event.location.isEmpty { parts.append(event.location) }
        return parts.joined(separator: " · ")
    }
}
