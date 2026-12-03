import Foundation

/// Something on the calendar at a real date and time, whichever half of the
/// app it comes from. Widgets, Siri and the watch show these, so they follow
/// the agenda or the generated schedule without caring which.
public struct Occurrence: Identifiable, Hashable, Sendable {
    public enum Tint: Hashable, Sendable {
        /// A generated lesson, coloured by its course.
        case course(String)
        /// An agenda event, coloured by its calendar.
        case calendar(Int)
    }

    public var id: String
    public var title: String
    public var place: String
    public var start: Date
    public var end: Date
    public var tint: Tint

    public var timeRange: String {
        "\(start.formatted(date: .omitted, time: .shortened))–\(end.formatted(date: .omitted, time: .shortened))"
    }
}

extension Library {
    /// The agenda when the user keeps one, otherwise the generated schedule.
    public func usesAgenda(in mode: AppMode?) -> Bool {
        guard !agenda.isEmpty else { return false }
        return mode?.includesAgenda ?? true
    }

    /// Everything happening from the start of `date`'s day, over `days` days.
    public func occurrences(
        from date: Date,
        days: Int,
        scope: Scope,
        mode: AppMode?,
        calendar: Calendar = .current
    ) -> [Occurrence] {
        let first = calendar.startOfDay(for: date)
        let useAgenda = usesAgenda(in: mode)
        let events = useAgenda ? agenda.visibleEvents : []
        let lessons = useAgenda ? [] : lessons(for: scope)
        var result: [Occurrence] = []

        for offset in 0..<max(days, 0) {
            guard let day = calendar.date(byAdding: .day, value: offset, to: first) else { continue }
            let index = Agenda.dayIndex(of: day, calendar: calendar)
            func at(_ minute: Int) -> Date {
                calendar.date(byAdding: .minute, value: minute, to: day) ?? day
            }
            for event in events where event.day == index {
                if let date = event.date, !calendar.isDate(date, inSameDayAs: day) { continue }
                result.append(Occurrence(
                    id: "\(event.id.uuidString)@\(offset)",
                    title: event.title,
                    place: event.location,
                    start: at(event.startMinute),
                    end: at(event.endMinute),
                    tint: .calendar(event.colorIndex)))
            }
            for lesson in lessons where lesson.day == index {
                result.append(Occurrence(
                    id: "\(lesson.id)@\(offset)",
                    title: lesson.courseName,
                    place: lesson.roomName,
                    start: at(lesson.startMinute),
                    end: at(lesson.endMinute),
                    tint: .course(lesson.courseName)))
            }
        }
        return result.sorted { ($0.start, $0.end, $0.title) < ($1.start, $1.end, $1.title) }
    }

    /// What is happening now, or the next thing within a week.
    public func next(
        after date: Date,
        scope: Scope,
        mode: AppMode?,
        calendar: Calendar = .current
    ) -> (occurrence: Occurrence, isNow: Bool)? {
        occurrences(from: date, days: 8, scope: scope, mode: mode, calendar: calendar)
            .first { $0.end > date }
            .map { (occurrence: $0, isNow: $0.start <= date) }
    }

    /// The rest of `date`'s day, starting with what is on now.
    public func remaining(
        on date: Date,
        scope: Scope,
        mode: AppMode?,
        calendar: Calendar = .current
    ) -> [Occurrence] {
        occurrences(from: date, days: 1, scope: scope, mode: mode, calendar: calendar).filter { $0.end > date }
    }

    /// Whether there is anything at all to show.
    public func hasTimetable(scope: Scope, mode: AppMode?) -> Bool {
        usesAgenda(in: mode) || !lessons(for: scope).isEmpty
    }
}
