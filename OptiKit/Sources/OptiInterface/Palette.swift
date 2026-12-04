import SwiftUI
import OptiKit
#if os(macOS)
import AppKit
#elseif !os(watchOS)
import UIKit
#endif

/// Each subject keeps the same color everywhere: sections of the same course
/// (FRA-0001, FRA-0002) share it, so a week reads at a glance.
///
/// The colors are not the system hues: they are eight steps chosen for the
/// app's paper-and-ink look, each in four appearances (light, dark, and both
/// with Increase Contrast). Every one is at least 3:1 against the light and
/// dark backgrounds (4.5:1 with Increase Contrast), and the order keeps
/// neighbours apart for protanopia and deuteranopia (OKLab, Machado 2009
/// simulation: ΔE ≥ 8 between consecutive slots, ≥ 17 for normal vision).
/// Red is left out on purpose: it is the signal color, kept for conflicts
/// and the "now" line.
///
/// A color is never the only cue. Each slot also has a shape (`symbol`),
/// shown when Differentiate Without Color is on, and names stay on screen.
public struct Palette {
    /// Distinct colors before they repeat. Past this, the shape keeps courses
    /// apart: 8 colors and 10 shapes give 40 unique pairs.
    public static var slotCount: Int { swatches.count }

    private let indexByName: [String: Int]

    public init(_ dataset: Dataset) {
        var map: [String: Int] = [:]
        for course in dataset.courses where map[course.name] == nil {
            map[course.name] = map.count
        }
        indexByName = map
    }

    /// The course's position in the dataset; it picks both color and shape.
    public func index(for courseName: String) -> Int {
        indexByName[courseName] ?? 0
    }

    public func color(for courseName: String) -> Color {
        Self.color(slot: index(for: courseName))
    }

    /// A shape that tells the course apart without its color.
    public func symbol(for courseName: String) -> String {
        Self.symbol(slot: index(for: courseName))
    }

    public func color(for tint: Occurrence.Tint) -> Color {
        switch tint {
        case .course(let name): color(for: name)
        case .calendar(let index): Self.calendarColor(index)
        }
    }

    public func symbol(for tint: Occurrence.Tint) -> String {
        switch tint {
        case .course(let name): symbol(for: name)
        case .calendar(let index): Self.calendarSymbol(index)
        }
    }

    /// Agenda calendars take the same steps in the same order, so
    /// neighbouring calendars stay apart for every kind of color vision.
    public static func calendarColor(_ index: Int) -> Color {
        color(slot: index)
    }

    public static func calendarSymbol(_ index: Int) -> String {
        symbol(slot: index)
    }

    public static func color(slot: Int) -> Color {
        swatches[wrap(slot, swatches.count)].color
    }

    public static func symbol(slot: Int) -> String {
        symbols[wrap(slot, symbols.count)]
    }

    // MARK: - Fixed roles

    /// The icon's red: conflicts, errors and the "now" line. Never a course
    /// color. At least 4.5:1 as text on light and dark backgrounds.
    public static var signal: Color { signalSwatch.color }

    /// Secondary text that keeps 4.5:1 on tinted blocks and grouped
    /// backgrounds, where the system's secondary gray falls short.
    public static var secondaryText: Color { secondarySwatch.color }

    /// An opaque surface for Reduce Transparency: white in light, the grouped
    /// cell gray in dark, black with Increase Contrast.
    public static var opaqueSurface: Color { surfaceSwatch.color }

    // MARK: - Values

    /// Light, dark, light + Increase Contrast, dark + Increase Contrast.
    /// The order is what keeps neighbours apart: do not re-sort it.
    private static let swatches: [Swatch] = [
        Swatch(0x2B6CC4, 0x5B97E8, 0x1E55A8, 0x86B6F7), // blue
        Swatch(0xC05A12, 0xE07D3C, 0x9C4508, 0xF7A876), // orange
        Swatch(0x008A7A, 0x1FB09E, 0x006B62, 0x5ED8C6), // teal
        Swatch(0x9A5530, 0xC77E55, 0x80401A, 0xE8A47A), // brown
        Swatch(0x7451C9, 0x9A80EE, 0x5A3AAE, 0xC1B0FA), // violet
        Swatch(0x9A7000, 0xC29516, 0x7A5800, 0xEDC65A), // ochre
        Swatch(0xB83A7E, 0xE06AA4, 0x962D66, 0xF79FCB), // magenta
        Swatch(0x3A7F2E, 0x5AAE4A, 0x2C6622, 0x8FD67F), // green
    ]

    /// Ten filled shapes, a count prime to eight, so color and shape cycle
    /// out of step.
    private static let symbols: [String] = [
        "circle.fill", "square.fill", "triangle.fill", "diamond.fill", "hexagon.fill",
        "star.fill", "seal.fill", "pentagon.fill", "shield.fill", "capsule.fill",
    ]

    private static let signalSwatch = Swatch(0xC41A12, 0xFF5A4E, 0xA8140D, 0xFF7B70)
    private static let secondarySwatch = Swatch(0x4A4A50, 0xAEAEB4, 0x303035, 0xE0E0E5)
    private static let surfaceSwatch = Swatch(0xFFFFFF, 0x1C1C1E, 0xFFFFFF, 0x000000)

    private static func wrap(_ index: Int, _ count: Int) -> Int {
        ((index % count) + count) % count
    }
}

/// One color in four appearances, resolved by the system whenever the
/// appearance or the contrast setting changes.
nonisolated struct Swatch: Hashable, Sendable {
    let light: UInt32
    let dark: UInt32
    let lightHighContrast: UInt32
    let darkHighContrast: UInt32

    init(_ light: UInt32, _ dark: UInt32, _ lightHighContrast: UInt32, _ darkHighContrast: UInt32) {
        self.light = light
        self.dark = dark
        self.lightHighContrast = lightHighContrast
        self.darkHighContrast = darkHighContrast
    }

    func value(dark isDark: Bool, highContrast: Bool) -> UInt32 {
        switch (isDark, highContrast) {
        case (false, false): light
        case (true, false): dark
        case (false, true): lightHighContrast
        case (true, true): darkHighContrast
        }
    }

    static func components(_ rgb: UInt32) -> (red: Double, green: Double, blue: Double) {
        (Double((rgb >> 16) & 0xFF) / 255, Double((rgb >> 8) & 0xFF) / 255, Double(rgb & 0xFF) / 255)
    }

    var color: Color {
        let swatch = self
        #if os(watchOS)
        // The watch is always dark.
        let c = Swatch.components(swatch.dark)
        return Color(.sRGB, red: c.red, green: c.green, blue: c.blue, opacity: 1)
        #elseif os(macOS)
        return Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [
                .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
            ])
            let isDark = match == .darkAqua || match == .accessibilityHighContrastDarkAqua
            let isHigh = match == .accessibilityHighContrastAqua || match == .accessibilityHighContrastDarkAqua
            let c = Swatch.components(swatch.value(dark: isDark, highContrast: isHigh))
            return NSColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: 1)
        })
        #else
        return Color(uiColor: UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            let isHigh = traits.accessibilityContrast == .high
            let c = Swatch.components(swatch.value(dark: isDark, highContrast: isHigh))
            return UIColor(red: c.red, green: c.green, blue: c.blue, alpha: 1)
        })
        #endif
    }
}
