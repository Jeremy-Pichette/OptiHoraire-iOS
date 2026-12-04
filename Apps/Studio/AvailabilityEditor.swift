import SwiftUI
import OptiKit

/// The week as a grid of 30-minute cells. Drag across it to paint: the first
/// cell touched decides whether the stroke adds or removes availability.
///
/// The same grid answers to the keyboard (arrows move, Space toggles,
/// Shift + arrow carries the current cell’s state along) and, for VoiceOver,
/// Voice Control and Switch Control, is represented as one switch per
/// half hour, grouped by day.
struct AvailabilityEditor: View {
    @Binding var mask: WeekMask

    @State private var stroke: Bool?
    @State private var lastCell: Cell?
    @State private var paintedCells = 0
    @State private var cursor = Cell(day: 0, slot: 0)
    @FocusState private var isFocused: Bool

    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.colorSchemeContrast) private var contrast

    private struct Cell: Equatable {
        var day: Int
        var slot: Int
    }

    /// How the canvas draws, captured in `body` so every change redraws it.
    private struct Look {
        var outlined: Bool
        var cursor: Cell?
    }

    #if os(macOS)
    @ScaledMetric(relativeTo: .caption2) private var rowHeight: CGFloat = 13
    #else
    @ScaledMetric(relativeTo: .caption2) private var rowHeight: CGFloat = 15
    #endif
    @ScaledMetric(relativeTo: .caption2) private var gutter: CGFloat = 40
    private let spacing: CGFloat = 2

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 0) {
                Color.clear.frame(width: gutter, height: 1)
                ForEach(Week.days, id: \.self) { day in
                    Text(Week.shortDayNames[day])
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)

            grid

            ViewThatFits(in: .horizontal) {
                HStack {
                    total
                    Spacer()
                    presets
                }
                VStack(alignment: .leading, spacing: 8) {
                    total
                    presets
                }
            }
        }
        .padding(.vertical, 6)
        .haptic(.selection, trigger: paintedCells)
    }

    private var grid: some View {
        // Without colour cues, or with more contrast, free cells become
        // outlines and available ones stay solid: the difference is a shape.
        let look = Look(
            outlined: differentiateWithoutColor || contrast == .increased,
            cursor: isFocused ? cursor : nil)
        return HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .trailing, spacing: 0) {
                ForEach(Array(stride(from: 0, to: Week.slotsPerDay, by: 2)), id: \.self) { slot in
                    Text(Week.time(atSlot: slot))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(height: (rowHeight + spacing) * 2, alignment: .top)
                        .offset(y: -rowHeight / 3)
                }
            }
            .frame(width: gutter - 6, alignment: .trailing)
            .padding(.trailing, 6)

            GeometryReader { proxy in
                Canvas { context, size in
                    draw(in: &context, size: size, look: look)
                }
                .contentShape(.rect)
                .gesture(paintGesture(size: proxy.size))
                .focusable(interactions: .edit)
                .focused($isFocused)
                .focusEffectDisabled()
                .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow, .space, .return]) { press in
                    handle(press)
                }
            }
            .frame(height: CGFloat(Week.slotsPerDay) * (rowHeight + spacing))
        }
        .accessibilityRepresentation {
            VStack {
                ForEach(Week.days, id: \.self) { day in
                    VStack {
                        ForEach(Week.slots, id: \.self) { slot in
                            Toggle(isOn: binding(day: day, slot: slot)) {
                                Text("\(Week.dayNames[day]), \(PlanningSpeech.range(slots: slot, length: 1))")
                            }
                            .accessibilityValue(mask[day, slot] ? String(localized: "Disponible") : String(localized: "Non disponible"))
                            .accessibilityActions {
                                Button("Tout le \(PlanningSpeech.weekday(day)) disponible") { setDay(day, to: true) }
                                Button("Tout le \(PlanningSpeech.weekday(day)) non disponible") { setDay(day, to: false) }
                            }
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("\(Week.dayNames[day])\u{00A0}: \(summary(of: day))")
                }
            }
        }
    }

    private var total: some View {
        Text("\(Week.hours(mask.count)) par semaine")
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(.secondary)
            .accessibilityLabel("\(PlanningSpeech.hours(mask.count)) disponibles par semaine")
    }

    private var presets: some View {
        Menu("Préréglages") {
            ForEach(Preset.allCases, id: \.self) { preset in
                Button(preset.label) { apply(preset) }
            }
        }
        .fixedSize()
        .accessibilityInputLabels([Text("Préréglages"), Text("Préréglages des disponibilités")])
    }

    // MARK: Drawing

    private func draw(in context: inout GraphicsContext, size: CGSize, look: Look) {
        let width = cellWidth(in: size)
        for day in Week.days {
            for slot in Week.slots {
                let rect = cellRect(day: day, slot: slot, width: width)
                let path = Path(roundedRect: rect, cornerRadius: 3, style: .continuous)
                if mask[day, slot] {
                    context.fill(path, with: .color(.accentColor))
                } else if look.outlined {
                    let inset = Path(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 3, style: .continuous)
                    context.stroke(inset, with: .color(.secondary), lineWidth: 1)
                } else {
                    context.fill(path, with: .color(.secondary.opacity(0.14)))
                }
            }
        }
        // Keyboard focus: a red ring, the app's one chromatic accent, which
        // stands out against both ink-filled and empty cells.
        if let cursor = look.cursor {
            let rect = cellRect(day: cursor.day, slot: cursor.slot, width: width).insetBy(dx: -1.5, dy: -1.5)
            let ring = Path(roundedRect: rect, cornerRadius: 4, style: .continuous)
            context.stroke(ring, with: .color(.red), lineWidth: 2)
        }
    }

    private func cellWidth(in size: CGSize) -> CGFloat {
        (size.width - spacing * CGFloat(Week.dayCount - 1)) / CGFloat(Week.dayCount)
    }

    private func cellRect(day: Int, slot: Int, width: CGFloat) -> CGRect {
        CGRect(
            x: CGFloat(day) * (width + spacing),
            y: CGFloat(slot) * (rowHeight + spacing),
            width: width,
            height: rowHeight)
    }

    // MARK: Touch and pointer

    private func paintGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard let cell = cell(at: value.location, in: size), cell != lastCell else { return }
                let paint = stroke ?? !mask[cell.day, cell.slot]
                stroke = paint
                lastCell = cell
                cursor = cell
                if mask[cell.day, cell.slot] != paint {
                    mask[cell.day, cell.slot] = paint
                    paintedCells += 1
                }
            }
            .onEnded { _ in
                stroke = nil
                lastCell = nil
            }
    }

    private func cell(at point: CGPoint, in size: CGSize) -> Cell? {
        guard size.width > 0, point.x >= 0, point.y >= 0 else { return nil }
        let day = Int(point.x / (size.width / CGFloat(Week.dayCount)))
        let slot = Int(point.y / (rowHeight + spacing))
        guard Week.days.contains(day), Week.slots.contains(slot) else { return nil }
        return Cell(day: day, slot: slot)
    }

    // MARK: Keyboard

    /// Arrows move the cursor, Space or Return toggles the cell under it,
    /// Shift + arrow copies the current cell’s state onto the next one.
    /// No animation and no haptic: keyboard edits repeat quickly.
    private func handle(_ press: KeyPress) -> KeyPress.Result {
        if press.key == .space || press.key == .return {
            mask[cursor.day, cursor.slot].toggle()
            return .handled
        }
        let carried = mask[cursor.day, cursor.slot]
        var next = cursor
        switch press.key {
        case .upArrow: next.slot = max(0, cursor.slot - 1)
        case .downArrow: next.slot = min(Week.slotsPerDay - 1, cursor.slot + 1)
        case .leftArrow: next.day = max(0, cursor.day - 1)
        case .rightArrow: next.day = min(Week.dayCount - 1, cursor.day + 1)
        default: return .ignored
        }
        cursor = next
        if press.modifiers.contains(.shift) {
            mask[next.day, next.slot] = carried
        }
        return .handled
    }

    // MARK: Accessibility

    private func binding(day: Int, slot: Int) -> Binding<Bool> {
        Binding {
            mask[day, slot]
        } set: { newValue in
            mask[day, slot] = newValue
        }
    }

    private func setDay(_ day: Int, to available: Bool) {
        if available {
            mask.formUnion(.day(day))
        } else {
            mask.subtract(.day(day))
        }
    }

    /// « disponible de 8 h à 12 h et de 13 h à 18 h ».
    private func summary(of day: Int) -> String {
        var runs: [String] = []
        var start: Int?
        for slot in 0...Week.slotsPerDay {
            let isOn = slot < Week.slotsPerDay && mask[day, slot]
            if isOn, start == nil {
                start = slot
            } else if !isOn, let first = start {
                runs.append(PlanningSpeech.range(slots: first, length: slot - first))
                start = nil
            }
        }
        if runs.isEmpty { return String(localized: "aucune disponibilité") }
        if mask.contains(.day(day)) { return String(localized: "disponible toute la journée") }
        let list = PlanningSpeech.list(runs)
        return String(localized: "disponible \(list)")
    }

    // MARK: Presets

    private enum Preset: CaseIterable {
        case wholeWeek, mornings, afternoons, none

        var label: String {
            switch self {
            case .wholeWeek: String(localized: "Toute la semaine")
            case .mornings: String(localized: "Matins (8 h à 12 h)")
            case .afternoons: String(localized: "Après-midis (13 h à 18 h)")
            case .none: String(localized: "Aucune disponibilité")
            }
        }
    }

    private func apply(_ preset: Preset) {
        switch preset {
        case .wholeWeek: mask = .full
        case .mornings: mask = .everyDay(slots: 0..<8)
        case .afternoons: mask = .everyDay(slots: 10..<20)
        case .none: mask = .empty
        }
        let hours = PlanningSpeech.hours(mask.count)
        AccessibilityNotification.Announcement(String(localized: "\(hours) disponibles par semaine")).post()
    }
}

/// Spoken forms of the planning week, so VoiceOver reads « de 8 h 30 à
/// 10 h » (« from 8:30 AM to 10 AM ») rather than the digits and dash shown
/// on screen. Everything follows the user's language and region.
enum PlanningSpeech {
    /// « 8 h », « 8 h 30 » in French; « 8 AM », « 8:30 AM » in US English.
    static func time(minutes: Int) -> String {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: .now)
        let date = calendar.date(byAdding: .minute, value: minutes, to: day) ?? day
        return date.formatted(date: .omitted, time: .shortened)
    }

    static func time(atSlot slot: Int) -> String {
        time(minutes: Week.firstMinute + slot * Week.minutesPerSlot)
    }

    /// « de 8 h 30 à 10 h ».
    static func range(slots start: Int, length: Int) -> String {
        let from = time(atSlot: start)
        let to = time(atSlot: start + length)
        return String(localized: "de \(from) à \(to)")
    }

    /// « de 8 h 30 à 10 h », from minutes since midnight.
    static func range(minutes start: Int, to end: Int) -> String {
        let from = time(minutes: start)
        let to = time(minutes: end)
        return String(localized: "de \(from) à \(to)")
    }

    /// « 3 heures », « 1 heure, 30 minutes », for a number of 30-minute slots.
    static func hours(_ slots: Int) -> String {
        Duration.seconds(slots * 30 * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide))
    }

    /// The weekday in running text: « lundi » in French, « Monday » in
    /// English. Planning days start on Monday (0).
    static func weekday(_ day: Int) -> String {
        let symbols = Calendar.current.weekdaySymbols
        return symbols[(day + 1) % symbols.count]
    }

    /// « a, b et c », « a, b, and c ».
    static func list(_ items: [String]) -> String {
        items.formatted(.list(type: .and))
    }
}
