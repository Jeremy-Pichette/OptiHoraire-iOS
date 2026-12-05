import SwiftUI
import OptiKit

/// How a week is laid out.
public enum ScheduleLayout: Hashable, Sendable {
    /// The grid while its columns stay readable; one list per day once they
    /// don't (large accessibility text sizes, narrow windows).
    case automatic
    /// Days side by side, always.
    case grid
    /// One section per day, always.
    case list
}

/// Monday to Friday, side by side, with each lesson drawn at its time.
/// Lessons that run at the same time (other groups, other rooms) share the
/// column in lanes, the way Calendar shows overlapping events.
///
/// Accessibility: each day is a VoiceOver container read top to bottom
/// (day heading, then its lessons in time order), with a "Jours" rotor to
/// jump between days. Each lesson reads its name, day, time in words, room
/// and teacher; activating it is the same as tapping it, and the actions
/// given with `actions(_:)` appear in the Actions rotor and the context menu.
/// The hour height follows Dynamic Type, and with `.automatic` the grid turns
/// into a list per day when the columns would get too narrow.
public struct WeekGrid: View {
    public var lessons: [Lesson]
    public var palette: Palette
    public var slotHeight: CGFloat
    public var showsNow: Bool
    public var layout: ScheduleLayout
    public var onSelect: ((Lesson) -> Void)?
    private var actionProvider: ((Lesson) -> [ScheduleAction])?

    @ScaledMetric(relativeTo: .caption2) private var typeScale: CGFloat = 1
    @ScaledMetric(relativeTo: .caption2) private var minimumColumnWidth: CGFloat = 64
    @ScaledMetric(relativeTo: .caption2) private var labelInset: CGFloat = 10
    @Namespace private var dayRotor

    public init(
        lessons: [Lesson],
        palette: Palette,
        slotHeight: CGFloat = WeekGrid.defaultSlotHeight,
        showsNow: Bool = true,
        layout: ScheduleLayout = .automatic,
        onSelect: ((Lesson) -> Void)? = nil
    ) {
        self.lessons = lessons
        self.palette = palette
        self.slotHeight = slotHeight
        self.showsNow = showsNow
        self.layout = layout
        self.onSelect = onSelect
    }

    public static var defaultSlotHeight: CGFloat {
        #if os(tvOS)
        34
        #elseif os(macOS)
        26
        #else
        30
        #endif
    }

    /// Adds actions to every lesson (context menu and VoiceOver actions).
    public func actions(_ provider: @escaping (Lesson) -> [ScheduleAction]) -> WeekGrid {
        var copy = self
        copy.actionProvider = provider
        return copy
    }

    /// Grows with the text size, within reason: past 2.5× the per-day list
    /// reads better anyway.
    private var scaledSlotHeight: CGFloat {
        slotHeight * min(max(typeScale, 0.85), 2.5)
    }

    public var body: some View {
        AdaptiveSchedule(layout: layout, minimumGridWidth: minimumColumnWidth * CGFloat(Week.dayCount) + 40) {
            grid
        } list: {
            WeekDayList(
                lessons: lessons, palette: palette, rotor: dayRotor,
                onSelect: onSelect, actions: actionProvider)
        }
        .accessibilityRotor(Text("Jours", bundle: .module, comment: "Rotor VoiceOver des jours de la semaine")) {
            ForEach(Array(Week.days), id: \.self) { day in
                AccessibilityRotorEntry(Text(verbatim: Week.dayNames[day]), id: day, in: dayRotor)
            }
        }
    }

    private var grid: some View {
        let slotHeight = scaledSlotHeight
        return HStack(alignment: .top, spacing: 0) {
            hourLabels(slotHeight: slotHeight)
            ForEach(Array(Week.days), id: \.self) { day in
                VStack(spacing: 0) {
                    WeekDayHeader(day: day)
                        .accessibilityRotorEntry(id: day, in: dayRotor)
                    Color.clear.frame(height: labelInset)
                    DayColumn(
                        day: day,
                        lessons: lessons
                            .filter { $0.day == day }
                            .sorted { ($0.start, $0.end) < ($1.start, $1.end) },
                        palette: palette,
                        slotHeight: slotHeight,
                        showsNow: showsNow,
                        onSelect: onSelect,
                        actions: actionProvider)
                }
                .accessibilityElement(children: .contain)
            }
        }
    }

    private func hourLabels(slotHeight: CGFloat) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            // Same height as the day headings, so the hours line up.
            WeekDayHeader.sizer
            Color.clear.frame(width: 1, height: labelInset)
            ForEach(Array(stride(from: 0, to: Week.slotsPerDay, by: 2)), id: \.self) { slot in
                Text(verbatim: SpokenTime.hourLabel(Week.firstMinute + slot * Week.minutesPerSlot))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(Palette.secondaryStyle)
                    .fixedSize()
                    .alignmentGuide(.top) { $0[VerticalAlignment.center] }
                    .frame(height: slotHeight * 2, alignment: .top)
            }
        }
        .padding(.trailing, 8)
        .accessibilityHidden(true)
    }
}

// MARK: - Grid pieces

/// The day's name above its column: "Lundi", "Lun" or a squeezed "Lun",
/// whichever fits; VoiceOver always hears the full name.
private struct WeekDayHeader: View {
    let day: Int

    static var sizer: some View {
        Text(verbatim: Week.shortDayNames[0])
            .font(.subheadline.weight(.bold))
            .lineLimit(1)
            .padding(.bottom, 8)
            .hidden()
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
            let isToday = Agenda.weekday(of: context.date) == day
            DayName(full: Week.dayNames[day], short: Week.shortDayNames[day])
                .font(.subheadline.weight(isToday ? .bold : .medium))
                .foregroundStyle(isToday ? AnyShapeStyle(.tint) : Palette.secondaryStyle)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 8)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(todayLabel(isToday: isToday, name: Week.dayNames[day]))
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// A day heading as VoiceOver reads it: "Aujourd’hui, lundi"-style when it
/// is today, the plain name otherwise.
func todayLabel(isToday: Bool, name: String) -> Text {
    isToday ? Text("Aujourd’hui, \(name)", bundle: .module, comment: "En-tête de jour lu par VoiceOver") : Text(verbatim: name)
}

/// A name that never truncates: the full word, the abbreviation, then the
/// abbreviation scaled down.
struct DayName: View {
    let full: String
    let short: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(verbatim: full).lineLimit(1).fixedSize()
            Text(verbatim: short).lineLimit(1).fixedSize()
            Text(verbatim: short).lineLimit(1).minimumScaleFactor(0.5)
        }
    }
}

/// `select(value)` as a plain action, or nothing when there is no handler.
func bound<Value>(_ select: ((Value) -> Void)?, _ value: Value) -> (() -> Void)? {
    guard let select else { return nil }
    return { select(value) }
}

private struct DayColumn: View {
    let day: Int
    let lessons: [Lesson]
    let palette: Palette
    let slotHeight: CGFloat
    let showsNow: Bool
    let onSelect: ((Lesson) -> Void)?
    let actions: ((Lesson) -> [ScheduleAction])?

    var body: some View {
        let lanes = LaneLayout(lessons.map { (id: $0.id, start: $0.start, end: $0.end) })
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .topLeading) {
                GridLines(rows: Week.slotsPerDay, minorEvery: 2)
                ForEach(lessons) { lesson in
                    let lane = lanes.position(of: lesson.id)
                    let laneWidth = width / CGFloat(lane.count)
                    GridEntry(action: bound(onSelect, lesson), actions: actions?(lesson) ?? []) {
                        LessonBlock(
                            lesson: lesson,
                            color: palette.color(for: lesson.courseName),
                            compact: lane.count > 1,
                            symbol: palette.symbol(for: lesson.courseName))
                    }
                    .frame(width: max(laneWidth - BlockSpacing.horizontal, 0), height: max(CGFloat(lesson.length) * slotHeight - BlockSpacing.vertical, 0))
                    .offset(x: CGFloat(lane.index) * laneWidth + BlockSpacing.horizontal / 2, y: CGFloat(lesson.start) * slotHeight + BlockSpacing.vertical / 2)
                }
                if showsNow {
                    NowLine(day: day, slotHeight: slotHeight)
                }
            }
        }
        .frame(height: CGFloat(Week.slotsPerDay) * slotHeight)
        .frame(maxWidth: .infinity)
    }
}

/// Horizontal rules every row, stronger every `minorEvery` rows, and a
/// rule down the leading edge. Bolder with Increase Contrast.
struct GridLines: View {
    let rows: Int
    var minorEvery: Int = 1

    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let high = contrast == .increased
        VStack(spacing: 0) {
            ForEach(0..<max(rows, 1), id: \.self) { row in
                Rectangle()
                    .fill(.separator.opacity(row.isMultiple(of: minorEvery) ? (high ? 1 : 0.9) : (high ? 0.6 : 0.35)))
                    .frame(height: high ? 1 : 0.5)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .overlay(alignment: .leading) {
            Rectangle().fill(.separator.opacity(high ? 1 : 0.6)).frame(width: high ? 1 : 0.5)
        }
        .accessibilityHidden(true)
    }
}

/// One item on a time grid or in a day list: a button when it can be
/// selected, with a touch area of at least 44 pt (60 pt on visionOS), and
/// its actions in the context menu and the VoiceOver Actions rotor.
struct GridEntry<Content: View>: View {
    let action: (() -> Void)?
    let actions: [ScheduleAction]
    @ViewBuilder let content: Content

    var body: some View {
        if let action {
            Button(action: action) {
                content
                    .contentShape(MinimumHitShape(minHeight: Metrics.minimumHitTarget))
            }
            .gridButtonStyle()
            .accessibilityHint(Text("Affiche les détails.", bundle: .module))
            .scheduleActions(actions)
        } else {
            content
                .scheduleActions(actions)
        }
    }
}

extension View {
    @ViewBuilder
    fileprivate func gridButtonStyle() -> some View {
        #if os(tvOS)
        self.buttonStyle(.card)
        #elseif os(iOS) || os(visionOS)
        self.buttonStyle(.plain).hoverEffect()
        #else
        self.buttonStyle(.plain)
        #endif
    }
}

/// Picks the grid or the per-day list.
struct AdaptiveSchedule<GridContent: View, ListContent: View>: View {
    let layout: ScheduleLayout
    let minimumGridWidth: CGFloat
    let grid: GridContent
    let list: ListContent

    init(
        layout: ScheduleLayout,
        minimumGridWidth: CGFloat,
        @ViewBuilder grid: () -> GridContent,
        @ViewBuilder list: () -> ListContent
    ) {
        self.layout = layout
        self.minimumGridWidth = minimumGridWidth
        self.grid = grid()
        self.list = list()
    }

    var body: some View {
        switch layout {
        case .grid:
            grid
        case .list:
            list
        case .automatic:
            ViewThatFits(in: .horizontal) {
                grid.frame(minWidth: minimumGridWidth)
                list
            }
        }
    }
}

/// The opaque fill behind a block: the page's background (a solid surface
/// with Reduce Transparency), then the tint. Grid lines never show through.
struct BlockBackground: View {
    let color: Color
    let opacity: Double

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            if reduceTransparency {
                Palette.opaqueSurface
            } else {
                #if os(visionOS)
                // Sur le verre, `.background` sous la couleur à 18 % donnait
                // un gris ardoise terne : un voile léger et une couleur plus
                // dense gardent la teinte et le texte blanc lisible.
                Rectangle().fill(.black.opacity(0.12))
                #else
                Rectangle().fill(.background)
                #endif
            }
            #if os(visionOS)
            color.opacity(reduceTransparency ? opacity : min(opacity * 2.2, 0.5))
            #else
            color.opacity(opacity)
            #endif
        }
    }
}

/// The background of a row in a day list.
struct CardBackground: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        ZStack {
            if reduceTransparency {
                shape.fill(Palette.opaqueSurface)
            } else {
                shape.fill(.fill.quinary)
            }
            if reduceTransparency || contrast == .increased {
                shape.strokeBorder(.separator, lineWidth: 1)
            }
        }
    }
}

/// One lesson on the grid: a tinted card with a solid leading edge.
public struct LessonBlock: View {
    public var lesson: Lesson
    public var color: Color
    public var compact: Bool
    /// The course's shape, shown with Differentiate Without Color.
    public var symbol: String?

    @Environment(\.colorSchemeContrast) private var contrast

    public init(lesson: Lesson, color: Color, compact: Bool = false, symbol: String? = nil) {
        self.lesson = lesson
        self.color = color
        self.compact = compact
        self.symbol = symbol
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let high = contrast == .increased
        HStack(spacing: 0) {
            color.frame(width: high ? 4 : 3)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    ColorGlyph(color: color, symbol: symbol)
                    Text(lesson.courseName)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(lesson.length > 2 ? 2 : 1)
                }
                if !compact || lesson.length > 3 {
                    Text(lesson.roomName)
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
        .background { BlockBackground(color: color, opacity: high ? 0.24 : 0.18) }
        .clipShape(shape)
        .overlay {
            if high {
                shape.strokeBorder(color, lineWidth: 1)
            }
        }
        .contentShape(shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lesson.spokenDescription())
    }
}

/// The gap around each block on a time grid, so neighbours never touch.
enum BlockSpacing {
    static let horizontal: CGFloat = 4
    static let vertical: CGFloat = 3
}

// MARK: - Now

/// The red "now" rule across today's column, as in Calendar.
private struct NowLine: View {
    let day: Int
    let slotHeight: CGFloat

    var body: some View {
        TimelineView(.everyMinute) { context in
            let minute = Agenda.minuteOfDay(context.date) - Week.firstMinute
            let span = Week.slotsPerDay * Week.minutesPerSlot
            if Agenda.weekday(of: context.date) == day, (0..<span).contains(minute) {
                NowMarker(minute: minute, y: CGFloat(minute) / CGFloat(Week.minutesPerSlot) * slotHeight)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A dot and a rule in the signal red, thicker with Increase Contrast. It
/// glides to each new minute, and simply jumps with Reduce Motion.
struct NowMarker: View {
    let minute: Int
    let y: CGFloat

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let high = contrast == .increased
        let dot: CGFloat = high ? 9 : 7
        HStack(spacing: 0) {
            Circle().fill(Palette.signal).frame(width: dot, height: dot)
            Rectangle().fill(Palette.signal).frame(height: high ? 2.5 : 1.5)
        }
        .offset(x: -dot / 2, y: y - dot / 2)
        .animation(reduceMotion ? nil : .smooth(duration: 0.6), value: minute)
    }
}

// MARK: - List fallback

/// The week as one section per day, for large text or narrow widths.
private struct WeekDayList: View {
    let lessons: [Lesson]
    let palette: Palette
    let rotor: Namespace.ID
    let onSelect: ((Lesson) -> Void)?
    let actions: ((Lesson) -> [ScheduleAction])?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(Array(Week.days), id: \.self) { day in
                let todays = lessons
                    .filter { $0.day == day }
                    .sorted { ($0.start, $0.end) < ($1.start, $1.end) }
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: Week.dayNames[day])
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityRotorEntry(id: day, in: rotor)
                    if todays.isEmpty {
                        Text("Aucune séance", bundle: .module)
                            .font(.subheadline)
                            .foregroundStyle(Palette.secondaryStyle)
                    }
                    ForEach(todays) { lesson in
                        GridEntry(action: bound(onSelect, lesson), actions: actions?(lesson) ?? []) {
                            LessonRow(
                                lesson: lesson,
                                color: palette.color(for: lesson.courseName),
                                symbol: palette.symbol(for: lesson.courseName))
                                .frame(maxWidth: .infinity, minHeight: Metrics.minimumHitTarget, alignment: .leading)
                                .padding(12)
                                .background { CardBackground() }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: - Lanes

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
