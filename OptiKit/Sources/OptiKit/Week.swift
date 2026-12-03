import Foundation

/// The planning week: five days, 08:00 to 18:00, in 30-minute slots.
public enum Week {
    public static let dayCount = 5
    public static let slotsPerDay = 20
    public static let minutesPerSlot = 30
    public static let firstMinute = 8 * 60

    public static let dayNames = ["Lundi", "Mardi", "Mercredi", "Jeudi", "Vendredi"]
    public static let shortDayNames = ["Lun", "Mar", "Mer", "Jeu", "Ven"]

    public static var days: Range<Int> { 0..<dayCount }
    public static var slots: Range<Int> { 0..<slotsPerDay }

    /// "08:30" for slot 1.
    public static func time(atSlot slot: Int) -> String {
        let minutes = firstMinute + slot * minutesPerSlot
        return String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    /// Start and end time of a block, e.g. "10:00–11:30".
    public static func timeRange(start: Int, length: Int) -> String {
        "\(time(atSlot: start))–\(time(atSlot: start + length))"
    }

    /// Formats a number of slots as hours, French style: "1,5 h", "3 h".
    public static func hours(_ slots: Int) -> String {
        slots.isMultiple(of: 2) ? "\(slots / 2) h" : "\(slots / 2),5 h"
    }

    /// Formats minutes as "1 h 30", "45 min", "2 h".
    public static func duration(minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        switch (h, m) {
        case (0, _): return "\(m) min"
        case (_, 0): return "\(h) h"
        default: return "\(h) h \(String(format: "%02d", m))"
        }
    }
}

/// A set of (day, slot) cells packed into a single 128-bit word.
///
/// Bit `day * 20 + slot` is set when the cell belongs to the set. Every
/// constraint check in the solver is then one AND and one compare.
public struct WeekMask: Hashable, Sendable {
    public private(set) var bits: UInt128

    public init(bits: UInt128 = 0) {
        self.bits = bits
    }

    public static let empty = WeekMask()
    public static let full = WeekMask(bits: (UInt128(1) << (Week.dayCount * Week.slotsPerDay)) - 1)

    /// The cells from `start` to `start + length` (exclusive) on one day.
    public static func span(day: Int, start: Int, length: Int) -> WeekMask {
        precondition(length > 0 && start >= 0 && start + length <= Week.slotsPerDay)
        let run = (UInt128(1) << length) - 1
        return WeekMask(bits: run << (day * Week.slotsPerDay + start))
    }

    public static func day(_ day: Int) -> WeekMask {
        span(day: day, start: 0, length: Week.slotsPerDay)
    }

    /// Every day of the week, restricted to `slots`.
    public static func everyDay(slots: Range<Int>) -> WeekMask {
        Week.days.reduce(into: WeekMask()) { mask, day in
            mask.formUnion(.span(day: day, start: slots.lowerBound, length: slots.count))
        }
    }

    public subscript(day: Int, slot: Int) -> Bool {
        get { bits & Self.bit(day, slot) != 0 }
        set {
            if newValue {
                bits |= Self.bit(day, slot)
            } else {
                bits &= ~Self.bit(day, slot)
            }
        }
    }

    public var isEmpty: Bool { bits == 0 }
    public var count: Int { bits.nonzeroBitCount }

    public func contains(_ other: WeekMask) -> Bool { bits & other.bits == other.bits }
    public func intersects(_ other: WeekMask) -> Bool { bits & other.bits != 0 }

    public func union(_ other: WeekMask) -> WeekMask { WeekMask(bits: bits | other.bits) }
    public func intersection(_ other: WeekMask) -> WeekMask { WeekMask(bits: bits & other.bits) }
    public func subtracting(_ other: WeekMask) -> WeekMask { WeekMask(bits: bits & ~other.bits) }

    public mutating func formUnion(_ other: WeekMask) { bits |= other.bits }
    public mutating func subtract(_ other: WeekMask) { bits &= ~other.bits }

    /// The 20 cells of one day as the low bits of an integer.
    public func row(_ day: Int) -> UInt32 {
        UInt32(truncatingIfNeeded: bits >> (day * Week.slotsPerDay)) & ((1 << Week.slotsPerDay) - 1)
    }

    /// Free slots enclosed between the first and last busy slot of each day.
    public var gaps: Int {
        Week.days.reduce(0) { total, day in
            let cells = row(day)
            guard cells != 0 else { return total }
            let first = cells.trailingZeroBitCount
            let last = UInt32.bitWidth - 1 - cells.leadingZeroBitCount
            return total + (last - first + 1) - cells.nonzeroBitCount
        }
    }

    /// Busy slots on each day.
    public var load: [Int] {
        Week.days.map { row($0).nonzeroBitCount }
    }

    /// Earliest and latest slot used on any day, as a half-open range.
    public var slotBounds: Range<Int>? {
        let rows = Week.days.reduce(UInt32(0)) { $0 | row($1) }
        guard rows != 0 else { return nil }
        return rows.trailingZeroBitCount ..< (UInt32.bitWidth - rows.leadingZeroBitCount)
    }

    public var cells: [(day: Int, slot: Int)] {
        Week.days.flatMap { day in
            Week.slots.filter { self[day, $0] }.map { (day: day, slot: $0) }
        }
    }

    private static func bit(_ day: Int, _ slot: Int) -> UInt128 {
        UInt128(1) << (day * Week.slotsPerDay + slot)
    }
}

extension WeekMask: Codable {
    /// Encoded as `[[day, slot], …]`, the same shape as the desktop save file.
    public init(from decoder: any Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var mask = WeekMask()
        while !container.isAtEnd {
            let pair = try container.decode([Int].self)
            guard pair.count == 2, Week.days.contains(pair[0]), Week.slots.contains(pair[1]) else {
                throw DecodingError.dataCorruptedError(
                    in: container, debugDescription: "Créneau invalide : \(pair)")
            }
            mask[pair[0], pair[1]] = true
        }
        self = mask
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.unkeyedContainer()
        for cell in cells {
            try container.encode([cell.day, cell.slot])
        }
    }
}
