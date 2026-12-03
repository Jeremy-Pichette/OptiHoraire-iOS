import Foundation
import Testing
@testable import OptiKit

private let montreal: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Toronto")!
    return calendar
}()

/// Wednesday 2 December 2026, 10:00 in Montréal.
private let now = montreal.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 10))!

private func event(_ title: String, day: Int, _ start: Int, _ end: Int, calendar: String = "Cégep", overlap: Bool = false) -> AgendaEvent {
    AgendaEvent(title: title, day: day, startMinute: start * 60, endMinute: end * 60, calendar: calendar, allowsOverlap: overlap)
}

@Suite struct AgendaBookTests {
    @Test func `overlapping events form one conflict`() {
        let book = AgendaBook(events: [
            event("Chimie", day: 0, 8, 10),
            event("Travail", day: 0, 9, 12, calendar: "Travail"),
            event("Physique", day: 0, 10, 11),
            event("Sport", day: 1, 9, 10),
        ])
        #expect(book.conflicts.count == 2)
        #expect(book.conflicts.allSatisfy { $0.first.day == 0 })
    }

    @Test func `touching events do not conflict`() {
        let book = AgendaBook(events: [event("A", day: 2, 8, 9), event("B", day: 2, 9, 10)])
        #expect(book.conflicts.isEmpty)
    }

    @Test func `accepted and transparent overlaps are not reported`() {
        let a = event("A", day: 3, 8, 10)
        let b = event("B", day: 3, 9, 11)
        let c = event("Étude", day: 3, 8, 11, overlap: true)
        var book = AgendaBook(events: [a, b, c])
        #expect(book.conflicts.count == 1)
        book.accept(book.conflicts[0])
        #expect(book.conflicts.isEmpty)
        book.remove(a.id)
        #expect(book.acceptedOverlaps.isEmpty)
    }

    @Test func `the refuse policy keeps clashing events out`() {
        var book = AgendaBook(events: [event("A", day: 0, 8, 10)], policy: .refuse)
        let refused = book.add([event("B", day: 0, 9, 11), event("C", day: 0, 10, 11)])
        #expect(refused.map(\.title) == ["B"])
        #expect(book.events.map(\.title) == ["A", "C"])
    }

    @Test func `the allow policy keeps everything and still reports conflicts`() {
        var book = AgendaBook(events: [event("A", day: 0, 8, 10)], policy: .allow)
        #expect(book.add([event("B", day: 0, 9, 11)]).isEmpty)
        #expect(book.conflicts.count == 1)
    }

    @Test func `preview checks incoming events against each other`() {
        let book = AgendaBook()
        let preview = book.preview([event("A", day: 4, 13, 15), event("B", day: 4, 14, 16)])
        #expect(preview[0].clashes.isEmpty)
        #expect(preview[1].clashes.map(\.title) == ["A"])
    }

    @Test func `dated events only meet on the same day`() {
        let monday = Agenda.monday(of: now, calendar: montreal)
        let nextMonday = montreal.date(byAdding: .day, value: 7, to: monday)!
        var a = event("A", day: 0, 8, 10)
        var b = event("B", day: 0, 8, 10)
        a.date = monday
        b.date = nextMonday
        #expect(!a.overlaps(b, calendar: montreal))
        b.date = monday
        #expect(a.overlaps(b, calendar: montreal))
    }

    @Test func `removing a calendar removes its events`() {
        var book = AgendaBook(events: [event("A", day: 0, 8, 9), event("B", day: 1, 8, 9, calendar: "Travail")])
        book.hiddenCalendars = ["Travail"]
        book.removeCalendar("Travail")
        #expect(book.calendars == ["Cégep"])
        #expect(book.hiddenCalendars.isEmpty)
    }

    @Test func `old libraries open with an empty agenda`() throws {
        let old = #"{"dataset":{"courses":[],"teachers":[],"rooms":[],"students":[]},"modifiedAt":"2026-01-01T00:00:00Z"}"#
        let library = try Library.decode(Data(old.utf8))
        #expect(library.agenda.isEmpty)
        #expect(library.agenda.policy == .ask)
    }

    @Test func `a generated schedule becomes weekly agenda events`() {
        var library = Library(dataset: .sample)
        if case .scheduled(let schedule) = Generator.run(library.dataset, options: GenerationOptions(schedulesToCompare: 20, seed: 7)) {
            library.schedule = schedule
        }
        let student = library.dataset.students[0]
        let events = library.agendaEvents(for: .student(student.id), calendarName: "Horaire", colorIndex: 0)
        #expect(!events.isEmpty)
        #expect(events.allSatisfy { $0.isWeekly })
        #expect(AgendaBook(events: events).conflicts.isEmpty)
    }
}

@Suite struct ICalendarTests {
    private func calendar(_ body: String, name: String? = "Automne 2026") -> String {
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Test//FR"]
        if let name { lines.append("X-WR-CALNAME:\(name)") }
        lines.append(body)
        lines.append("END:VCALENDAR")
        return lines.joined(separator: "\r\n")
    }

    private func read(_ text: String) throws -> ICalendar.Contents {
        try ICalendar.read(text, calendarName: "Importé", colorIndex: 2, calendar: montreal, now: now)
    }

    @Test func `weekly rules become weekly events, one per day`() throws {
        let contents = try read(calendar("""
        BEGIN:VEVENT
        UID:1
        SUMMARY:Chimie générale
        LOCATION:C-305
        DTSTART;TZID=America/Toronto:20260831T083000
        DTEND;TZID=America/Toronto:20260831T103000
        RRULE:FREQ=WEEKLY;BYDAY=MO,TH;UNTIL=20261218T235959Z
        END:VEVENT
        """))
        #expect(contents.name == "Automne 2026")
        #expect(contents.events.map(\.day) == [0, 3])
        #expect(contents.events.allSatisfy { $0.isWeekly && $0.startMinute == 510 && $0.endMinute == 630 })
        #expect(contents.events.allSatisfy { $0.calendar == "Automne 2026" && $0.location == "C-305" && $0.colorIndex == 2 })
    }

    @Test func `UTC times are shown in local time`() throws {
        let contents = try read(calendar("""
        BEGIN:VEVENT
        SUMMARY:Réunion
        DTSTART:20261203T140000Z
        DURATION:PT1H30M
        END:VEVENT
        """))
        let event = try #require(contents.events.first)
        #expect(event.startMinute == 9 * 60)
        #expect(event.endMinute == 10 * 60 + 30)
        #expect(event.day == 3)
        #expect(!event.isWeekly)
    }

    @Test func `repeated occurrences collapse into a weekly class`() throws {
        let weeks = ["20261207", "20261214", "20261221", "20261228"].map { day in
            """
            BEGIN:VEVENT
            SUMMARY:Philosophie
            LOCATION:B-110
            DTSTART;TZID=America/Toronto:\(day)T130000
            DTEND;TZID=America/Toronto:\(day)T150000
            END:VEVENT
            """
        }
        let contents = try read(calendar(weeks.joined(separator: "\r\n")))
        #expect(contents.events.count == 1)
        #expect(contents.events[0].isWeekly)
        #expect(contents.events[0].day == 0)
    }

    @Test func `all-day, cancelled and past events are left out`() throws {
        let contents = try read(calendar("""
        BEGIN:VEVENT
        SUMMARY:Congé
        DTSTART;VALUE=DATE:20261208
        END:VEVENT
        BEGIN:VEVENT
        SUMMARY:Annulé
        STATUS:CANCELLED
        DTSTART:20261203T140000Z
        DTEND:20261203T150000Z
        END:VEVENT
        BEGIN:VEVENT
        SUMMARY:L’an dernier
        DTSTART:20251203T140000Z
        DTEND:20251203T150000Z
        END:VEVENT
        BEGIN:VEVENT
        SUMMARY:Gardé
        DTSTART:20261204T140000Z
        DTEND:20261204T150000Z
        END:VEVENT
        """))
        #expect(contents.events.map(\.title) == ["Gardé"])
        #expect(contents.skipped == 3)
    }

    @Test func `folded lines, escapes and alarms are handled`() throws {
        let text = calendar("BEGIN:VEVENT\r\nSUMMARY:Laboratoire\\, groupe 2\r\nDESCRIPTION:Apporter le sarrau\\n\r\n  et les lunettes\r\nDTSTART:20261204T140000Z\r\nDTEND:20261204T160000Z\r\nBEGIN:VALARM\r\nDESCRIPTION:Rappel\r\nEND:VALARM\r\nEND:VEVENT", name: nil)
        let event = try #require(try read(text).events.first)
        #expect(event.title == "Laboratoire, groupe 2")
        #expect(event.notes == "Apporter le sarrau\n et les lunettes")
        #expect(event.calendar == "Importé")
    }

    @Test func `files that are not calendars are refused`() {
        #expect(throws: ICalendar.ReadError.notACalendar) {
            try ICalendar.read("hello", calendarName: "x", colorIndex: 0)
        }
        #expect(throws: ICalendar.ReadError.empty) {
            try ICalendar.read("BEGIN:VCALENDAR\nEND:VCALENDAR", calendarName: "x", colorIndex: 0)
        }
    }

    @Test func `durations parse`() {
        #expect(ICalendar.duration("PT1H30M") == 5_400)
        #expect(ICalendar.duration("P1D") == 86_400)
        #expect(ICalendar.duration("PT45M") == 2_700)
        #expect(ICalendar.duration("nope") == nil)
    }
}
