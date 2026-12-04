import Foundation

public enum RoomKind: String, Codable, CaseIterable, Hashable, Sendable {
    case classroom = "classe"
    case lab = "laboratoire"

    public var label: String {
        switch self {
        case .classroom: String(localized: "Classe", bundle: .module, comment: "Type de local")
        case .lab: String(localized: "Laboratoire", bundle: .module, comment: "Type de local")
        }
    }
}

/// One weekly meeting of a course.
public struct Session: Codable, Hashable, Sendable {
    public var minutes: Int
    public var roomKind: RoomKind

    public init(minutes: Int, roomKind: RoomKind) {
        self.minutes = minutes
        self.roomKind = roomKind
    }

    public var slots: Int { minutes / Week.minutesPerSlot }
}

public struct Course: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var teacherID: String
    public var groups: [String]
    public var sessions: [Session]
    public var minimumCapacity: Int

    public init(
        id: String,
        name: String,
        teacherID: String,
        groups: [String],
        sessions: [Session],
        minimumCapacity: Int
    ) {
        self.id = id
        self.name = name
        self.teacherID = teacherID
        self.groups = groups
        self.sessions = sessions
        self.minimumCapacity = minimumCapacity
    }

    public var weeklySlots: Int { sessions.reduce(0) { $0 + $1.slots } }
}

public struct Teacher: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var availability: WeekMask

    public init(id: String, name: String, availability: WeekMask = .full) {
        self.id = id
        self.name = name
        self.availability = availability
    }
}

public struct Room: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var kind: RoomKind
    public var capacity: Int
    public var availability: WeekMask

    public init(id: String, name: String, kind: RoomKind, capacity: Int, availability: WeekMask = .full) {
        self.id = id
        self.name = name
        self.kind = kind
        self.capacity = capacity
        self.availability = availability
    }

    public func accepts(_ course: Course, session: Session) -> Bool {
        kind == session.roomKind && capacity >= course.minimumCapacity
    }
}

public struct Enrollment: Codable, Hashable, Sendable {
    public var courseID: String
    public var group: String

    public init(courseID: String, group: String) {
        self.courseID = courseID
        self.group = group
    }
}

public struct Student: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var enrollments: [Enrollment]

    public init(id: String, name: String, enrollments: [Enrollment]) {
        self.id = id
        self.name = name
        self.enrollments = enrollments
    }

    public var courseIDs: Set<String> { Set(enrollments.map(\.courseID)) }
}

/// Everything the generator needs, in the order the user entered it.
public struct Dataset: Codable, Hashable, Sendable {
    public var courses: [Course]
    public var teachers: [Teacher]
    public var rooms: [Room]
    public var students: [Student]

    public init(courses: [Course] = [], teachers: [Teacher] = [], rooms: [Room] = [], students: [Student] = []) {
        self.courses = courses
        self.teachers = teachers
        self.rooms = rooms
        self.students = students
    }

    public var isEmpty: Bool {
        courses.isEmpty && teachers.isEmpty && rooms.isEmpty && students.isEmpty
    }

    public func course(_ id: String) -> Course? { courses.first { $0.id == id } }
    public func teacher(_ id: String) -> Teacher? { teachers.first { $0.id == id } }
    public func room(_ id: String) -> Room? { rooms.first { $0.id == id } }
    public func student(_ id: String) -> Student? { students.first { $0.id == id } }

    public var groups: [String] {
        var seen = Set<String>()
        return courses.flatMap(\.groups).filter { seen.insert($0).inserted }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Course → students enrolled in it.
    public var participants: [String: Set<String>] {
        var result: [String: Set<String>] = [:]
        let known = Set(courses.map(\.id))
        for student in students {
            for enrollment in student.enrollments where known.contains(enrollment.courseID) {
                result[enrollment.courseID, default: []].insert(student.id)
            }
        }
        return result
    }
}

/// One session of a course, pinned to a day, a start slot and a room.
public struct Placement: Identifiable, Codable, Hashable, Sendable {
    public var courseID: String
    /// 1-based, as in the desktop app.
    public var session: Int
    public var day: Int
    public var start: Int
    public var roomID: String

    public init(courseID: String, session: Int, day: Int, start: Int, roomID: String) {
        self.courseID = courseID
        self.session = session
        self.day = day
        self.start = start
        self.roomID = roomID
    }

    public var id: String { "\(courseID)#\(session)" }
}

public enum Priority: String, Codable, CaseIterable, Hashable, Sendable {
    case balanced = "equilibree"
    case fewerGaps = "moins-de-trous"
    case spread = "repartition"

    public var label: String {
        switch self {
        case .balanced: String(localized: "Équilibrée", bundle: .module, comment: "Priorité de génération")
        case .fewerGaps: String(localized: "Moins de trous", bundle: .module, comment: "Priorité de génération")
        case .spread: String(localized: "Répartition", bundle: .module, comment: "Priorité de génération")
        }
    }

    public var summary: String {
        switch self {
        case .balanced: String(localized: "Compromis entre journées compactes et semaine régulière.", bundle: .module)
        case .fewerGaps: String(localized: "Regroupe les cours pour limiter l’attente entre deux séances.", bundle: .module)
        case .spread: String(localized: "Étale la charge de façon égale du lundi au vendredi.", bundle: .module)
        }
    }

    var weights: (gaps: Int, spread: Int) {
        switch self {
        case .balanced: (1, 1)
        case .fewerGaps: (2, 0)
        case .spread: (0, 1)
        }
    }
}

public struct Evaluation: Codable, Hashable, Sendable {
    /// Free 30-minute slots between two classes, summed over groups,
    /// teachers and students.
    public var gaps: Int
    public var weeklyImbalance: Int
    public var dailyImbalance: Int
    public var score: Int
    public var priority: Priority
}

public struct SearchStatistics: Codable, Hashable, Sendable {
    public var schedulesCompared = 0
    public var placementsExamined = 0
    public var placementsRejected = 0
    public var hitScheduleLimit = false
    public var hitSearchLimit = false

    public var isExhaustive: Bool { !hitScheduleLimit && !hitSearchLimit }

    public init() {}
}

public struct Schedule: Codable, Hashable, Sendable {
    public var placements: [Placement]
    public var evaluation: Evaluation
    public var statistics: SearchStatistics
    public var seed: UInt64
    public var generatedAt: Date
    /// Sessions the user has pinned (by `Placement.id`): their day, start
    /// and room are kept when the rest is generated again.
    public var lockedIDs: Set<String>

    public init(
        placements: [Placement],
        evaluation: Evaluation,
        statistics: SearchStatistics,
        seed: UInt64,
        generatedAt: Date = .now,
        lockedIDs: Set<String> = []
    ) {
        self.placements = placements
        self.evaluation = evaluation
        self.statistics = statistics
        self.seed = seed
        self.generatedAt = generatedAt
        self.lockedIDs = lockedIDs
    }

    private enum CodingKeys: String, CodingKey {
        case placements, evaluation, statistics, seed, generatedAt
        case lockedIDs = "locked"
    }

    /// Schedules saved before locks existed still open.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        placements = try container.decode([Placement].self, forKey: .placements)
        evaluation = try container.decode(Evaluation.self, forKey: .evaluation)
        statistics = try container.decode(SearchStatistics.self, forKey: .statistics)
        seed = try container.decode(UInt64.self, forKey: .seed)
        generatedAt = try container.decode(Date.self, forKey: .generatedAt)
        lockedIDs = Set(try container.decodeIfPresent([String].self, forKey: .lockedIDs) ?? [])
    }

    /// Writes the locks only when there are some, and sorted, so an
    /// unlocked schedule is written exactly as older versions wrote it.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(placements, forKey: .placements)
        try container.encode(evaluation, forKey: .evaluation)
        try container.encode(statistics, forKey: .statistics)
        try container.encode(seed, forKey: .seed)
        try container.encode(generatedAt, forKey: .generatedAt)
        if !lockedIDs.isEmpty {
            try container.encode(lockedIDs.sorted(), forKey: .lockedIDs)
        }
    }

    /// The pinned placements, in schedule order. Locks whose session is no
    /// longer in the schedule are left out.
    public var lockedPlacements: [Placement] {
        placements.filter { lockedIDs.contains($0.id) }
    }

    public func isLocked(_ placementID: String) -> Bool {
        lockedIDs.contains(placementID)
    }
}
