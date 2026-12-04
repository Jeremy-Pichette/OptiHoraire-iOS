import Foundation

/// Something to hand in or to sit: a homework, an exam, a reading, a
/// project. Kept in the library beside the agenda, so it syncs through
/// iCloud with everything else.
public struct Assignment: Identifiable, Codable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
        case homework = "devoir"
        case exam = "examen"
        case reading = "lecture"
        case project = "projet"

        public var id: String { rawValue }

        public var label: String {
            switch self {
            case .homework: String(localized: "Devoir", bundle: .module, comment: "Type de travail")
            case .exam: String(localized: "Examen", bundle: .module, comment: "Type de travail")
            case .reading: String(localized: "Lecture", bundle: .module, comment: "Type de travail (lecture à faire)")
            case .project: String(localized: "Projet", bundle: .module, comment: "Type de travail")
            }
        }

        /// A shape for each kind, so the list never relies on color.
        public var systemImage: String {
            switch self {
            case .homework: "doc.text"
            case .exam: "graduationcap"
            case .reading: "book"
            case .project: "folder"
            }
        }
    }

    public var id: UUID
    public var title: String
    /// A course of the planning data (`Course.id`) or of the agenda
    /// (`AssignmentCourse.agendaPrefix` + title). `nil`: no course.
    public var courseID: String?
    public var kind: Kind
    /// When it is due, date and time.
    public var due: Date
    public var notes: String
    public var isDone: Bool
    /// Share of the final grade, in percent (0 to 100), when known.
    public var weight: Double?

    public init(
        id: UUID = UUID(),
        title: String,
        courseID: String? = nil,
        kind: Kind = .homework,
        due: Date,
        notes: String = "",
        isDone: Bool = false,
        weight: Double? = nil
    ) {
        self.id = id
        self.title = title
        self.courseID = courseID
        self.kind = kind
        self.due = due
        self.notes = notes
        self.isDone = isDone
        self.weight = weight
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, courseID = "course", kind, due, notes, isDone = "done", weight
    }

    /// Lenient, so an assignment written by a later version still opens:
    /// an unknown kind becomes a homework, a missing field its default.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        courseID = try container.decodeIfPresent(String.self, forKey: .courseID)
        let rawKind = try container.decodeIfPresent(String.self, forKey: .kind)
        kind = rawKind.flatMap(Kind.init(rawValue:)) ?? .homework
        due = try container.decode(Date.self, forKey: .due)
        notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
        isDone = try container.decodeIfPresent(Bool.self, forKey: .isDone) ?? false
        weight = try container.decodeIfPresent(Double.self, forKey: .weight).map(Self.clampedWeight)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encodeIfPresent(courseID, forKey: .courseID)
        try container.encode(kind.rawValue, forKey: .kind)
        try container.encode(due, forKey: .due)
        try container.encode(notes, forKey: .notes)
        try container.encode(isDone, forKey: .isDone)
        try container.encodeIfPresent(weight, forKey: .weight)
    }

    static func clampedWeight(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 100)
    }

    /// Not done and past its due time.
    public func isOverdue(at now: Date) -> Bool {
        !isDone && due < now
    }
}

/// Decodes one assignment, or nothing when it cannot be read.
struct FailableAssignment: Decodable {
    var value: Assignment?

    init(from decoder: any Decoder) throws {
        value = try? Assignment(from: decoder)
    }
}

// MARK: - Order and grouping

/// Where an assignment falls in the list, relative to now.
public enum AssignmentPeriod: Int, CaseIterable, Identifiable, Comparable, Hashable, Sendable {
    case overdue, today, tomorrow, thisWeek, later, done

    public var id: Int { rawValue }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    public var title: String {
        switch self {
        case .overdue: String(localized: "En retard", bundle: .module, comment: "Section de la liste des travaux")
        case .today: String(localized: "Aujourd’hui", bundle: .module, comment: "Section de la liste des travaux")
        case .tomorrow: String(localized: "Demain", bundle: .module, comment: "Section de la liste des travaux")
        case .thisWeek: String(localized: "Cette semaine", bundle: .module, comment: "Section de la liste des travaux")
        case .later: String(localized: "Plus tard", bundle: .module, comment: "Section de la liste des travaux")
        case .done: String(localized: "Faits", bundle: .module, comment: "Section de la liste des travaux : travaux terminés")
        }
    }

    public var systemImage: String {
        switch self {
        case .overdue: "exclamationmark.circle"
        case .today: "sun.max"
        case .tomorrow: "sunrise"
        case .thisWeek: "calendar"
        case .later: "calendar.badge.clock"
        case .done: "checkmark.circle"
        }
    }

    /// The period of `assignment` at `now`. « Cette semaine » runs from the
    /// day after tomorrow to the end of the current calendar week, which
    /// starts on the calendar's first weekday (Sunday in Quebec French,
    /// Monday in much of Europe); it is empty when tomorrow already ends
    /// the week. Anything after is « Plus tard ».
    public static func of(_ assignment: Assignment, at now: Date, calendar: Calendar = .current) -> AssignmentPeriod {
        if assignment.isDone { return .done }
        if assignment.due < now { return .overdue }
        let today = calendar.startOfDay(for: now)
        let dueDay = calendar.startOfDay(for: assignment.due)
        let days = calendar.dateComponents([.day], from: today, to: dueDay).day ?? 0
        switch days {
        case ...0: return .today
        case 1: return .tomorrow
        default:
            // `end` is the start of next week.
            guard let week = calendar.dateInterval(of: .weekOfYear, for: now) else { return .later }
            return assignment.due < week.end ? .thisWeek : .later
        }
    }
}

/// One header of the list and what falls under it.
public struct AssignmentSection: Identifiable, Hashable, Sendable {
    public var period: AssignmentPeriod
    public var assignments: [Assignment]

    public var id: AssignmentPeriod { period }
}

extension Assignment {
    /// Soonest first; same due time: by title, then by identifier, so the
    /// order never changes between two launches.
    public static func areInIncreasingOrder(_ lhs: Assignment, _ rhs: Assignment) -> Bool {
        if lhs.due != rhs.due { return lhs.due < rhs.due }
        switch lhs.title.localizedStandardCompare(rhs.title) {
        case .orderedAscending: return true
        case .orderedDescending: return false
        case .orderedSame: return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    /// Grouped by period, in list order; empty periods are left out. Done
    /// assignments come last, the most recently due first.
    public static func sections(
        _ assignments: [Assignment],
        at now: Date,
        calendar: Calendar = .current
    ) -> [AssignmentSection] {
        var grouped: [AssignmentPeriod: [Assignment]] = [:]
        for assignment in assignments {
            grouped[AssignmentPeriod.of(assignment, at: now, calendar: calendar), default: []].append(assignment)
        }
        return AssignmentPeriod.allCases.compactMap { period in
            guard let items = grouped[period], !items.isEmpty else { return nil }
            let sorted = items.sorted(by: areInIncreasingOrder)
            return AssignmentSection(period: period, assignments: period == .done ? Array(sorted.reversed()) : sorted)
        }
    }
}

// MARK: - Courses an assignment can belong to

/// A course to attach an assignment to: one of the planning data, or a
/// title from the personal agenda (students keep their classes there).
public struct AssignmentCourse: Identifiable, Hashable, Sendable {
    /// Agenda courses are identified by their title behind this prefix.
    public static let agendaPrefix = "agenda:"

    public var id: String
    public var name: String
    /// Picks the course's color and shape (`Palette`).
    public var tint: Occurrence.Tint
}

/// Why a change to the assignments was refused, in words for the user.
public enum AssignmentError: Error, LocalizedError, Hashable, Sendable {
    case emptyTitle
    case notFound
    /// The library would no longer fit in iCloud key-value storage.
    case tooLarge

    public var message: String {
        switch self {
        case .emptyTitle:
            String(localized: "Donnez un titre au travail.", bundle: .module)
        case .notFound:
            String(localized: "Ce travail n’existe plus.", bundle: .module)
        case .tooLarge:
            String(localized: "Ce travail dépasserait la place offerte par iCloud pour la synchronisation. Supprimez d’anciens travaux faits ou allégez les données d’abord.", bundle: .module)
        }
    }

    public var errorDescription: String? { message }
}

extension Library {
    public static let maximumAssignmentTitleLength = 120
    public static let maximumAssignmentNotesLength = 2_000

    /// Courses of the planning data first, then agenda titles not already
    /// listed, each once, in their own order.
    public var assignmentCourses: [AssignmentCourse] {
        var result: [AssignmentCourse] = []
        var names = Set<String>()
        for course in dataset.courses where names.insert(course.name).inserted {
            result.append(AssignmentCourse(id: course.id, name: course.name, tint: .course(course.name)))
        }
        let agendaCourses = agenda.events
            .filter { names.insert($0.title).inserted }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            .map { AssignmentCourse(id: AssignmentCourse.agendaPrefix + $0.title, name: $0.title, tint: .calendar($0.colorIndex)) }
        result.append(contentsOf: agendaCourses)
        return result
    }

    /// The course an assignment belongs to; `nil` without one, or once the
    /// course is gone (the link is kept, in case it comes back).
    public func assignmentCourse(_ id: String?) -> AssignmentCourse? {
        guard let id else { return nil }
        if id.hasPrefix(AssignmentCourse.agendaPrefix) {
            let title = String(id.dropFirst(AssignmentCourse.agendaPrefix.count))
            guard let event = agenda.events.first(where: { $0.title == title }) else { return nil }
            return AssignmentCourse(id: id, name: title, tint: .calendar(event.colorIndex))
        }
        guard let course = dataset.course(id) else { return nil }
        return AssignmentCourse(id: id, name: course.name, tint: .course(course.name))
    }

    public func assignment(_ id: Assignment.ID) -> Assignment? {
        assignments.first { $0.id == id }
    }

    /// What is still to hand in, soonest first (late ones included).
    public func pendingAssignments() -> [Assignment] {
        assignments.filter { !$0.isDone }.sorted(by: Assignment.areInIncreasingOrder)
    }

    /// Adds `assignment`, or replaces the one with the same identifier.
    public mutating func saveAssignment(_ assignment: Assignment) throws(AssignmentError) {
        var cleaned = assignment
        cleaned.title = String(assignment.title.trimmingCharacters(in: .whitespacesAndNewlines)
            .prefix(Self.maximumAssignmentTitleLength))
        guard !cleaned.title.isEmpty else { throw AssignmentError.emptyTitle }
        cleaned.notes = String(assignment.notes.prefix(Self.maximumAssignmentNotesLength))
        cleaned.weight = assignment.weight.map(Assignment.clampedWeight)
        if let index = assignments.firstIndex(where: { $0.id == cleaned.id }) {
            assignments[index] = cleaned
        } else {
            assignments.append(cleaned)
        }
    }

    public mutating func removeAssignments(_ ids: Set<Assignment.ID>) {
        assignments.removeAll { ids.contains($0.id) }
    }

    public mutating func setAssignmentDone(_ done: Bool, id: Assignment.ID) throws(AssignmentError) {
        guard let index = assignments.firstIndex(where: { $0.id == id }) else { throw AssignmentError.notFound }
        assignments[index].isDone = done
    }
}
