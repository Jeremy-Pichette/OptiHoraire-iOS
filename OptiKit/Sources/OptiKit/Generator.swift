import Foundation

public struct GenerationOptions: Codable, Hashable, Sendable {
    public static let scheduleRange = 1...1000

    public var priority: Priority
    /// Complete schedules to compare before keeping the best one.
    public var schedulesToCompare: Int
    /// Candidate placements to examine before giving up.
    public var searchLimit: Int
    /// Fixed seed for a reproducible draw; random when `nil`.
    public var seed: UInt64?

    public init(
        priority: Priority = .balanced,
        schedulesToCompare: Int = 100,
        searchLimit: Int = 100_000,
        seed: UInt64? = nil
    ) {
        self.priority = priority
        self.schedulesToCompare = schedulesToCompare
        self.searchLimit = searchLimit
        self.seed = seed
    }
}

public struct GenerationProgress: Sendable {
    public var statistics: SearchStatistics
    public var bestScore: Int?
    public var options: GenerationOptions

    /// Rough completion, driven by whichever limit is closer.
    public var fraction: Double {
        let compared = Double(statistics.schedulesCompared) / Double(options.schedulesToCompare)
        let examined = Double(statistics.placementsExamined) / Double(options.searchLimit)
        return min(1, max(compared, examined))
    }
}

public enum GenerationOutcome: Sendable {
    case scheduled(Schedule)
    case failed(reasons: [String], statistics: SearchStatistics?)
    case cancelled
}

public enum Generator {
    /// Runs the search away from the caller's actor.
    @concurrent
    public static func generate(
        _ dataset: Dataset,
        options: GenerationOptions = .init(),
        locked: [Placement] = [],
        progress: (@Sendable (GenerationProgress) -> Void)? = nil
    ) async -> GenerationOutcome {
        run(dataset, options: options, locked: locked, progress: progress)
    }

    /// Checks the preconditions, then explores complete schedules by
    /// backtracking and keeps the best-scoring one.
    ///
    /// `locked` placements are hard constraints: each keeps its day, start
    /// and room, and everything else is placed around them. Locks that
    /// cannot hold (a removed course, an unavailable teacher, two locks
    /// that clash…) fail at once, with the reason.
    public static func run(
        _ dataset: Dataset,
        options: GenerationOptions = .init(),
        locked: [Placement] = [],
        progress: (@Sendable (GenerationProgress) -> Void)? = nil
    ) -> GenerationOutcome {
        if let blocking = preconditionFailures(in: dataset) {
            return .failed(reasons: blocking, statistics: nil)
        }
        let lockFailures = lockProblems(locked, in: dataset)
        if !lockFailures.isEmpty {
            return .failed(
                reasons: lockFailures + [String(localized: "Déverrouillez ou corrigez ces séances, puis relancez la génération.", bundle: .module)],
                statistics: nil)
        }
        if !Diagnostics.capacity(of: dataset).isEmpty {
            return .failed(reasons: Diagnostics.explainFailure(of: dataset), statistics: nil)
        }

        var options = options
        options.schedulesToCompare = options.schedulesToCompare.clamped(to: GenerationOptions.scheduleRange)
        options.searchLimit = max(1, options.searchLimit)
        let seed = options.seed ?? UInt64.random(in: 0..<(1 << 53))

        let problem = Problem(dataset, locked: locked)
        var search = Search(problem: problem, options: options, seed: seed, progress: progress)
        search.run()

        if search.wasCancelled {
            return .cancelled
        }
        guard let best = search.best else {
            var reasons = Diagnostics.explainFailure(of: dataset)
            if !locked.isEmpty {
                let count = locked.count
                let message = count == 1
                    ? String(
                        localized: "Aucun horaire complet ne respecte la séance verrouillée\u{00A0}: déverrouillez-la pour laisser plus de place au reste.",
                        bundle: .module)
                    : String(
                        localized: "Aucun horaire complet ne respecte les \(count) séances verrouillées\u{00A0}: déverrouillez-en pour laisser plus de place au reste.",
                        bundle: .module)
                reasons.insert(message, at: 0)
            }
            if search.statistics.hitSearchLimit {
                reasons.insert(
                    String(
                        localized: "La limite de placements examinés a été atteinte; l’absence de solution n’est pas confirmée.",
                        bundle: .module),
                    at: 0)
            }
            return .failed(reasons: reasons, statistics: search.statistics)
        }
        return .scheduled(Schedule(
            placements: problem.placements(for: best.choices),
            evaluation: best.evaluation,
            statistics: search.statistics,
            seed: seed,
            lockedIDs: Set(locked.map(\.id))))
    }

    /// Why the locks cannot all hold, or an empty array when they can.
    /// Each lock is checked against the data, then against the others.
    public static func lockProblems(_ locked: [Placement], in dataset: Dataset) -> [String] {
        struct Pinned {
            var placement: Placement
            var course: Course
            var span: WeekMask
            var name: String
        }
        var problems: [String] = []
        var seen = Set<String>()
        var pinned: [Pinned] = []

        for placement in locked {
            guard let course = dataset.course(placement.courseID) else {
                problems.append(String(localized: "Séance verrouillée \(placement.id)\u{00A0}: le cours \(placement.courseID) n’existe plus.", bundle: .module))
                continue
            }
            let name = String(localized: "\(course.name) (\(course.id)), séance \(placement.session)", bundle: .module, comment: "Nom d’une séance verrouillée : nom du cours, code, numéro")
            guard seen.insert(placement.id).inserted else {
                problems.append(String(localized: "\(name) est verrouillée deux fois.", bundle: .module))
                continue
            }
            guard course.sessions.indices.contains(placement.session - 1) else {
                problems.append(String(localized: "\(name)\u{00A0}: ce cours ne compte plus que \(course.sessions.count) séance(s).", bundle: .module))
                continue
            }
            let session = course.sessions[placement.session - 1]
            guard Week.days.contains(placement.day),
                  placement.start >= 0,
                  session.slots > 0,
                  placement.start + session.slots <= Week.slotsPerDay
            else {
                problems.append(String(localized: "\(name)\u{00A0}: avec sa durée actuelle, elle dépasse la journée.", bundle: .module))
                continue
            }
            guard let room = dataset.room(placement.roomID) else {
                problems.append(String(localized: "\(name)\u{00A0}: le local \(placement.roomID) n’existe plus.", bundle: .module))
                continue
            }
            let dayName = Week.sentenceDayName(placement.day)
            let times = Week.timeRange(start: placement.start, length: session.slots)
            let when = String(localized: "le \(dayName) \(times)", bundle: .module, comment: "Moment d’une séance : jour de la semaine, puis heures")
            let span = WeekMask.span(day: placement.day, start: placement.start, length: session.slots)
            var holds = true
            if !room.accepts(course, session: session) {
                problems.append(String(localized: "\(name)\u{00A0}: \(room.name) ne convient plus (type de local ou capacité).", bundle: .module))
                holds = false
            }
            if !room.availability.contains(span) {
                problems.append(String(localized: "\(name)\u{00A0}: \(room.name) n’est pas disponible \(when).", bundle: .module))
                holds = false
            }
            if let teacher = dataset.teacher(course.teacherID), !teacher.availability.contains(span) {
                problems.append(String(localized: "\(name)\u{00A0}: \(teacher.name) n’est pas disponible \(when).", bundle: .module))
                holds = false
            }
            if holds {
                pinned.append(Pinned(placement: placement, course: course, span: span, name: name))
            }
        }

        let participants = dataset.participants
        for (index, a) in pinned.enumerated() {
            for b in pinned[(index + 1)...] where a.span.intersects(b.span) {
                var shared: [String] = []
                if a.course.id == b.course.id {
                    shared.append(String(localized: "le même cours", bundle: .module, comment: "Ce que partagent deux séances verrouillées"))
                } else {
                    if a.course.teacherID == b.course.teacherID { shared.append(String(localized: "le même enseignant", bundle: .module, comment: "Ce que partagent deux séances verrouillées")) }
                    if !Set(a.course.groups).isDisjoint(with: b.course.groups) { shared.append(String(localized: "un groupe", bundle: .module, comment: "Ce que partagent deux séances verrouillées")) }
                    if !participants[a.course.id, default: []].isDisjoint(with: participants[b.course.id, default: []]) {
                        shared.append(String(localized: "des élèves", bundle: .module, comment: "Ce que partagent deux séances verrouillées"))
                    }
                }
                if a.placement.roomID == b.placement.roomID { shared.append(String(localized: "le même local", bundle: .module, comment: "Ce que partagent deux séances verrouillées")) }
                if !shared.isEmpty {
                    let resources = shared.formatted(.list(type: .and))
                    problems.append(String(
                        localized: "\(a.name) et \(b.name) sont verrouillées au même moment alors qu’elles partagent \(resources).",
                        bundle: .module))
                }
            }
        }
        return problems
    }

    /// Problems that make a search pointless, or `nil` when there are none.
    static func preconditionFailures(in dataset: Dataset) -> [String]? {
        if dataset.courses.isEmpty {
            return [String(localized: "Ajoutez au moins un cours avant la génération.", bundle: .module)]
        }
        if dataset.teachers.isEmpty || dataset.rooms.isEmpty {
            return [String(localized: "Ajoutez au moins un enseignant et un local compatibles.", bundle: .module)]
        }
        for course in dataset.courses {
            if dataset.teacher(course.teacherID) == nil {
                return [String(localized: "\(course.id) référence l’enseignant « \(course.teacherID) », qui n’existe pas.", bundle: .module)]
            }
            let valid = !course.sessions.isEmpty && course.sessions.allSatisfy {
                $0.minutes > 0
                    && $0.minutes.isMultiple(of: Week.minutesPerSlot)
                    && $0.slots <= Week.slotsPerDay
            }
            if !valid {
                return [String(localized: "\(course.id) a une durée incompatible avec le nombre de créneaux par jour.", bundle: .module)]
            }
        }
        return nil
    }
}

// MARK: - Indexed problem

/// The dataset rewritten with integer indices and precomputed candidates,
/// so the inner loop never hashes a string.
struct Problem {
    struct Candidate {
        var day: Int
        var start: Int
        var room: Int
        var span: WeekMask
    }

    struct Unit {
        var course: Int
        var session: Int
        var candidates: [Candidate]
    }

    let dataset: Dataset
    let units: [Unit]
    let courseTeacher: [Int]
    let courseGroups: [[Int]]
    let courseStudents: [[Int]]
    let groupCount: Int
    let studentCount: Int
    /// Students who take exactly the same courses share a week, so they are
    /// scored once and weighted by their number.
    let profiles: [(courses: [Int], students: Int)]

    /// `locked` must already have passed `Generator.lockProblems`: each
    /// locked session gets its pinned placement as its only candidate.
    init(_ dataset: Dataset, locked: [Placement] = []) {
        self.dataset = dataset
        let pins = Dictionary(locked.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let roomIndex = Dictionary(dataset.rooms.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        let teacherIndex = Dictionary(uniqueKeysWithValues: dataset.teachers.enumerated().map { ($1.id, $0) })
        let courseIndex = Dictionary(uniqueKeysWithValues: dataset.courses.enumerated().map { ($1.id, $0) })

        var groupIndex: [String: Int] = [:]
        courseGroups = dataset.courses.map { course in
            Set(course.groups).map { group in
                if let index = groupIndex[group] { return index }
                groupIndex[group] = groupIndex.count
                return groupIndex.count - 1
            }
        }
        groupCount = groupIndex.count

        var students = Array(repeating: [Int](), count: dataset.courses.count)
        var profileCounts: [[Int]: Int] = [:]
        for (studentIndex, student) in dataset.students.enumerated() {
            let taken = Set(student.enrollments.compactMap { courseIndex[$0.courseID] }).sorted()
            for course in taken {
                students[course].append(studentIndex)
            }
            if !taken.isEmpty {
                profileCounts[taken, default: 0] += 1
            }
        }
        courseStudents = students
        studentCount = dataset.students.count
        profiles = profileCounts.map { (courses: $0.key, students: $0.value) }

        let teacherOfCourse = dataset.courses.map { teacherIndex[$0.teacherID]! }
        courseTeacher = teacherOfCourse

        var pinnedUnits: [Unit] = []
        var units: [Unit] = []
        for (c, course) in dataset.courses.enumerated() {
            let teacher = dataset.teachers[teacherOfCourse[c]]
            for (offset, session) in course.sessions.enumerated() {
                let id = Placement(courseID: course.id, session: offset + 1, day: 0, start: 0, roomID: "").id
                if let pin = pins[id], let room = roomIndex[pin.roomID] {
                    let span = WeekMask.span(day: pin.day, start: pin.start, length: session.slots)
                    pinnedUnits.append(Unit(
                        course: c, session: offset + 1,
                        candidates: [Candidate(day: pin.day, start: pin.start, room: room, span: span)]))
                    continue
                }
                var candidates: [Candidate] = []
                for day in Week.days {
                    for start in 0...(Week.slotsPerDay - session.slots) {
                        let span = WeekMask.span(day: day, start: start, length: session.slots)
                        guard teacher.availability.contains(span) else { continue }
                        for (r, room) in dataset.rooms.enumerated()
                        where room.accepts(course, session: session) && room.availability.contains(span) {
                            candidates.append(Candidate(day: day, start: start, room: r, span: span))
                        }
                    }
                }
                units.append(Unit(course: c, session: offset + 1, candidates: candidates))
            }
        }
        // Pinned sessions first: they claim their slots before anything
        // else is tried around them.
        self.units = pinnedUnits + units
    }

    /// In course order, then session order, whatever order the search used.
    func placements(for choices: [Int]) -> [Placement] {
        zip(units, choices)
            .sorted { ($0.0.course, $0.0.session) < ($1.0.course, $1.0.session) }
            .map { unit, choice in
                let candidate = unit.candidates[choice]
                return Placement(
                    courseID: dataset.courses[unit.course].id,
                    session: unit.session,
                    day: candidate.day,
                    start: candidate.start,
                    roomID: dataset.rooms[candidate.room].id)
            }
    }
}

// MARK: - Backtracking search

private struct Search {
    let problem: Problem
    let options: GenerationOptions
    let progress: (@Sendable (GenerationProgress) -> Void)?

    var rng: SplitMix64
    var statistics = SearchStatistics()
    var best: (choices: [Int], evaluation: Evaluation)?
    var wasCancelled = false

    var teacherBusy: [WeekMask]
    var groupBusy: [WeekMask]
    var studentBusy: [WeekMask]
    var roomBusy: [WeekMask]
    var courseBusy: [WeekMask]
    var choices: [Int]

    init(problem: Problem, options: GenerationOptions, seed: UInt64,
         progress: (@Sendable (GenerationProgress) -> Void)?) {
        self.problem = problem
        self.options = options
        self.progress = progress
        rng = SplitMix64(seed: seed)
        teacherBusy = Array(repeating: .empty, count: problem.dataset.teachers.count)
        groupBusy = Array(repeating: .empty, count: problem.groupCount)
        studentBusy = Array(repeating: .empty, count: problem.studentCount)
        roomBusy = Array(repeating: .empty, count: problem.dataset.rooms.count)
        courseBusy = Array(repeating: .empty, count: problem.dataset.courses.count)
        choices = Array(repeating: 0, count: problem.units.count)
    }

    mutating func run() {
        _ = explore(depth: 0)
        report()
    }

    /// Returns `true` when the search must stop altogether.
    private mutating func explore(depth: Int) -> Bool {
        if depth == problem.units.count {
            return recordCompleteSchedule()
        }

        let unit = problem.units[depth]
        let course = unit.course
        let teacher = problem.courseTeacher[course]
        var order = Array(unit.candidates.indices)

        // Fisher–Yates, drawn one step at a time: the search usually settles
        // long before the whole list would have been shuffled.
        for i in order.indices {
            let j = Int.random(in: i..<order.count, using: &rng)
            order.swapAt(i, j)
            let choice = order[i]
            let candidate = unit.candidates[choice]

            if statistics.placementsExamined >= options.searchLimit {
                statistics.hitSearchLimit = true
                return true
            }
            statistics.placementsExamined += 1
            if statistics.placementsExamined.isMultiple(of: 2000) {
                if Task.isCancelled {
                    wasCancelled = true
                    return true
                }
                report()
            }

            let span = candidate.span
            guard !teacherBusy[teacher].intersects(span),
                  !roomBusy[candidate.room].intersects(span),
                  problem.courseGroups[course].allSatisfy({ !groupBusy[$0].intersects(span) }),
                  problem.courseStudents[course].allSatisfy({ !studentBusy[$0].intersects(span) })
            else {
                statistics.placementsRejected += 1
                continue
            }

            occupy(span, course: course, room: candidate.room, teacher: teacher, release: false)
            choices[depth] = choice
            let stop = explore(depth: depth + 1)
            occupy(span, course: course, room: candidate.room, teacher: teacher, release: true)
            if stop { return true }
        }
        return false
    }

    private mutating func occupy(_ span: WeekMask, course: Int, room: Int, teacher: Int, release: Bool) {
        func apply(_ mask: inout WeekMask) {
            if release { mask.subtract(span) } else { mask.formUnion(span) }
        }
        apply(&teacherBusy[teacher])
        apply(&roomBusy[room])
        apply(&courseBusy[course])
        for group in problem.courseGroups[course] { apply(&groupBusy[group]) }
        for student in problem.courseStudents[course] { apply(&studentBusy[student]) }
    }

    private mutating func recordCompleteSchedule() -> Bool {
        statistics.schedulesCompared += 1
        let evaluation = Evaluator.evaluate(
            teachers: teacherBusy,
            groups: groupBusy,
            courses: courseBusy,
            profiles: problem.profiles,
            priority: options.priority)
        if best == nil || evaluation.score < best!.evaluation.score {
            best = (choices, evaluation)
        }
        report()
        if statistics.schedulesCompared >= options.schedulesToCompare {
            statistics.hitScheduleLimit = true
            return true
        }
        return false
    }

    private func report() {
        progress?(GenerationProgress(
            statistics: statistics,
            bestScore: best?.evaluation.score,
            options: options))
    }
}

// MARK: - Random source

/// Small, fast and reproducible: the same seed always draws the same schedule.
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
