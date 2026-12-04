import Foundation

/// Reads iCalendar (.ics) files, the format every calendar app and most
/// school portals export, into agenda events.
///
/// The agenda works in weeks, so the reader keeps what fits a weekly
/// timetable: recurring events become weekly ones, a class exported as
/// fifteen separate Tuesdays becomes one weekly class, and all-day events
/// (holidays, deadlines) are left out.
public enum ICalendar {
    public struct Contents: Sendable {
        /// The calendar's own name, when the file gives one.
        public var name: String?
        public var events: [AgendaEvent]
        /// All-day, cancelled, past or unreadable events that were left out.
        public var skipped: Int
    }

    public enum ReadError: LocalizedError, Equatable {
        case notACalendar
        case empty

        public var errorDescription: String? {
            switch self {
            case .notACalendar: String(localized: "Ce fichier n’est pas un calendrier iCalendar (.ics).", bundle: .module)
            case .empty: String(localized: "Ce calendrier ne contient aucun événement à l’horaire.", bundle: .module)
            }
        }
    }

    /// A dated event repeated at the same time this many times becomes weekly.
    static let weeklyThreshold = 3

    public static func read(
        _ data: Data,
        calendarName fallback: String,
        colorIndex: Int,
        calendar: Calendar = .current,
        now: Date = .now
    ) throws(ReadError) -> Contents {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            throw .notACalendar
        }
        return try read(text, calendarName: fallback, colorIndex: colorIndex, calendar: calendar, now: now)
    }

    public static func read(
        _ text: String,
        calendarName fallback: String,
        colorIndex: Int,
        calendar: Calendar = .current,
        now: Date = .now
    ) throws(ReadError) -> Contents {
        let lines = unfold(text)
        guard lines.contains(where: { $0.uppercased() == "BEGIN:VCALENDAR" }) else { throw .notACalendar }

        var name: String?
        var raw: [RawEvent] = []
        var current: RawEvent?
        var depth = 0 // nested components inside a VEVENT (VALARM…)

        for line in lines {
            guard let property = Property(line) else { continue }
            switch (property.name, property.value.uppercased()) {
            case ("BEGIN", "VEVENT") where current == nil:
                current = RawEvent()
            case ("BEGIN", _) where current != nil:
                depth += 1
            case ("END", "VEVENT") where depth == 0:
                if let event = current { raw.append(event) }
                current = nil
            case ("END", _) where current != nil:
                depth = max(0, depth - 1)
            default:
                if current != nil, depth == 0 {
                    current?.properties[property.name] = property
                } else if current == nil, property.name == "X-WR-CALNAME" {
                    name = unescape(property.value).trimmed
                }
            }
        }

        let calendarName = name.flatMap { $0.isEmpty ? nil : $0 } ?? fallback
        var weekly: [AgendaEvent] = []
        var dated: [AgendaEvent] = []
        var skipped = 0
        let windowStart = Agenda.monday(of: now, calendar: calendar)
        let windowEnd = calendar.date(byAdding: .year, value: 1, to: windowStart) ?? windowStart

        for event in raw {
            guard let expanded = event.agendaEvents(calendarName: calendarName, colorIndex: colorIndex, calendar: calendar, now: now) else {
                skipped += 1
                continue
            }
            for item in expanded {
                if let date = item.date {
                    if date >= windowStart, date < windowEnd {
                        dated.append(item)
                    } else {
                        skipped += 1
                    }
                } else {
                    weekly.append(item)
                }
            }
        }

        let events = weekly + collapseRepeats(dated)
        guard !events.isEmpty else { throw .empty }
        return Contents(name: name, events: events, skipped: skipped)
    }

    // MARK: Lines and properties

    /// Joins folded lines: a line that starts with a space or a tab continues
    /// the one before it.
    static func unfold(_ text: String) -> [String] {
        var lines: [String] = []
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            if let first = line.first, first == " " || first == "\t", !lines.isEmpty {
                lines[lines.count - 1] += line.dropFirst()
            } else if !line.isEmpty {
                lines.append(String(line))
            }
        }
        return lines
    }

    struct Property {
        var name: String
        var parameters: [String: String]
        var value: String

        init?(_ line: String) {
            // The value starts at the first colon outside a quoted parameter.
            var inQuotes = false
            var colon: String.Index?
            for index in line.indices {
                switch line[index] {
                case "\"": inQuotes.toggle()
                case ":" where !inQuotes: colon = index
                default: break
                }
                if colon != nil { break }
            }
            guard let colon else { return nil }
            let head = line[..<colon].split(separator: ";", omittingEmptySubsequences: true)
            guard let first = head.first else { return nil }
            name = first.uppercased()
            parameters = [:]
            for parameter in head.dropFirst() {
                let pair = parameter.split(separator: "=", maxSplits: 1)
                guard pair.count == 2 else { continue }
                parameters[pair[0].uppercased()] = pair[1].trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            }
            value = String(line[line.index(after: colon)...])
        }
    }

    static func unescape(_ text: String) -> String {
        var result = ""
        var escaping = false
        for character in text {
            if escaping {
                switch character {
                case "n", "N": result.append("\n")
                default: result.append(character)
                }
                escaping = false
            } else if character == "\\" {
                escaping = true
            } else {
                result.append(character)
            }
        }
        return result
    }

    // MARK: Dates

    enum Moment {
        case allDay
        case time(Date)
    }

    static func moment(_ property: Property?) -> Moment? {
        guard let property else { return nil }
        let value = property.value.trimmed
        if property.parameters["VALUE"]?.uppercased() == "DATE" || value.count == 8 {
            return .allDay
        }
        let utc = value.hasSuffix("Z")
        let digits = utc ? String(value.dropLast()) : value
        let zone: TimeZone = if utc {
            TimeZone(identifier: "UTC")!
        } else if let id = property.parameters["TZID"], let named = TimeZone(identifier: id) ?? windowsZone(id) {
            named
        } else {
            .current
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        formatter.dateFormat = digits.count == 13 ? "yyyyMMdd'T'HHmm" : "yyyyMMdd'T'HHmmss"
        return formatter.date(from: digits).map(Moment.time)
    }

    /// Outlook writes Windows zone names; these are the ones a Québec or
    /// French school is likely to use.
    static func windowsZone(_ name: String) -> TimeZone? {
        let known = [
            "Eastern Standard Time": "America/Toronto",
            "Central Standard Time": "America/Chicago",
            "Mountain Standard Time": "America/Edmonton",
            "Pacific Standard Time": "America/Vancouver",
            "Atlantic Standard Time": "America/Halifax",
            "Romance Standard Time": "Europe/Paris",
            "W. Europe Standard Time": "Europe/Berlin",
            "GMT Standard Time": "Europe/London",
        ]
        return known[name].flatMap(TimeZone.init(identifier:))
    }

    /// ISO 8601 durations such as `PT1H30M` or `P1D`, in seconds.
    static func duration(_ text: String) -> TimeInterval? {
        var seconds: TimeInterval = 0
        var number = ""
        var sawUnit = false
        for character in text.uppercased() {
            switch character {
            case "+", "P", "T":
                continue
            case "-":
                return nil
            case "0"..."9":
                number.append(character)
            case "W", "D", "H", "M", "S":
                guard let value = Double(number) else { return nil }
                let unit: TimeInterval = switch character {
                case "W": 7 * 86_400
                case "D": 86_400
                case "H": 3_600
                case "M": 60
                default: 1
                }
                seconds += value * unit
                number = ""
                sawUnit = true
            default:
                return nil
            }
        }
        return sawUnit ? seconds : nil
    }

    // MARK: Events

    struct RawEvent {
        var properties: [String: Property] = [:]

        func text(_ name: String) -> String {
            properties[name].map { unescape($0.value).trimmed } ?? ""
        }

        /// `nil` when the event has no place in a weekly timetable.
        func agendaEvents(calendarName: String, colorIndex: Int, calendar: Calendar, now: Date) -> [AgendaEvent]? {
            if properties["STATUS"]?.value.uppercased() == "CANCELLED" { return nil }
            // A changed occurrence of a recurring event; the series covers it.
            if properties["RECURRENCE-ID"] != nil { return nil }
            guard case .time(let start)? = moment(properties["DTSTART"]) else { return nil }

            let end: Date
            if case .time(let date)? = moment(properties["DTEND"]) {
                end = date
            } else if let text = properties["DURATION"]?.value, let length = duration(text) {
                end = start.addingTimeInterval(length)
            } else {
                end = start.addingTimeInterval(3_600)
            }
            guard end > start else { return nil }

            let startMinute = Agenda.minuteOfDay(start, calendar: calendar)
            let sameDay = calendar.isDate(start, inSameDayAs: end)
            let endMinute = sameDay ? Agenda.minuteOfDay(end, calendar: calendar) : 24 * 60
            guard endMinute > startMinute else { return nil }

            let title = text("SUMMARY")
            let base = AgendaEvent(
                title: title.isEmpty ? String(localized: "Sans titre", bundle: .module, comment: "Événement importé sans titre") : title,
                location: text("LOCATION"),
                notes: text("DESCRIPTION"),
                day: Agenda.dayIndex(of: start, calendar: calendar),
                startMinute: startMinute,
                endMinute: endMinute,
                date: calendar.startOfDay(for: start),
                calendar: calendarName,
                colorIndex: colorIndex,
                allowsOverlap: properties["TRANSP"]?.value.uppercased() == "TRANSPARENT")

            guard let rule = properties["RRULE"].map({ Rule($0.value) }) else { return [base] }
            if let until = rule.until, until < Agenda.monday(of: now, calendar: calendar) { return nil }

            switch rule.frequency {
            case "WEEKLY", "DAILY":
                let days = rule.days ?? (rule.frequency == "DAILY" ? Array(0..<7) : [base.day])
                return days.map { day in
                    var event = base
                    event.id = UUID()
                    event.day = day
                    event.date = nil
                    return event
                }
            default:
                // Monthly and yearly events don't belong to a weekly view;
                // keep the first one.
                return [base]
            }
        }
    }

    struct Rule {
        var frequency = ""
        var days: [Int]?
        var until: Date?

        init(_ text: String) {
            for part in text.split(separator: ";") {
                let pair = part.split(separator: "=", maxSplits: 1).map(String.init)
                guard pair.count == 2 else { continue }
                switch pair[0].uppercased() {
                case "FREQ":
                    frequency = pair[1].uppercased()
                case "BYDAY":
                    let names = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"]
                    // Entries may carry an ordinal ("1MO", "-1FR"); keep the day.
                    let parsed = pair[1].split(separator: ",").compactMap { names.firstIndex(of: String($0.suffix(2)).uppercased()) }
                    days = parsed.isEmpty ? nil : Array(Set(parsed)).sorted()
                case "UNTIL":
                    let value = pair[1]
                    if case .time(let date)? = moment(Property("UNTIL:\(value)")) {
                        until = date
                    } else if value.count == 8 {
                        let formatter = DateFormatter()
                        formatter.locale = Locale(identifier: "en_US_POSIX")
                        formatter.dateFormat = "yyyyMMdd"
                        until = formatter.date(from: value)
                    }
                default:
                    break
                }
            }
        }
    }

    /// Many school portals export each class once per week instead of as a
    /// recurring event. Occurrences that share a title, a place, a weekday
    /// and a time become a single weekly event.
    public static func collapseRepeats(_ events: [AgendaEvent]) -> [AgendaEvent] {
        struct Key: Hashable {
            var title: String, location: String, day: Int, start: Int, end: Int
        }
        let groups = Dictionary(grouping: events) {
            Key(title: $0.title, location: $0.location, day: $0.day, start: $0.startMinute, end: $0.endMinute)
        }
        var result: [AgendaEvent] = []
        var seen = Set<Key>()
        for event in events {
            let key = Key(title: event.title, location: event.location, day: event.day, start: event.startMinute, end: event.endMinute)
            guard let group = groups[key] else { continue }
            if group.count >= weeklyThreshold {
                if seen.insert(key).inserted {
                    var weekly = event
                    weekly.date = nil
                    result.append(weekly)
                }
            } else {
                result.append(event)
            }
        }
        return result
    }
}
