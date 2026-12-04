import Foundation

/// A personal timetable: classes, work shifts, practices… imported from
/// calendars or entered by hand. Unlike the generator's week, events can
/// start at any minute, fall on any day, and come from several sources.
public struct AgendaEvent: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var location: String
    public var notes: String
    /// 0 for Monday … 6 for Sunday.
    public var day: Int
    /// Minutes since midnight.
    public var startMinute: Int
    public var endMinute: Int
    /// `nil` repeats every week; otherwise the one day it happens.
    public var date: Date?
    /// The calendar it came from ("Cégep — Automne 2026", "Travail"…).
    public var calendar: String
    public var colorIndex: Int
    /// Lets this event sit on top of anything else (an optional study
    /// period, a reminder) without counting as a conflict.
    public var allowsOverlap: Bool

    public init(
        id: UUID = UUID(),
        title: String,
        location: String = "",
        notes: String = "",
        day: Int,
        startMinute: Int,
        endMinute: Int,
        date: Date? = nil,
        calendar: String,
        colorIndex: Int = 0,
        allowsOverlap: Bool = false
    ) {
        self.id = id
        self.title = title
        self.location = location
        self.notes = notes
        self.day = day
        self.startMinute = startMinute
        self.endMinute = endMinute
        self.date = date
        self.calendar = calendar
        self.colorIndex = colorIndex
        self.allowsOverlap = allowsOverlap
    }

    public var isWeekly: Bool { date == nil }
    public var duration: Int { endMinute - startMinute }

    public var timeRange: String {
        "\(Agenda.clock(startMinute))–\(Agenda.clock(endMinute))"
    }

    /// Whether the two can ever happen at the same moment.
    public func overlaps(_ other: AgendaEvent, calendar: Calendar = .current) -> Bool {
        guard startMinute < other.endMinute, other.startMinute < endMinute, day == other.day else { return false }
        switch (date, other.date) {
        case let (mine?, theirs?):
            return calendar.isDate(mine, inSameDayAs: theirs)
        default:
            return true
        }
    }
}

public enum OverlapPolicy: String, Codable, CaseIterable, Hashable, Sendable {
    case refuse = "refuser"
    case ask = "demander"
    case allow = "autoriser"

    public var label: String {
        switch self {
        case .refuse: String(localized: "Refuser", bundle: .module, comment: "Politique de chevauchement de l’agenda")
        case .ask: String(localized: "Demander", bundle: .module, comment: "Politique de chevauchement de l’agenda")
        case .allow: String(localized: "Autoriser", bundle: .module, comment: "Politique de chevauchement de l’agenda")
        }
    }

    public var summary: String {
        switch self {
        case .refuse: String(localized: "Un événement qui en chevauche un autre n’est pas ajouté.", bundle: .module)
        case .ask: String(localized: "OptiHoraire signale le chevauchement et vous laisse choisir.", bundle: .module)
        case .allow: String(localized: "Les événements peuvent se superposer librement.", bundle: .module)
        }
    }
}

/// Two events that happen at the same time.
public struct AgendaConflict: Identifiable, Hashable, Sendable {
    public var first: AgendaEvent
    public var second: AgendaEvent

    public var id: PairKey { PairKey(first.id, second.id) }
}

/// An unordered pair of events, used to remember overlaps the user accepted.
public struct PairKey: Hashable, Codable, Sendable {
    public var low: UUID
    public var high: UUID

    public init(_ a: UUID, _ b: UUID) {
        if a.uuidString < b.uuidString {
            (low, high) = (a, b)
        } else {
            (low, high) = (b, a)
        }
    }
}

/// One incoming event and what it would collide with.
public struct ImportCandidate: Identifiable, Hashable, Sendable {
    public var event: AgendaEvent
    public var clashes: [AgendaEvent]

    public var id: UUID { event.id }
}

public struct AgendaBook: Codable, Hashable, Sendable {
    public var events: [AgendaEvent]
    public var policy: OverlapPolicy
    public var acceptedOverlaps: Set<PairKey>
    public var hiddenCalendars: Set<String>

    public init(
        events: [AgendaEvent] = [],
        policy: OverlapPolicy = .ask,
        acceptedOverlaps: Set<PairKey> = [],
        hiddenCalendars: Set<String> = []
    ) {
        self.events = events
        self.policy = policy
        self.acceptedOverlaps = acceptedOverlaps
        self.hiddenCalendars = hiddenCalendars
    }

    public var isEmpty: Bool { events.isEmpty }

    /// Calendar names in the order they were first added.
    public var calendars: [String] {
        var seen = Set<String>()
        return events.map(\.calendar).filter { seen.insert($0).inserted }
    }

    public var visibleEvents: [AgendaEvent] {
        events.filter { !hiddenCalendars.contains($0.calendar) }
    }

    /// The next free color, so each new calendar stands apart.
    public var nextColorIndex: Int {
        (events.map(\.colorIndex).max() ?? -1) + 1
    }

    public func colorIndex(forCalendar name: String) -> Int {
        events.first { $0.calendar == name }?.colorIndex ?? nextColorIndex
    }

    // MARK: Conflicts

    func counts(_ a: AgendaEvent, _ b: AgendaEvent) -> Bool {
        a.id != b.id
            && !a.allowsOverlap && !b.allowsOverlap
            && !acceptedOverlaps.contains(PairKey(a.id, b.id))
            && a.overlaps(b)
    }

    /// Existing events this one would collide with.
    public func clashes(with event: AgendaEvent, among others: [AgendaEvent]? = nil) -> [AgendaEvent] {
        (others ?? events).filter { counts(event, $0) }
    }

    /// Every unresolved overlap, earliest first.
    public var conflicts: [AgendaConflict] {
        var result: [AgendaConflict] = []
        let sorted = events.sorted { ($0.day, $0.startMinute) < ($1.day, $1.startMinute) }
        for (index, a) in sorted.enumerated() {
            for b in sorted[(index + 1)...] {
                if b.day > a.day || (b.day == a.day && b.startMinute >= a.endMinute) { break }
                if counts(a, b) { result.append(AgendaConflict(first: a, second: b)) }
            }
        }
        return result
    }

    // MARK: Changes

    /// Checks a batch of incoming events against the agenda and against
    /// each other, without changing anything.
    public func preview(_ incoming: [AgendaEvent]) -> [ImportCandidate] {
        var earlier: [AgendaEvent] = []
        return incoming.map { event in
            let candidate = ImportCandidate(event: event, clashes: clashes(with: event, among: events + earlier))
            earlier.append(event)
            return candidate
        }
    }

    /// Adds events under the current policy. Returns the ones refused.
    @discardableResult
    public mutating func add(_ incoming: [AgendaEvent]) -> [AgendaEvent] {
        var refused: [AgendaEvent] = []
        for event in incoming {
            if policy == .refuse, !clashes(with: event).isEmpty {
                refused.append(event)
            } else {
                events.append(event)
            }
        }
        return refused
    }

    public mutating func save(_ event: AgendaEvent) {
        if let index = events.firstIndex(where: { $0.id == event.id }) {
            events[index] = event
        } else {
            events.append(event)
        }
    }

    public mutating func remove(_ id: UUID) {
        events.removeAll { $0.id == id }
        acceptedOverlaps = acceptedOverlaps.filter { $0.low != id && $0.high != id }
    }

    public mutating func removeCalendar(_ name: String) {
        let ids = Set(events.filter { $0.calendar == name }.map(\.id))
        events.removeAll { ids.contains($0.id) }
        acceptedOverlaps = acceptedOverlaps.filter { !ids.contains($0.low) && !ids.contains($0.high) }
        hiddenCalendars.remove(name)
    }

    public mutating func accept(_ conflict: AgendaConflict) {
        acceptedOverlaps.insert(conflict.id)
    }

    // MARK: Calendar weeks

    /// Events as they fall in the week (Monday to Sunday) containing `date`.
    public func occurrences(inWeekOf date: Date, calendar: Calendar = .current) -> [AgendaEvent] {
        let monday = Agenda.monday(of: date, calendar: calendar)
        let nextMonday = calendar.date(byAdding: .day, value: 7, to: monday) ?? monday
        return visibleEvents.filter { event in
            guard let date = event.date else { return true }
            return date >= monday && date < nextMonday
        }
        .sorted { ($0.day, $0.startMinute, $0.title) < ($1.day, $1.startMinute, $1.title) }
    }
}

// MARK: - Turning a generated schedule into agenda events

extension Library {
    /// The generated week for one person or group, as weekly agenda events.
    public func agendaEvents(for scope: Scope, calendarName: String, colorIndex: Int) -> [AgendaEvent] {
        lessons(for: scope).map { lesson in
            AgendaEvent(
                title: lesson.courseName,
                location: lesson.roomName,
                notes: "\(lesson.placement.courseID) · \(lesson.teacherName)",
                day: lesson.day,
                startMinute: lesson.startMinute,
                endMinute: lesson.endMinute,
                calendar: calendarName,
                colorIndex: colorIndex)
        }
    }
}

// MARK: - Clock helpers

extension Agenda {
    /// Monday to Sunday, from the calendar: "Lundi"… or "Monday"….
    public static var dayNames: [String] {
        Week.weekdaySymbols(\.standaloneWeekdaySymbols, count: 7, locale: .current, capitalized: true)
    }

    public static var shortDayNames: [String] {
        Week.weekdaySymbols(\.shortStandaloneWeekdaySymbols, count: 7, locale: .current, capitalized: true)
    }

    /// 0 for Monday … 6 for Sunday.
    public static func dayIndex(of date: Date, calendar: Calendar = .current) -> Int {
        (calendar.component(.weekday, from: date) + 5) % 7
    }

    /// Minutes since midnight in the user's time format: "08:30", "8:30 AM".
    public static func clock(_ minute: Int, locale: Locale = .current) -> String {
        Week.clock(minute: minute, locale: locale)
    }

    public static func monday(of date: Date, calendar: Calendar = .current) -> Date {
        let start = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .day, value: -dayIndex(of: start, calendar: calendar), to: start) ?? start
    }
}
