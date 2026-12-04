import Foundation

/// Everything the user keeps: the planning data, the schedules built from
/// it (one per scenario, one of them active) and the personal agenda.
public struct Library: Codable, Hashable, Sendable {
    public var dataset: Dataset
    public var agenda: AgendaBook
    public var modifiedAt: Date
    /// Every scenario, in the order they were created. Never empty.
    public internal(set) var scenarios: [Scenario]
    /// The scenario shown everywhere (schedule screen, widgets, watch, Siri)
    /// and exported to the desktop version.
    public internal(set) var activeScenarioID: Scenario.ID
    /// Homework, exams, readings and projects (`Assignments.swift`), in the
    /// order they were added.
    public var assignments: [Assignment]
    /// What the JSON this library was read from lacked because an older
    /// version of the app wrote it (`Library.merging(olderFormatCopy:)`).
    /// Never written, and ignored by `==` and `hash`.
    var formatGaps = FormatGaps()

    public init(
        dataset: Dataset = Dataset(),
        schedule: Schedule? = nil,
        agenda: AgendaBook = AgendaBook(),
        assignments: [Assignment] = [],
        modifiedAt: Date = .now
    ) {
        self.dataset = dataset
        self.agenda = agenda
        self.assignments = assignments
        self.modifiedAt = modifiedAt
        scenarios = [Scenario.primary(schedule: schedule)]
        activeScenarioID = Scenario.primaryID
    }

    /// The active scenario's schedule.
    public var schedule: Schedule? {
        get { scenarios.first { $0.id == activeScenarioID }?.schedule }
        set {
            if let index = scenarios.firstIndex(where: { $0.id == activeScenarioID }) {
                scenarios[index].schedule = newValue
            }
        }
    }

    private enum CodingKeys: String, CodingKey {
        case dataset, schedule, agenda, modifiedAt
        case scenarios, activeScenarioID = "activeScenario"
        case assignments
    }

    /// Libraries saved before the agenda or the scenarios existed still
    /// open: their schedule becomes the first scenario.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        dataset = try container.decode(Dataset.self, forKey: .dataset)
        agenda = try container.decodeIfPresent(AgendaBook.self, forKey: .agenda) ?? AgendaBook()
        modifiedAt = try container.decode(Date.self, forKey: .modifiedAt)
        // Libraries saved before assignments existed have none. One that
        // cannot be read is left out rather than losing the whole library.
        let storedAssignments = try? container.decodeIfPresent([FailableAssignment].self, forKey: .assignments)
        assignments = storedAssignments?.compactMap(\.value) ?? []
        // A missing key, not an empty list: written by a version that knew
        // nothing of these, and would have dropped them.
        formatGaps = FormatGaps(
            lacksScenarios: !container.contains(.scenarios),
            lacksAssignments: !container.contains(.assignments))
        let active = try container.decodeIfPresent(Schedule.self, forKey: .schedule)

        var seen = Set<Scenario.ID>()
        let stored = (try container.decodeIfPresent([Scenario].self, forKey: .scenarios) ?? [])
            .filter { seen.insert($0.id).inserted }
        guard !stored.isEmpty else {
            scenarios = [Scenario.primary(schedule: active)]
            activeScenarioID = Scenario.primaryID
            return
        }
        let wanted = try container.decodeIfPresent(String.self, forKey: .activeScenarioID)
        let index = stored.firstIndex { $0.id == wanted } ?? 0
        var list = stored
        // The active schedule lives under `schedule`, where older versions
        // look for it, and only there.
        list[index].schedule = active
        scenarios = list
        activeScenarioID = list[index].id
    }

    /// The active schedule is written once, under `schedule`; the other
    /// scenarios keep theirs.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(dataset, forKey: .dataset)
        try container.encodeIfPresent(schedule, forKey: .schedule)
        try container.encode(agenda, forKey: .agenda)
        try container.encode(modifiedAt, forKey: .modifiedAt)
        try container.encode(assignments, forKey: .assignments)
        let stored = scenarios.map { scenario in
            var copy = scenario
            if copy.id == activeScenarioID { copy.schedule = nil }
            return copy
        }
        try container.encode(stored, forKey: .scenarios)
        try container.encode(activeScenarioID, forKey: .activeScenarioID)
    }

    public static func decode(_ data: Data) throws -> Library {
        try JSONDecoder.library.decode(Library.self, from: data)
    }

    public func encoded() throws -> Data {
        try JSONEncoder.library.encode(self)
    }
}

// MARK: - Copies written by older versions

/// The fields a stored library lacked because an older version of the app
/// wrote it. Bookkeeping only: two libraries with the same contents are
/// equal whatever format they were read from.
struct FormatGaps: Hashable, Sendable {
    /// Written before scenarios (and locked sessions) existed.
    var lacksScenarios = false
    /// Written before assignments existed.
    var lacksAssignments = false

    static func == (lhs: FormatGaps, rhs: FormatGaps) -> Bool { true }
    func hash(into hasher: inout Hasher) {}
}

extension Library {
    /// Read from a copy written by a version without scenarios: the other
    /// scenarios and every lock were dropped when it was saved.
    public var decodedWithoutScenarios: Bool { formatGaps.lacksScenarios }
    /// Read from a copy written by a version without assignments: they were
    /// dropped when it was saved.
    public var decodedWithoutAssignments: Bool { formatGaps.lacksAssignments }
    /// Saved by an older version of the app, which left out data it did not
    /// know about.
    public var isFromOlderVersion: Bool { decodedWithoutScenarios || decodedWithoutAssignments }

    /// Once the library has been saved again in the current format, there
    /// is nothing left to recover from another copy.
    public mutating func forgetOlderFormat() {
        formatGaps = FormatGaps()
    }

    /// `olderFormatCopy`, the more recent copy, completed with what the
    /// version that saved it could not keep, taken from this library:
    ///
    /// - without assignments: this library's assignments;
    /// - without scenarios: this library's scenarios, the active one taking
    ///   the copy's schedule (the only one that version could see and
    ///   change). This library's locks are kept on the sessions that are
    ///   still in the same place, room included; the others are dropped.
    ///
    /// Everything else (data, agenda, date of the change) comes from the
    /// copy. A copy in the current format is returned as it is.
    public func merging(olderFormatCopy copy: Library) -> Library {
        var merged = copy
        merged.formatGaps = FormatGaps()
        if copy.decodedWithoutAssignments {
            merged.assignments = assignments
        }
        if copy.decodedWithoutScenarios {
            var list = scenarios
            let index = list.firstIndex { $0.id == activeScenarioID } ?? 0
            var schedule = copy.schedule
            if var updated = schedule, let previous = list[index].schedule {
                let placements = Set(updated.placements)
                let stillInPlace = previous.lockedPlacements.filter { placements.contains($0) }
                updated.lockedIDs.formUnion(stillInPlace.map(\.id))
                schedule = updated
            }
            list[index].schedule = schedule
            merged.scenarios = list
            merged.activeScenarioID = list[index].id
        }
        return merged
    }
}

/// Whose week to show.
public enum Scope: Hashable, Codable, Sendable {
    case everyone
    case group(String)
    case student(String)
    case teacher(String)
    case room(String)

    public func includes(_ placement: Placement, in dataset: Dataset) -> Bool {
        switch self {
        case .everyone:
            return true
        case .group(let group):
            return dataset.course(placement.courseID)?.groups.contains(group) ?? false
        case .student(let id):
            return dataset.student(id)?.courseIDs.contains(placement.courseID) ?? false
        case .teacher(let id):
            return dataset.course(placement.courseID)?.teacherID == id
        case .room(let id):
            return placement.roomID == id
        }
    }

    /// `false` once the student, group, teacher or room has been removed.
    public func exists(in dataset: Dataset) -> Bool {
        switch self {
        case .everyone: true
        case .group(let group): dataset.groups.contains(group)
        case .student(let id): dataset.student(id) != nil
        case .teacher(let id): dataset.teacher(id) != nil
        case .room(let id): dataset.room(id) != nil
        }
    }

    public func title(in dataset: Dataset) -> String {
        switch self {
        case .everyone: String(localized: "Tout l’établissement", bundle: .module, comment: "Portée : tout l’horaire")
        case .group(let group): String(localized: "Groupe \(group)", bundle: .module)
        case .student(let id): dataset.student(id)?.name ?? id
        case .teacher(let id): dataset.teacher(id)?.name ?? id
        case .room(let id): dataset.room(id)?.name ?? id
        }
    }
}

/// A placement resolved against the data, ready to display.
public struct Lesson: Identifiable, Hashable, Sendable {
    public var placement: Placement
    public var courseName: String
    public var teacherName: String
    public var roomName: String
    public var groups: [String]
    public var sessionCount: Int
    public var length: Int
    /// Pinned by the user: kept in place when the rest is generated again.
    public var isLocked: Bool = false

    public var id: String { placement.id }
    public var day: Int { placement.day }
    public var start: Int { placement.start }
    public var end: Int { placement.start + length }
    public var timeRange: String { Week.timeRange(start: start, length: length) }

    /// Minutes since midnight.
    public var startMinute: Int { Week.firstMinute + start * Week.minutesPerSlot }
    public var endMinute: Int { Week.firstMinute + end * Week.minutesPerSlot }
}

extension Library {
    public func lessons(for scope: Scope) -> [Lesson] {
        guard let schedule else { return [] }
        return schedule.placements.compactMap { placement -> Lesson? in
            guard scope.includes(placement, in: dataset),
                  let course = dataset.course(placement.courseID),
                  let session = course.sessions[safe: placement.session - 1]
            else { return nil }
            return Lesson(
                placement: placement,
                courseName: course.name,
                teacherName: dataset.teacher(course.teacherID)?.name ?? course.teacherID,
                roomName: dataset.room(placement.roomID)?.name ?? placement.roomID,
                groups: course.groups,
                sessionCount: course.sessions.count,
                length: session.slots,
                isLocked: schedule.isLocked(placement.id))
        }
        .sorted { ($0.day, $0.start, $0.courseName) < ($1.day, $1.start, $1.courseName) }
    }
}

/// Maps the generic Monday–Friday week onto real dates.
public enum Agenda {
    /// 0 for Monday … 4 for Friday, `nil` on weekends.
    public static func weekday(of date: Date, calendar: Calendar = .current) -> Int? {
        let weekday = calendar.component(.weekday, from: date) // 1 = Sunday
        let index = (weekday + 5) % 7
        return Week.days.contains(index) ? index : nil
    }

    public static func minuteOfDay(_ date: Date, calendar: Calendar = .current) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    /// The lesson in progress, or the next one this week, wrapping to Monday.
    public static func next(after date: Date, in lessons: [Lesson], calendar: Calendar = .current) -> (lesson: Lesson, isNow: Bool)? {
        let minute = minuteOfDay(date, calendar: calendar)
        if let today = weekday(of: date, calendar: calendar) {
            if let current = lessons.first(where: { $0.day == today && $0.startMinute <= minute && minute < $0.endMinute }) {
                return (lesson: current, isNow: true)
            }
            if let later = lessons.first(where: { $0.day == today && $0.startMinute > minute }) {
                return (lesson: later, isNow: false)
            }
            if let upcoming = lessons.first(where: { $0.day > today }) {
                return (lesson: upcoming, isNow: false)
            }
        }
        return lessons.first.map { (lesson: $0, isNow: false) }
    }

    /// The real date and time a lesson next starts.
    public static func startDate(of lesson: Lesson, after date: Date, calendar: Calendar = .current) -> Date {
        let today = weekday(of: date, calendar: calendar) ?? 5
        var offset = lesson.day - today
        if offset < 0 || (offset == 0 && lesson.endMinute <= minuteOfDay(date, calendar: calendar)) {
            offset += 7
        }
        let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: date)) ?? date
        return calendar.date(byAdding: .minute, value: lesson.startMinute, to: day) ?? day
    }
}

// MARK: - Storage

/// Where the library lives on disk: the shared App Group container when the
/// app is signed with one (so widgets can read it), Application Support
/// otherwise.
public enum LibraryStore {
    public static let fileName = "bibliotheque.json"
    public static let scopeKey = "portee"
    public static let modeKey = "mode"

    /// Read from the `OptiAppGroup` key of the main bundle's Info.plist.
    public static var appGroup: String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "OptiAppGroup") as? String,
              !value.isEmpty, !value.contains("$(")
        else { return nil }
        return value
    }

    public static var directory: URL {
        if let appGroup,
           let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) {
            return container
        }
        return URL.applicationSupportDirectory.appending(path: "OptiHoraire", directoryHint: .isDirectory)
    }

    public static var fileURL: URL { directory.appending(path: fileName) }

    public static var sharedDefaults: UserDefaults {
        appGroup.flatMap(UserDefaults.init(suiteName:)) ?? .standard
    }

    public static func load() -> Library? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? Library.decode(data)
    }

    public static func save(_ library: Library) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try library.encoded().write(to: fileURL, options: .atomic)
    }

    public static var scope: Scope {
        get {
            sharedDefaults.data(forKey: scopeKey).flatMap { try? JSONDecoder().decode(Scope.self, from: $0) } ?? .everyone
        }
        set {
            sharedDefaults.set(try? JSONEncoder().encode(newValue), forKey: scopeKey)
        }
    }
}

extension LibraryStore {
    /// Which half of the app the user has chosen. `nil` until they choose.
    public static var mode: AppMode? {
        get { sharedDefaults.string(forKey: modeKey).flatMap(AppMode.init(rawValue:)) }
        set { sharedDefaults.set(newValue?.rawValue, forKey: modeKey) }
    }
}

/// The two halves of the app, used apart or together.
public enum AppMode: String, CaseIterable, Codable, Hashable, Sendable {
    /// Build timetables for a school: courses, teachers, rooms, students.
    case planning = "planification"
    /// Keep one's own timetable, imported from one or more calendars.
    case agenda = "agenda"
    case both = "les-deux"

    public var includesPlanning: Bool { self != .agenda }
    public var includesAgenda: Bool { self != .planning }

    public var title: String {
        switch self {
        case .planning: String(localized: "Générer des horaires", bundle: .module, comment: "Mode de l’app")
        case .agenda: String(localized: "Gérer mon emploi du temps", bundle: .module, comment: "Mode de l’app")
        case .both: String(localized: "Les deux", bundle: .module, comment: "Mode de l’app")
        }
    }

    public var summary: String {
        switch self {
        case .planning: String(localized: "Saisissez cours, enseignants, locaux et élèves ; OptiHoraire compose l’horaire de l’établissement.", bundle: .module)
        case .agenda: String(localized: "Importez un ou plusieurs horaires et gardez votre semaine en ordre, chevauchements compris.", bundle: .module)
        case .both: String(localized: "Générez un horaire, puis ajoutez-le à votre emploi du temps avec vos autres engagements.", bundle: .module)
        }
    }

    public var systemImage: String {
        switch self {
        case .planning: "square.grid.3x3.topleft.filled"
        case .agenda: "calendar"
        case .both: "square.split.2x1"
        }
    }
}

extension JSONEncoder {
    static var library: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

extension JSONDecoder {
    static var library: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
