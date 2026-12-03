import SwiftUI
import OptiKit

/// Monday to Friday, side by side, with each lesson drawn at its time.
/// Lessons that run at the same time (other groups, other rooms) share the
/// column in lanes, the way Calendar shows overlapping events.
public struct WeekGrid: View {
    public var lessons: [Lesson]
    public var palette: Palette
    public var slotHeight: CGFloat
    public var showsNow: Bool
    public var onSelect: ((Lesson) -> Void)?

    public init(
        lessons: [Lesson],
        palette: Palette,
        slotHeight: CGFloat = WeekGrid.defaultSlotHeight,
        showsNow: Bool = true,
        onSelect: ((Lesson) -> Void)? = nil
    ) {
        self.lessons = lessons
        self.palette = palette
        self.slotHeight = slotHeight
        self.showsNow = showsNow
        self.onSelect = onSelect
    }

    public static var defaultSlotHeight: CGFloat {
        #if os(tvOS)
        34
        #elseif os(macOS)
        24
        #else
        26
        #endif
    }

    private var gutterWidth: CGFloat { slotHeight * 1.7 }

    public var body: some View {
        VStack(spacing: 0) {
            header
            HStack(alignment: .top, spacing: 0) {
                hourLabels
                ForEach(Week.days, id: \.self) { day in
                    DayColumn(
                        day: day,
                        lessons: lessons.filter { $0.day == day },
                        palette: palette,
                        slotHeight: slotHeight,
                        showsNow: showsNow,
                        onSelect: onSelect)
                }
            }
        }
    }

    private var header: some View {
        TimelineView(.everyMinute) { context in
            let today = Agenda.weekday(of: context.date)
            HStack(spacing: 0) {
                Color.clear.frame(width: gutterWidth, height: 1)
                ForEach(Week.days, id: \.self) { day in
                    Text(Week.shortDayNames[day])
                        .font(.subheadline.weight(day == today ? .bold : .medium))
                        .foregroundStyle(day == today ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel(Week.dayNames[day])
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .padding(.bottom, 8)
        }
    }

    private var hourLabels: some View {
        VStack(alignment: .trailing, spacing: 0) {
            ForEach(Array(stride(from: 0, to: Week.slotsPerDay, by: 2)), id: \.self) { slot in
                Text(Week.time(atSlot: slot))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(height: slotHeight * 2, alignment: .top)
                    .offset(y: -6)
            }
        }
        .frame(width: gutterWidth, alignment: .trailing)
        .padding(.trailing, 6)
        .accessibilityHidden(true)
    }
}

private struct DayColumn: View {
    let day: Int
    let lessons: [Lesson]
    let palette: Palette
    let slotHeight: CGFloat
    let showsNow: Bool
    let onSelect: ((Lesson) -> Void)?

    var body: some View {
        let lanes = LaneLayout(lessons.map { (id: $0.id, start: $0.start, end: $0.end) })
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .topLeading) {
                gridLines
                ForEach(lessons) { lesson in
                    let lane = lanes.position(of: lesson.id)
                    let laneWidth = width / CGFloat(lane.count)
                    LessonBlock(lesson: lesson, color: palette.color(for: lesson.courseName), compact: lane.count > 1)
                        .frame(width: laneWidth - 2, height: CGFloat(lesson.length) * slotHeight - 2)
                        .offset(x: CGFloat(lane.index) * laneWidth + 1, y: CGFloat(lesson.start) * slotHeight + 1)
                        .onTapGesture { onSelect?(lesson) }
                }
                if showsNow {
                    NowLine(day: day, slotHeight: slotHeight)
                }
            }
        }
        .frame(height: CGFloat(Week.slotsPerDay) * slotHeight)
        .frame(maxWidth: .infinity)
    }

    private var gridLines: some View {
        VStack(spacing: 0) {
            ForEach(Week.slots, id: \.self) { slot in
                Rectangle()
                    .fill(.separator.opacity(slot.isMultiple(of: 2) ? 0.9 : 0.35))
                    .frame(height: 0.5)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .overlay(alignment: .leading) {
            Rectangle().fill(.separator.opacity(0.6)).frame(width: 0.5)
        }
    }
}

/// One lesson on the grid: a tinted card with a solid leading edge.
public struct LessonBlock: View {
    public var lesson: Lesson
    public var color: Color
    public var compact: Bool

    public init(lesson: Lesson, color: Color, compact: Bool = false) {
        self.lesson = lesson
        self.color = color
        self.compact = compact
    }

    public var body: some View {
        HStack(spacing: 0) {
            color.frame(width: 3)
            VStack(alignment: .leading, spacing: 1) {
                Text(lesson.courseName)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(lesson.length > 2 ? 2 : 1)
                if !compact || lesson.length > 3 {
                    Text(lesson.roomName)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(color.opacity(0.18))
        .clipShape(.rect(cornerRadius: 6, style: .continuous))
        .contentShape(.rect(cornerRadius: 6, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(lesson.courseName), \(Week.dayNames[lesson.day]), \(lesson.timeRange), \(lesson.roomName)")
        .accessibilityAddTraits(.isButton)
    }
}

/// The red "now" rule across today's column, as in Calendar.
private struct NowLine: View {
    let day: Int
    let slotHeight: CGFloat

    var body: some View {
        TimelineView(.everyMinute) { context in
            let minute = Agenda.minuteOfDay(context.date) - Week.firstMinute
            let span = Week.slotsPerDay * Week.minutesPerSlot
            if Agenda.weekday(of: context.date) == day, (0..<span).contains(minute) {
                let y = CGFloat(minute) / CGFloat(Week.minutesPerSlot) * slotHeight
                HStack(spacing: 0) {
                    Circle().fill(.red).frame(width: 7, height: 7)
                    Rectangle().fill(.red).frame(height: 1.5)
                }
                .offset(x: -3.5, y: y - 3.5)
                .accessibilityHidden(true)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Assigns overlapping items to side-by-side lanes. Items in the same
/// cluster of overlaps share the cluster's lane count, so widths line up.
struct LaneLayout {
    typealias Item = (id: String, start: Int, end: Int)
    private var positions: [String: (index: Int, count: Int)] = [:]

    init(_ items: [Item]) {
        let sorted = items.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
        var cluster: [(id: String, lane: Int)] = []
        var laneEnds: [Int] = []
        var clusterEnd = Int.min
        var result: [String: (index: Int, count: Int)] = [:]

        func flush() {
            let count = max(laneEnds.count, 1)
            for entry in cluster {
                result[entry.id] = (index: entry.lane, count: count)
            }
            cluster.removeAll()
            laneEnds.removeAll()
        }

        for item in sorted {
            if item.start >= clusterEnd { flush() }
            if let free = laneEnds.firstIndex(where: { $0 <= item.start }) {
                laneEnds[free] = item.end
                cluster.append((id: item.id, lane: free))
            } else {
                laneEnds.append(item.end)
                cluster.append((id: item.id, lane: laneEnds.count - 1))
            }
            clusterEnd = max(clusterEnd, item.end)
        }
        flush()
        positions = result
    }

    func position(of id: String) -> (index: Int, count: Int) {
        positions[id] ?? (index: 0, count: 1)
    }
}
