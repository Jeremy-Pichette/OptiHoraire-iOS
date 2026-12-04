import Foundation

/// The planning week: five days, 08:00 to 18:00, in 30-minute slots.
public enum Week {
    public static let dayCount = 5
    public static let slotsPerDay = 20
    public static let minutesPerSlot = 30
    public static let firstMinute = 8 * 60

    /// Monday-first weekday names from the calendar, ready for a label:
    /// "Lundi" in French, "Monday" in English.
    public static var dayNames: [String] { dayNames(locale: .current) }
    /// Abbreviated: "Lun.", "Mon".
    public static var shortDayNames: [String] { shortDayNames(locale: .current) }

    public static func dayNames(locale: Locale) -> [String] {
        weekdaySymbols(\.standaloneWeekdaySymbols, count: dayCount, locale: locale, capitalized: true)
    }

    public static func shortDayNames(locale: Locale) -> [String] {
        weekdaySymbols(\.shortStandaloneWeekdaySymbols, count: dayCount, locale: locale, capitalized: true)
    }

    /// A day's name for the middle of a sentence: "lundi" in French,
    /// "Monday" in English. `day` is 0 for Monday … 6 for Sunday.
    public static func sentenceDayName(_ day: Int, locale: Locale = .current) -> String {
        let names = weekdaySymbols(\.weekdaySymbols, count: 7, locale: locale, capitalized: false)
        return names.indices.contains(day) ? names[day] : ""
    }

    /// Calendar symbols reordered Monday first.
    static func weekdaySymbols(
        _ keyPath: KeyPath<Calendar, [String]>, count: Int, locale: Locale, capitalized: Bool
    ) -> [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        let symbols = calendar[keyPath: keyPath] // Sunday first
        guard symbols.count == 7 else { return Array(repeating: "", count: count) }
        return (0..<count).map { index in
            let name = symbols[(index + 1) % 7]
            guard capitalized, let first = name.first else { return name }
            return String(first).uppercased(with: locale) + name.dropFirst()
        }
    }

    public static var days: Range<Int> { 0..<dayCount }
    public static var slots: Range<Int> { 0..<slotsPerDay }

    /// The time at the start of a slot, in the user's format: "08:30",
    /// "8 h 30", "8:30 AM".
    public static func time(atSlot slot: Int, locale: Locale = .current) -> String {
        clock(minute: firstMinute + slot * minutesPerSlot, locale: locale)
    }

    /// Start and end time of a block, e.g. "10:00–11:30".
    public static func timeRange(start: Int, length: Int, locale: Locale = .current) -> String {
        "\(time(atSlot: start, locale: locale))–\(time(atSlot: start + length, locale: locale))"
    }

    /// A number of slots as a duration: "1 h 30 min", "3 h" ("1 hr, 30 min" in English).
    public static func hours(_ slots: Int, locale: Locale = .current) -> String {
        duration(minutes: slots * minutesPerSlot, locale: locale)
    }

    /// Minutes as a duration: "1 h 30 min", "45 min", "2 h".
    public static func duration(minutes: Int, locale: Locale = .current) -> String {
        var style = Duration.UnitsFormatStyle(allowedUnits: [.hours, .minutes], width: .abbreviated)
        style.locale = locale
        return Duration.seconds(minutes * 60).formatted(style)
    }

    /// Minutes since midnight as a time of day, in the locale's short form
    /// ("08:30", "8 h 30", "8:30 AM").
    public static func clock(minute: Int, locale: Locale = .current) -> String {
        clockDate(minute: minute).formatted(clockStyle(locale: locale))
    }

    /// The hour alone, for grid labels: "8 h", "8 AM".
    public static func hourLabel(minute: Int, locale: Locale = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        calendar.timeZone = utc
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: utc).hour()
        return clockDate(minute: minute).formatted(style)
    }

    private static let utc = TimeZone(secondsFromGMT: 0) ?? .gmt

    private static func clockDate(minute: Int) -> Date {
        // 2001-01-01 00:00 UTC is the reference date.
        Date(timeIntervalSinceReferenceDate: TimeInterval(minute * 60))
    }

    private static func clockStyle(locale: Locale) -> Date.FormatStyle {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        calendar.timeZone = utc
        return Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: utc)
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
