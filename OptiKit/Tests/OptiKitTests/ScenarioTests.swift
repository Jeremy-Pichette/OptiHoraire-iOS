import Foundation
import Testing
@testable import OptiKit

/// A whole-second date, so ISO 8601 round trips compare equal.
private let fixedDate = Date(timeIntervalSince1970: 1_800_000_000)

private func generated(
    _ dataset: Dataset = .sample,
    seed: UInt64 = 42,
    locked: [Placement] = []
) throws -> Schedule {
    let outcome = Generator.run(dataset, options: GenerationOptions(schedulesToCompare: 20, seed: seed), locked: locked)
    guard case .scheduled(var schedule) = outcome else {
        Issue.record("Aucun horaire : \(outcome)")
        throw CancellationError()
    }
    schedule.generatedAt = fixedDate
    return schedule
}

private func failureReasons(_ outcome: GenerationOutcome) -> [String]? {
    if case .failed(let reasons, _) = outcome { reasons } else { nil }
}

@Suite struct LockedSessionTests {
    @Test func `locked sessions keep their day, time and room`() throws {
        // Friday 16:00, room C-305: not where the search would usually go.
        let pins = [
            Placement(courseID: "FRA-0001", session: 1, day: 4, start: 16, roomID: "C-305"),
            Placement(courseID: "PHI-0101", session: 1, day: 0, start: 0, roomID: "A-202"),
        ]
        for seed: UInt64 in [1, 7, 42] {
            let schedule = try generated(seed: seed, locked: pins)
            for pin in pins {
                #expect(schedule.placements.contains(pin), "La séance \(pin.id) a bougé (graine \(seed)).")
            }
            #expect(schedule.lockedIDs == Set(pins.map(\.id)))
            #expect(Verifier.problems(in: schedule.placements, for: .sample).isEmpty)
            let expected = Dataset.sample.courses.reduce(0) { $0 + $1.sessions.count }
            #expect(schedule.placements.count == expected)
        }
    }

    @Test func `placements stay in course order with locks`() throws {
        let pin = Placement(courseID: "PHI-0101", session: 1, day: 2, start: 4, roomID: "A-201")
        let schedule = try generated(locked: [pin])
        let order = schedule.placements.map(\.id)
        let expected = Dataset.sample.courses.flatMap { course in
            course.sessions.indices.map { "\(course.id)#\($0 + 1)" }
        }
        #expect(order == expected)
    }

    @Test func `a lock the teacher cannot attend fails with the reason`() {
        // Mme García does not teach on Mondays.
        let pin = Placement(courseID: "ESP-0008", session: 1, day: 0, start: 2, roomID: "A-201")
        let outcome = Generator.run(.sample, options: GenerationOptions(seed: 1), locked: [pin])
        let reasons = failureReasons(outcome)
        // The day comes from the calendar, in the test machine's language.
        let monday = Week.sentenceDayName(0)
        #expect(reasons?.contains { $0.contains("Mme García") && $0.contains(monday) } == true)
        if case .failed(_, let statistics) = outcome {
            #expect(statistics == nil, "Un verrou impossible n’a pas besoin de recherche.")
        }
    }

    @Test func `two locks that clash fail with the shared resource`() {
        let pins = [
            Placement(courseID: "FRA-0001", session: 1, day: 1, start: 0, roomID: "A-201"),
            Placement(courseID: "FRA-0002", session: 1, day: 1, start: 1, roomID: "A-202"),
        ]
        let reasons = failureReasons(Generator.run(.sample, locked: pins))
        let sameTeacher = String(localized: "le même enseignant", bundle: OptiKitResources.bundle)
        #expect(reasons?.contains { $0.contains("FRA-0001") && $0.contains("FRA-0002") && $0.contains(sameTeacher) } == true)
    }

    @Test func `a lock on a removed course or an unsuitable room fails`() {
        let gone = Placement(courseID: "XYZ-9999", session: 1, day: 0, start: 0, roomID: "A-201")
        #expect(failureReasons(Generator.run(.sample, locked: [gone]))?.contains { $0.contains("XYZ-9999") } == true)

        // A classroom session pinned in a laboratory.
        let lab = Placement(courseID: "MAT-2001", session: 1, day: 1, start: 4, roomID: "B-110")
        #expect(failureReasons(Generator.run(.sample, locked: [lab]))?.contains { $0.contains("MAT-2001") && $0.contains("Laboratoire B-110") } == true)
    }

    @Test func `valid locks report no problem`() {
        let pin = Placement(courseID: "FRA-0001", session: 2, day: 3, start: 6, roomID: "C-305")
        #expect(Generator.lockProblems([pin], in: .sample).isEmpty)
        #expect(Generator.lockProblems([pin, pin], in: .sample).count == 1)
    }

    @Test func `locks no schedule can honour fail explicitly`() {
        // One teacher, one room, two one-hour courses, and only one free
        // hour once the first is pinned in the middle of the only window.
        let window = WeekMask.span(day: 0, start: 0, length: 4)
        let dataset = Dataset(
            courses: [
                Course(id: "A", name: "A", teacherID: "T", groups: ["1"],
                       sessions: [Session(minutes: 60, roomKind: .classroom)], minimumCapacity: 10),
                Course(id: "B", name: "B", teacherID: "T", groups: ["2"],
                       sessions: [Session(minutes: 60, roomKind: .classroom)], minimumCapacity: 10),
            ],
            teachers: [Teacher(id: "T", name: "Enseignant", availability: window)],
            rooms: [Room(id: "R", name: "Salle", kind: .classroom, capacity: 20, availability: window)])
        // Without the lock, A and B fit side by side.
        #expect(failureReasons(Generator.run(dataset, options: GenerationOptions(seed: 3))) == nil)
        let pin = Placement(courseID: "A", session: 1, day: 0, start: 1, roomID: "R")
        let reasons = failureReasons(Generator.run(dataset, options: GenerationOptions(seed: 3), locked: [pin]))
        let expected = String(
            localized: "Aucun horaire complet ne respecte la séance verrouillée\u{00A0}: déverrouillez-la pour laisser plus de place au reste.",
            bundle: OptiKitResources.bundle)
        #expect(reasons?.first == expected)
    }

    @Test func `locking and unlocking through the library`() throws {
        var library = Library(dataset: .sample, schedule: try generated(), modifiedAt: fixedDate)
        let target = try #require(library.schedule?.placements.first)
        library.setLocked(true, placementID: target.id)
        #expect(library.isLocked(target.id))
        #expect(library.lockedPlacements == [target])
        #expect(library.lessons(for: .everyone).first { $0.id == target.id }?.isLocked == true)
        library.setLocked(true, placementID: "INCONNU#1")
        #expect(library.schedule?.lockedIDs == [target.id])
        library.unlockAll()
        #expect(library.lockedPlacements.isEmpty)
    }

    @Test func `schedules saved before locks still open`() throws {
        let schedule = try generated()
        var object = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder.library.encode(schedule)) as? [String: Any])
        #expect(object["locked"] == nil, "Un horaire sans verrou s’écrit comme avant.")
        object.removeValue(forKey: "locked")
        let decoded = try JSONDecoder.library.decode(Schedule.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(decoded == schedule)
        #expect(decoded.lockedIDs.isEmpty)
    }
}

@Suite struct ScenarioTests {
    private func makeLibrary() throws -> Library {
        Library(dataset: .sample, schedule: try generated(seed: 7), modifiedAt: fixedDate)
    }

    @Test func `a new library has one active scenario`() {
        let library = Library(modifiedAt: fixedDate)
        #expect(library.scenarios.count == 1)
        #expect(library.activeScenario.name == Library.scenarioName(at: 0))
        #expect(library.activeScenarioID == Scenario.primaryID)
        #expect(library == Library(modifiedAt: fixedDate))
    }

    @Test func `scenarios round-trip through JSON`() throws {
        var library = try makeLibrary()
        let first = try #require(library.schedule?.placements.first)
        library.setLocked(true, placementID: first.id)
        let copy = try library.duplicateScenario(now: fixedDate)
        #expect(copy.name == Library.scenarioName(at: 1))
        #expect(library.activeScenarioID == copy.id)
        var other = try generated(seed: 99)
        other.generatedAt = fixedDate
        library.schedule = other
        try library.renameScenario(copy.id, to: "  Option du soir  ")
        #expect(library.activeScenario.name == "Option du soir")

        let data = try library.encoded()
        let decoded = try Library.decode(data)
        #expect(decoded == library)
        #expect(decoded.scenarios.map(\.name) == [Library.scenarioName(at: 0), "Option du soir"])
        #expect(decoded.scenarios[0].schedule?.lockedIDs == [first.id])
        #expect(decoded.schedule == other)

        // The active schedule is stored once, under `schedule`, where older
        // versions read it.
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let stored = try #require(object["scenarios"] as? [[String: Any]])
        #expect(stored.count == 2)
        #expect(stored[0]["schedule"] != nil)
        #expect(stored[1]["schedule"] == nil)
        #expect(object["schedule"] != nil)
        #expect(object["activeScenario"] as? String == copy.id)
    }

    @Test func `an old library opens as one scenario without loss`() throws {
        let current = try makeLibrary()
        var object = try #require(JSONSerialization.jsonObject(with: current.encoded()) as? [String: Any])
        object.removeValue(forKey: "scenarios")
        object.removeValue(forKey: "activeScenario")
        let old = try JSONSerialization.data(withJSONObject: object)

        let opened = try Library.decode(old)
        #expect(opened.scenarios.count == 1)
        #expect(opened.activeScenario.name == Library.scenarioName(at: 0))
        #expect(opened.schedule == current.schedule)
        #expect(opened.dataset == current.dataset)
        #expect(opened == current)
    }

    @Test func `the oldest format, without schedule or agenda, still opens`() throws {
        let old = #"{"dataset":{"courses":[],"teachers":[],"rooms":[],"students":[]},"modifiedAt":"2026-01-01T00:00:00Z"}"#
        let library = try Library.decode(Data(old.utf8))
        #expect(library.schedule == nil)
        #expect(library.scenarios.count == 1)
    }

    @Test func `an unknown active scenario falls back to the first`() throws {
        var library = try makeLibrary()
        try library.duplicateScenario(activate: false, now: fixedDate)
        var object = try #require(JSONSerialization.jsonObject(with: library.encoded()) as? [String: Any])
        object["activeScenario"] = "disparu"
        let decoded = try Library.decode(JSONSerialization.data(withJSONObject: object))
        #expect(decoded.activeScenarioID == Scenario.primaryID)
        #expect(decoded.schedule == library.schedule)
    }

    @Test func `the number of scenarios is limited`() throws {
        var library = try makeLibrary()
        for _ in 1..<Library.maximumScenarios {
            try library.duplicateScenario(now: fixedDate)
        }
        #expect(library.scenarios.count == Library.maximumScenarios)
        #expect(!library.canAddScenario)
        #expect(throws: ScenarioError.limitReached) { try library.duplicateScenario() }
        #expect(library.scenarios.count == Library.maximumScenarios)
        #expect(Set(library.scenarios.map(\.name)).count == Library.maximumScenarios)
    }

    @Test func `names are trimmed, required and unique`() throws {
        var library = try makeLibrary()
        let copy = try library.duplicateScenario(now: fixedDate)
        #expect(throws: ScenarioError.emptyName) { try library.renameScenario(copy.id, to: "   ") }
        #expect(throws: ScenarioError.nameTaken("scénario a")) { try library.renameScenario(copy.id, to: "scénario a") }
        // Renaming to its own name, differently cased, is fine.
        try library.renameScenario(copy.id, to: "SCÉNARIO B")
        #expect(library.scenario(copy.id)?.name == "SCÉNARIO B")
        #expect(library.nextScenarioName == Library.scenarioName(at: 2))
    }

    @Test func `duplicating another scenario names it as a copy`() throws {
        var library = try makeLibrary()
        let copy = try library.duplicateScenario(Scenario.primaryID, activate: false, now: fixedDate)
        #expect(copy.name == Library.scenarioName(at: 1))
        let second = try library.duplicateScenario(copy.id, activate: false, now: fixedDate)
        #expect(second.name.hasPrefix(Library.scenarioName(at: 1)) && second.name != copy.name)
        #expect(library.activeScenarioID == Scenario.primaryID)
        #expect(library.scenario(second.id)?.schedule == library.schedule)
    }

    @Test func `removing the active scenario activates its neighbour`() throws {
        var library = try makeLibrary()
        let b = try library.duplicateScenario(now: fixedDate)
        try library.removeScenario(b.id)
        #expect(library.activeScenarioID == Scenario.primaryID)
        #expect(throws: ScenarioError.lastScenario) { try library.removeScenario(Scenario.primaryID) }
        #expect(throws: ScenarioError.notFound) { try library.activateScenario("disparu") }
    }

    @Test func `the desktop export follows the active scenario`() throws {
        var library = try makeLibrary()
        let b = try library.duplicateScenario(now: fixedDate)
        library.schedule = try generated(seed: 3)
        try library.activateScenario(Scenario.primaryID)
        let exported = try DesktopFormat.read(DesktopFormat.write(library.dataset, schedule: library.schedule))
        #expect(exported.placements == library.scenario(Scenario.primaryID)?.schedule?.placements)
        #expect(exported.placements != library.scenario(b.id)?.schedule?.placements)
    }

    @Test func `the comparison measures every scenario against the active one`() throws {
        var library = try makeLibrary()
        let empty = try library.duplicateScenario(activate: false, now: fixedDate)
        let emptyIndex = try #require(library.scenarios.firstIndex(where: { $0.id == empty.id }))
        library.scenarios[emptyIndex].schedule = nil
        let better = try library.duplicateScenario(activate: false, now: fixedDate)
        let comparison = library.scenarioComparison

        #expect(comparison.scenarios.count == 3)
        #expect(comparison.reference?.isActive == true)
        let reference = try #require(comparison.reference)
        let none = try #require(comparison.scenarios.first { $0.id == empty.id })
        #expect(!none.hasSchedule)
        #expect(ScenarioCriterion.score.value(in: none) == nil)
        #expect(comparison.difference(.score, for: none) == nil)

        let twin = try #require(comparison.scenarios.first { $0.id == better.id })
        #expect(comparison.difference(.gaps, for: twin) == 0)
        #expect(comparison.isBetter(.gaps, for: twin) == nil)
        #expect(reference.conflicts == 0)
        #expect(reference.placedSessions == reference.totalSessions)
        // Identical schedules: nobody is best.
        #expect(comparison.best(.score).isEmpty)
    }

    @Test func `the best value is found in either direction`() {
        func metrics(_ id: String, score: Int, placed: Int) -> ScenarioMetrics {
            ScenarioMetrics(
                id: id, name: id, isActive: id == "A", generatedAt: fixedDate,
                evaluation: Evaluation(gaps: score, weeklyImbalance: 0, dailyImbalance: 0, score: score, priority: .balanced),
                conflicts: 0, problems: 0, placedSessions: placed, totalSessions: 10, lockedSessions: 0)
        }
        let comparison = ScenarioComparison(
            scenarios: [metrics("A", score: 40, placed: 10), metrics("B", score: 30, placed: 9), metrics("C", score: 30, placed: 10)],
            referenceID: "A")
        #expect(comparison.best(.score) == ["B", "C"])
        #expect(comparison.best(.placed) == ["A", "C"])
        #expect(comparison.best(.locked).isEmpty)
        #expect(comparison.difference(.score, for: comparison.scenarios[1]) == -10)
        #expect(comparison.isBetter(.score, for: comparison.scenarios[1]) == true)
        #expect(comparison.isBetter(.placed, for: comparison.scenarios[1]) == false)
    }
}

/// A copy saved by an older version lacks what it did not know about; the
/// newer version puts it back instead of losing it.
@Suite struct OlderVersionMergeTests {
    private let later = fixedDate.addingTimeInterval(3_600)

    /// Two scenarios (the first active, one session locked) and an
    /// assignment.
    private func makeLocal() throws -> Library {
        var library = Library(dataset: .sample, schedule: try generated(seed: 7), modifiedAt: fixedDate)
        let first = try #require(library.schedule?.placements.first)
        library.setLocked(true, placementID: first.id)
        try library.duplicateScenario(named: "Option du soir", activate: false, now: fixedDate)
        try library.saveAssignment(Assignment(title: "Rapport de labo", due: later))
        return library
    }

    /// `library` saved by a version that knew none of `keys`, and wrote no
    /// locks if it did not know scenarios.
    private func saved(_ library: Library, without keys: [String]) throws -> Library {
        var object = try #require(JSONSerialization.jsonObject(with: library.encoded()) as? [String: Any])
        for key in keys { object.removeValue(forKey: key) }
        if keys.contains("scenarios"), var schedule = object["schedule"] as? [String: Any] {
            schedule.removeValue(forKey: "locked")
            object["schedule"] = schedule
        }
        return try Library.decode(JSONSerialization.data(withJSONObject: object))
    }

    private let oldest = ["scenarios", "activeScenario", "assignments"]

    @Test func `absent fields are told apart from empty ones`() throws {
        var current = try makeLocal()
        current.removeAssignments(Set(current.assignments.map(\.id)))
        let decoded = try Library.decode(current.encoded())
        #expect(!decoded.isFromOlderVersion)

        let old = try saved(current, without: oldest)
        #expect(old.decodedWithoutScenarios)
        #expect(old.decodedWithoutAssignments)
        // Bookkeeping only: the contents decide equality.
        var plain = old
        plain.forgetOlderFormat()
        #expect(!plain.isFromOlderVersion)
        #expect(plain == old)

        let noAssignments = try saved(current, without: ["assignments"])
        #expect(!noAssignments.decodedWithoutScenarios)
        #expect(noAssignments.decodedWithoutAssignments)
    }

    @Test func `the oldest copy keeps the other scenarios and the assignments`() throws {
        let local = try makeLocal()
        let secondary = try #require(local.scenarios.last)
        var edited = local
        edited.schedule = try generated(seed: 99)
        edited.modifiedAt = later
        let remote = try saved(edited, without: oldest)
        #expect(remote.scenarios.count == 1)
        #expect(remote.assignments.isEmpty)

        let merged = local.merging(olderFormatCopy: remote)
        #expect(!merged.isFromOlderVersion)
        #expect(merged.scenarios.map(\.id) == local.scenarios.map(\.id))
        #expect(merged.scenarios.map(\.name) == [Library.scenarioName(at: 0), "Option du soir"])
        #expect(merged.activeScenarioID == local.activeScenarioID)
        #expect(merged.schedule?.placements == edited.schedule?.placements)
        #expect(merged.scenario(secondary.id)?.schedule == secondary.schedule)
        #expect(merged.assignments == local.assignments)
        #expect(merged.dataset == remote.dataset)
        #expect(merged.modifiedAt == later)

        // Saved again, everything is there for the next device.
        let reopened = try Library.decode(merged.encoded())
        #expect(reopened == merged)
        #expect(!reopened.isFromOlderVersion)
    }

    @Test func `the copy's schedule goes to the scenario that was active`() throws {
        var local = try makeLocal()
        let secondary = try #require(local.scenarios.last)
        try local.activateScenario(secondary.id)
        let primary = local.scenario(Scenario.primaryID)
        var edited = local
        edited.schedule = nil
        edited.modifiedAt = later
        let merged = local.merging(olderFormatCopy: try saved(edited, without: oldest))
        #expect(merged.activeScenarioID == secondary.id)
        #expect(merged.schedule == nil)
        #expect(merged.scenario(Scenario.primaryID) == primary)
    }

    @Test func `locks stay only on sessions still in place`() throws {
        var local = Library(dataset: .sample, schedule: try generated(seed: 7), modifiedAt: fixedDate)
        let placements = try #require(local.schedule?.placements)
        try #require(placements.count >= 3)
        let kept = placements[0], moved = placements[1], removed = placements[2]
        for placement in [kept, moved, removed] {
            local.setLocked(true, placementID: placement.id)
        }

        var edited = local
        var schedule = try #require(edited.schedule)
        schedule.placements[1].day = (moved.day + 1) % Week.days.count
        schedule.placements.remove(at: 2)
        schedule.lockedIDs = []
        edited.schedule = schedule
        edited.modifiedAt = later

        let merged = local.merging(olderFormatCopy: try saved(edited, without: oldest))
        #expect(merged.schedule?.lockedIDs == [kept.id])
        #expect(merged.schedule?.placements == schedule.placements)
    }

    @Test func `a copy that knew scenarios keeps its own and its locks`() throws {
        var local = try makeLocal()
        var edited = local
        let secondary = try #require(edited.scenarios.last)
        try edited.renameScenario(secondary.id, to: "Option du matin")
        edited.unlockAll()
        edited.modifiedAt = later
        let remote = try saved(edited, without: ["assignments"])
        // An assignment added here meanwhile is not lost either.
        try local.saveAssignment(Assignment(title: "Lecture", kind: .reading, due: later))

        let merged = local.merging(olderFormatCopy: remote)
        #expect(merged.scenarios.map(\.name) == [Library.scenarioName(at: 0), "Option du matin"])
        #expect(merged.lockedPlacements.isEmpty)
        #expect(merged.assignments == local.assignments)
    }

    @Test func `a copy in the current format is taken as it is`() throws {
        let local = try makeLocal()
        var edited = local
        edited.removeAssignments(Set(edited.assignments.map(\.id)))
        try edited.removeScenario(try #require(edited.scenarios.last).id)
        edited.modifiedAt = later
        let remote = try Library.decode(edited.encoded())

        let merged = local.merging(olderFormatCopy: remote)
        #expect(merged == remote)
        // Deleted there on purpose: stays deleted.
        #expect(merged.assignments.isEmpty)
        #expect(merged.scenarios.count == 1)
    }

    @Test func `a local file from an older version keeps its changes and what it lacked`() throws {
        // On iCloud: the full library. On this device, saved later by an
        // older version: a new schedule, nothing else.
        let cloud = try makeLocal()
        var edited = cloud
        edited.schedule = try generated(seed: 99)
        edited.modifiedAt = later
        let file = try saved(edited, without: oldest)

        let merged = cloud.merging(olderFormatCopy: file)
        #expect(merged.schedule?.placements == edited.schedule?.placements)
        #expect(merged.scenarios.count == 2)
        #expect(merged.assignments == cloud.assignments)
        #expect(merged.modifiedAt == later)
    }
}
