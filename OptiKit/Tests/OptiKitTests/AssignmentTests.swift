import Foundation
import Testing
@testable import OptiKit

/// A whole-second date, so ISO 8601 round trips compare equal.
private let referenceDate = Date(timeIntervalSince1970: 1_800_000_000)

/// A fixed calendar, so « today », « tomorrow » and « this week » do not
/// depend on where the tests run. Quebec French: weeks start on Sunday.
private var montreal: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Toronto")!
    calendar.locale = Locale(identifier: "fr_CA")
    return calendar
}

/// The same, with weeks starting on Monday.
private var mondayFirst: Calendar {
    var calendar = montreal
    calendar.firstWeekday = 2
    return calendar
}

/// `day` days after `referenceDate`'s day, at `hour`:`minute`.
private func date(day: Int, hour: Int, minute: Int = 0) -> Date {
    let calendar = montreal
    let start = calendar.startOfDay(for: referenceDate)
    let shifted = calendar.date(byAdding: .day, value: day, to: start)!
    return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: shifted)!
}

@Suite struct AssignmentDecodingTests {
    @Test func `a library saved before assignments opens with none`() throws {
        let library = Library(dataset: .sample, modifiedAt: referenceDate)
        let encoded = try library.encoded()
        let object = try JSONSerialization.jsonObject(with: encoded)
        guard var json = object as? [String: Any] else {
            Issue.record("La bibliothèque n’est pas un objet JSON.")
            return
        }
        #expect(json.keys.contains("assignments"))
        json.removeValue(forKey: "assignments")
        let old = try JSONSerialization.data(withJSONObject: json)

        let decoded = try Library.decode(old)
        #expect(decoded.assignments.isEmpty)
        #expect(decoded.dataset == library.dataset)
        #expect(decoded.scenarios == library.scenarios)
    }

    @Test func `assignments survive a round trip`() throws {
        var library = Library(dataset: .sample, modifiedAt: referenceDate)
        library.assignments = [
            Assignment(title: "Rapport de labo", courseID: "FRA-0001", kind: .project,
                       due: date(day: 2, hour: 23, minute: 59), notes: "Gabarit sur Moodle", weight: 15),
            Assignment(title: "Examen 1", kind: .exam, due: date(day: 5, hour: 8, minute: 30), isDone: true),
        ]
        let decoded = try Library.decode(library.encoded())
        #expect(decoded.assignments == library.assignments)
        #expect(decoded == library)
    }

    @Test func `an assignment from a later version still opens`() throws {
        let json = """
        {"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","title":"Quiz","kind":"oral","due":"2027-01-15T14:00:00Z","extra":42}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let assignment = try decoder.decode(Assignment.self, from: Data(json.utf8))
        #expect(assignment.kind == .homework)
        #expect(assignment.title == "Quiz")
        #expect(assignment.courseID == nil)
        #expect(assignment.notes.isEmpty)
        #expect(!assignment.isDone)
        #expect(assignment.weight == nil)
    }

    @Test func `an unreadable assignment is skipped, not the library`() throws {
        var library = Library(dataset: .sample, modifiedAt: referenceDate)
        library.assignments = [Assignment(title: "Gardé", due: date(day: 1, hour: 9))]
        let object = try JSONSerialization.jsonObject(with: try library.encoded())
        guard var json = object as? [String: Any], var list = json["assignments"] as? [Any] else {
            Issue.record("La bibliothèque n’est pas un objet JSON.")
            return
        }
        list.append(["title": "Sans échéance"])
        json["assignments"] = list
        let decoded = try Library.decode(try JSONSerialization.data(withJSONObject: json))
        #expect(decoded.assignments.map(\.title) == ["Gardé"])
        #expect(decoded.dataset == library.dataset)
    }

    @Test func `weights stay between 0 and 100`() throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let json = #"{"title":"Projet","due":"2027-01-15T14:00:00Z","weight":250}"#
        let assignment = try decoder.decode(Assignment.self, from: Data(json.utf8))
        #expect(assignment.weight == 100)
    }
}

@Suite struct AssignmentOrderTests {
    /// Friday 15 January 2027 at noon.
    private let now = date(day: 0, hour: 12)

    @Test func `sorted soonest first, then by title`() {
        let a = Assignment(title: "b", due: date(day: 1, hour: 9))
        let b = Assignment(title: "A", due: date(day: 1, hour: 9))
        let c = Assignment(title: "z", due: date(day: 0, hour: 18))
        let sorted = [a, b, c].sorted(by: Assignment.areInIncreasingOrder)
        #expect(sorted.map(\.title) == ["z", "A", "b"])
    }

    @Test(arguments: [
        (0, 8, AssignmentPeriod.overdue),
        (-3, 23, .overdue),
        (0, 18, .today),
        (1, 0, .tomorrow),
        (1, 23, .tomorrow),
        // Tomorrow, Saturday, ends the week: nothing falls in « Cette semaine ».
        (2, 0, .later),
        (6, 23, .later),
        (40, 12, .later),
    ])
    func `periods follow the due date`(day: Int, hour: Int, expected: AssignmentPeriod) {
        let assignment = Assignment(title: "Devoir", due: date(day: day, hour: hour))
        #expect(AssignmentPeriod.of(assignment, at: now, calendar: montreal) == expected)
    }

    @Test func `done assignments are never late`() {
        let assignment = Assignment(title: "Lecture", due: date(day: -2, hour: 9), isDone: true)
        #expect(AssignmentPeriod.of(assignment, at: now, calendar: montreal) == .done)
        #expect(!assignment.isOverdue(at: now))
    }

    @Test func `sections keep the list order and skip empty periods`() {
        let late = Assignment(title: "En retard", due: date(day: -1, hour: 9))
        let later = Assignment(title: "Plus tard", due: date(day: 20, hour: 9))
        let today = Assignment(title: "Aujourd’hui", due: date(day: 0, hour: 22))
        let oldDone = Assignment(title: "Vieux", due: date(day: -5, hour: 9), isDone: true)
        let newDone = Assignment(title: "Récent", due: date(day: -1, hour: 9), isDone: true)
        let sections = Assignment.sections([later, newDone, today, oldDone, late], at: now, calendar: montreal)
        #expect(sections.map(\.period) == [.overdue, .today, .later, .done])
        // Done: the most recently due first.
        #expect(sections.last?.assignments.map(\.title) == ["Récent", "Vieux"])
    }

    @Test func `pending assignments leave out the done ones`() {
        var library = Library(modifiedAt: referenceDate)
        library.assignments = [
            Assignment(title: "Deux", due: date(day: 2, hour: 9)),
            Assignment(title: "Fait", due: date(day: 1, hour: 9), isDone: true),
            Assignment(title: "Un", due: date(day: 1, hour: 9)),
        ]
        #expect(library.pendingAssignments().map(\.title) == ["Un", "Deux"])
    }
}

/// « Cette semaine »: from the day after tomorrow to the end of the
/// calendar week. Day 0 is Friday 15 January 2027.
@Suite struct AssignmentWeekTests {
    @Test func `the Quebec French week starts on Sunday`() {
        #expect(montreal.firstWeekday == 1)
    }

    @Test(arguments: [
        (-2, 9, AssignmentPeriod.thisWeek),  // Wednesday
        (1, 23, .thisWeek),                  // Saturday, the last day
        (2, 0, .later),                      // Sunday starts the next week
        (3, 9, .later),
    ])
    func `from Monday, a Sunday week runs to Saturday`(day: Int, hour: Int, expected: AssignmentPeriod) {
        let monday = date(day: -4, hour: 12)
        let assignment = Assignment(title: "Devoir", due: date(day: day, hour: hour))
        #expect(AssignmentPeriod.of(assignment, at: monday, calendar: montreal) == expected)
    }

    @Test(arguments: [
        (-2, 9, AssignmentPeriod.thisWeek),  // Wednesday
        (1, 23, .thisWeek),                  // Saturday
        (2, 23, .thisWeek),                  // Sunday, the last day
        (3, 0, .later),                      // Monday starts the next week
    ])
    func `from Monday, a Monday week runs to Sunday`(day: Int, hour: Int, expected: AssignmentPeriod) {
        let monday = date(day: -4, hour: 12)
        let assignment = Assignment(title: "Devoir", due: date(day: day, hour: hour))
        #expect(AssignmentPeriod.of(assignment, at: monday, calendar: mondayFirst) == expected)
    }

    @Test(arguments: [
        (3, 9, AssignmentPeriod.tomorrow),   // Monday
        (4, 9, .thisWeek),                   // Tuesday
        (8, 23, .thisWeek),                  // Saturday
        (9, 0, .later),                      // the Sunday after
    ])
    func `on Sunday, a Sunday week has just begun`(day: Int, hour: Int, expected: AssignmentPeriod) {
        let sunday = date(day: 2, hour: 12)
        let assignment = Assignment(title: "Devoir", due: date(day: day, hour: hour))
        #expect(AssignmentPeriod.of(assignment, at: sunday, calendar: montreal) == expected)
    }

    @Test func `no « Cette semaine » section when tomorrow ends the week`() {
        let assignments = [
            Assignment(title: "Samedi", due: date(day: 1, hour: 9)),
            Assignment(title: "Dimanche", due: date(day: 2, hour: 9)),
            Assignment(title: "Lundi", due: date(day: 3, hour: 9)),
        ]
        // Friday, Sunday week: Saturday is tomorrow and ends the week.
        let friday = date(day: 0, hour: 12)
        let sunday = Assignment.sections(assignments, at: friday, calendar: montreal)
        #expect(sunday.map(\.period) == [.tomorrow, .later])
        #expect(sunday.last?.assignments.map(\.title) == ["Dimanche", "Lundi"])

        // Saturday, Monday week: Sunday is tomorrow and ends the week.
        let saturday = date(day: 1, hour: 6)
        let monday = Assignment.sections(assignments, at: saturday, calendar: mondayFirst)
        #expect(monday.map(\.period) == [.today, .tomorrow, .later])

        // Friday, Monday week: Sunday is still this week.
        let mixed = Assignment.sections(assignments, at: friday, calendar: mondayFirst)
        #expect(mixed.map(\.period) == [.tomorrow, .thisWeek, .later])
        #expect(mixed[1].assignments.map(\.title) == ["Dimanche"])
    }
}

@Suite struct AssignmentEditingTests {
    @Test func `saving trims the title and refuses an empty one`() throws {
        var library = Library(modifiedAt: referenceDate)
        var assignment = Assignment(title: "  Dissertation  ", due: date(day: 3, hour: 23))
        try library.saveAssignment(assignment)
        #expect(library.assignments.map(\.title) == ["Dissertation"])

        assignment.title = "   "
        #expect(throws: AssignmentError.emptyTitle) {
            try library.saveAssignment(assignment)
        }
        #expect(library.assignments.map(\.title) == ["Dissertation"])
    }

    @Test func `saving again replaces, removing and marking done work by id`() throws {
        var library = Library(modifiedAt: referenceDate)
        var assignment = Assignment(title: "Lecture ch. 3", kind: .reading, due: date(day: 1, hour: 8))
        try library.saveAssignment(assignment)
        assignment.title = "Lecture ch. 3 et 4"
        try library.saveAssignment(assignment)
        #expect(library.assignments.count == 1)
        #expect(library.assignments.first?.title == "Lecture ch. 3 et 4")

        try library.setAssignmentDone(true, id: assignment.id)
        #expect(library.assignment(assignment.id)?.isDone == true)

        library.removeAssignments([assignment.id])
        #expect(library.assignments.isEmpty)
        #expect(throws: AssignmentError.notFound) {
            try library.setAssignmentDone(false, id: assignment.id)
        }
    }

    @Test func `courses come from the data and the agenda, each once`() {
        let events = [
            AgendaEvent(title: "Chimie", day: 0, startMinute: 480, endMinute: 600, calendar: "Cégep", colorIndex: 2),
            AgendaEvent(title: "Chimie", day: 2, startMinute: 480, endMinute: 600, calendar: "Cégep", colorIndex: 2),
        ]
        let library = Library(dataset: .sample, agenda: AgendaBook(events: events), modifiedAt: referenceDate)
        let courses = library.assignmentCourses
        let first = Dataset.sample.courses[0]
        #expect(courses.first?.id == first.id)
        #expect(courses.filter { $0.name == "Chimie" }.count == 1)

        let agendaID = AssignmentCourse.agendaPrefix + "Chimie"
        #expect(library.assignmentCourse(agendaID)?.tint == .calendar(2))
        #expect(library.assignmentCourse(first.id)?.name == first.name)
        #expect(library.assignmentCourse("disparu") == nil)
        #expect(library.assignmentCourse(nil) == nil)
    }
}
