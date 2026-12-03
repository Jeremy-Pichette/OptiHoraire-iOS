import SwiftUI
import OptiKit

/// The week as a grid of 30-minute cells. Drag across it to paint: the first
/// cell touched decides whether the stroke adds or removes availability.
struct AvailabilityEditor: View {
    @Binding var mask: WeekMask

    @State private var stroke: Bool?
    @State private var lastCell: Cell?
    @State private var paintedCells = 0

    private struct Cell: Equatable {
        var day: Int
        var slot: Int
    }

    #if os(macOS)
    private let rowHeight: CGFloat = 13
    #else
    private let rowHeight: CGFloat = 15
    #endif
    private let spacing: CGFloat = 2
    private let gutter: CGFloat = 40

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

            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .trailing, spacing: 0) {
                    ForEach(Array(stride(from: 0, to: Week.slotsPerDay, by: 2)), id: \.self) { slot in
                        Text(Week.time(atSlot: slot))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(height: (rowHeight + spacing) * 2, alignment: .top)
                            .offset(y: -5)
                    }
                }
                .frame(width: gutter - 6, alignment: .trailing)
                .padding(.trailing, 6)

                GeometryReader { proxy in
                    Canvas { context, size in
                        draw(in: &context, size: size)
                    }
                    .contentShape(.rect)
                    .gesture(paintGesture(size: proxy.size))
                }
                .frame(height: CGFloat(Week.slotsPerDay) * (rowHeight + spacing))
            }
            .accessibilityElement()
            .accessibilityLabel("Grille des disponibilités")
            .accessibilityValue("\(Week.hours(mask.count)) disponibles par semaine")
            .accessibilityActions {
                ForEach(Preset.allCases, id: \.self) { preset in
                    Button(preset.label) { apply(preset) }
                }
            }

            HStack {
                Text("\(Week.hours(mask.count)) par semaine")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                Spacer()
                Menu("Préréglages") {
                    ForEach(Preset.allCases, id: \.self) { preset in
                        Button(preset.label) { apply(preset) }
                    }
                }
                .fixedSize()
            }
        }
        .padding(.vertical, 6)
        .sensoryFeedback(.selection, trigger: paintedCells)
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let width = (size.width - spacing * CGFloat(Week.dayCount - 1)) / CGFloat(Week.dayCount)
        for day in Week.days {
            for slot in Week.slots {
                let rect = CGRect(
                    x: CGFloat(day) * (width + spacing),
                    y: CGFloat(slot) * (rowHeight + spacing),
                    width: width,
                    height: rowHeight)
                let path = Path(roundedRect: rect, cornerRadius: 3, style: .continuous)
                if mask[day, slot] {
                    context.fill(path, with: .color(.accentColor))
                } else {
                    context.fill(path, with: .color(.secondary.opacity(0.14)))
                }
            }
        }
    }

    private func paintGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard let cell = cell(at: value.location, in: size), cell != lastCell else { return }
                let paint = stroke ?? !mask[cell.day, cell.slot]
                stroke = paint
                lastCell = cell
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

    private enum Preset: CaseIterable {
        case wholeWeek, mornings, afternoons, none

        var label: String {
            switch self {
            case .wholeWeek: "Toute la semaine"
            case .mornings: "Matins (08:00–12:00)"
            case .afternoons: "Après-midis (13:00–18:00)"
            case .none: "Aucune disponibilité"
            }
        }
    }

    private func apply(_ preset: Preset) {
        withAnimation(.snappy) {
            switch preset {
            case .wholeWeek: mask = .full
            case .mornings: mask = .everyDay(slots: 0..<8)
            case .afternoons: mask = .everyDay(slots: 10..<20)
            case .none: mask = .empty
            }
        }
    }
}
