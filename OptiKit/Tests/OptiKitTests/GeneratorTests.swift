import Foundation
import Testing
@testable import OptiKit

@Suite struct WeekMaskTests {
    @Test func `spans cover exactly the requested slots`() {
        let span = WeekMask.span(day: 2, start: 4, length: 3)
        #expect(span.count == 3)
        #expect(span[2, 4] && span[2, 6])
        #expect(!span[2, 3] && !span[2, 7] && !span[1, 4])
    }

    @Test func `half-open intervals do not overlap`() {
        let first = WeekMask.span(day: 0, start: 0, length: 2)
        let second = WeekMask.span(day: 0, start: 2, length: 2)
        #expect(!first.intersects(second))
    }

    @Test func `gaps count idle slots between classes on the same day`() {
        let mask = WeekMask.span(day: 1, start: 0, length: 2)
            .union(.span(day: 1, start: 5, length: 1))
            .union(.span(day: 3, start: 10, length: 4))
        #expect(mask.gaps == 3)
    }

    @Test func `round-trips through the desktop pair encoding`() throws {
        let mask = WeekMask.everyDay(slots: 2..<6)
        let data = try JSONEncoder().encode(mask)
        #expect(try JSONDecoder().decode(WeekMask.self, from: data) == mask)
    }
}

@Suite struct GeneratorTests {
    private func schedule(_ dataset: Dataset, seed: UInt64 = 42) throws -> Schedule {
        let outcome = Generator.run(dataset, options: GenerationOptions(schedulesToCompare: 20, seed: seed))
        guard case .scheduled(let schedule) = outcome else {
            Issue.record("Aucun horaire : \(outcome)")
            throw CancellationError()
        }
        return schedule
    }

    @Test func `the sample college gets a complete, valid schedule`() throws {
        let dataset = Dataset.sample
        let result = try schedule(dataset)
        let expected = dataset.courses.reduce(0) { $0 + $1.sessions.count }
        #expect(result.placements.count == expected)
        #expect(Verifier.problems(in: result.placements, for: dataset).isEmpty)
    }

    @Test func `the English sample college gets a complete, valid schedule`() throws {
        let dataset = Dataset.englishSample
        let result = try schedule(dataset, seed: 2026)
        let expected = dataset.courses.reduce(0) { $0 + $1.sessions.count }
        #expect(result.placements.count == expected)
        #expect(Verifier.problems(in: result.placements, for: dataset).isEmpty)
    }

    @Test func `the sample follows the language, French by default`() {
        #expect(Dataset.localizedSample(languageCode: "en-US") == Dataset.englishSample)
        #expect(Dataset.localizedSample(languageCode: "en") == Dataset.englishSample)
        #expect(Dataset.localizedSample(languageCode: "fr-CA") == Dataset.sample)
        #expect(Dataset.localizedSample(languageCode: nil) == Dataset.sample)
    }

    @Test func `a fixed seed reproduces the same schedule`() throws {
        let first = try schedule(.sample, seed: 7)
        let second = try schedule(.sample, seed: 7)
        #expect(first.placements == second.placements)
    }

    @Test func `the stored evaluation matches a fresh one`() throws {
        let dataset = Dataset.sample
        let result = try schedule(dataset)
        let fresh = Evaluator.evaluate(result.placements, in: dataset, priority: result.evaluation.priority)
        #expect(fresh == result.evaluation)
    }

    @Test func `students never sit two classes at once`() throws {
        let dataset = Dataset.sample
        let result = try schedule(dataset)
        for student in dataset.students {
            var busy = WeekMask.empty
            for placement in result.placements where student.courseIDs.contains(placement.courseID) {
                let length = dataset.course(placement.courseID)!.sessions[placement.session - 1].slots
                let span = WeekMask.span(day: placement.day, start: placement.start, length: length)
                #expect(!busy.intersects(span), "\(student.name) a deux cours en même temps")
                busy.formUnion(span)
            }
        }
    }

    @Test func `an impossible load is explained without searching`() {
        var dataset = Dataset.sample
        dataset.teachers[0].availability = .span(day: 0, start: 0, length: 2)
        guard case .failed(let reasons, let statistics) = Generator.run(dataset) else {
            Issue.record("Un horaire n’aurait pas dû être trouvé.")
            return
        }
        #expect(statistics == nil)
        #expect(reasons.contains { $0.contains("E-DUP") || $0.contains("FRA-0001") })
    }

    @Test func `an empty dataset asks for a course first`() {
        guard case .failed(let reasons, _) = Generator.run(Dataset()) else {
            Issue.record("Un horaire vide n’aurait pas dû être produit.")
            return
        }
        // Compared through the catalog, so the test passes in any language.
        #expect(reasons == [String(localized: "Ajoutez au moins un cours avant la génération.", bundle: OptiKitResources.bundle)])
    }
}

@Suite struct EditingTests {
    @Test func `a teacher who still teaches cannot be removed`() {
        var dataset = Dataset.sample
        #expect(throws: EditError.self) { try dataset.removeTeacher("E-DUP") }
        #expect(dataset.teacher("E-DUP") != nil)
    }

    @Test func `removing a course drops its enrollments`() {
        var dataset = Dataset.sample
        let affected = dataset.removeCourse("FRA-0001")
        #expect(affected == 2)
        #expect(dataset.students.allSatisfy { !$0.courseIDs.contains("FRA-0001") })
    }

    @Test func `durations must be multiples of thirty minutes`() {
        var dataset = Dataset.sample
        var course = dataset.courses[0]
        course.id = "NEW-1"
        course.sessions = [Session(minutes: 45, roomKind: .classroom)]
        #expect(throws: EditError.self) { try dataset.save(course, isNew: true) }
    }

    @Test func `a student takes one group per course`() {
        let dataset = Dataset.sample
        let problems = dataset.enrollmentProblems([
            Enrollment(courseID: "FRA-0001", group: "0001"),
            Enrollment(courseID: "FRA-0001", group: "0001"),
        ])
        #expect(problems.count == 1)
    }
}

@Suite struct DesktopFormatTests {
    @Test func `data written for the desktop app reads back identically`() throws {
        let dataset = Dataset.sample
        let outcome = Generator.run(dataset, options: GenerationOptions(schedulesToCompare: 5, seed: 1))
        guard case .scheduled(let schedule) = outcome else {
            Issue.record("Aucun horaire.")
            return
        }
        let data = try DesktopFormat.write(dataset, schedule: schedule)
        let contents = try DesktopFormat.read(data)

        func sorted<T: Identifiable>(_ items: [T]) -> [T] where T.ID == String {
            items.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
        }
        #expect(contents.dataset.courses == sorted(dataset.courses))
        #expect(contents.dataset.teachers == sorted(dataset.teachers))
        #expect(contents.dataset.rooms == sorted(dataset.rooms))
        #expect(contents.dataset.students == sorted(dataset.students))
        #expect(Set(contents.placements ?? []) == Set(schedule.placements))
    }

    @Test func `files from a newer version are refused`() {
        let data = Data(#"{"version_schema": 99, "cours": {}, "enseignants": {}, "locaux": {}}"#.utf8)
        #expect(throws: DesktopFormat.ReadError.self) { try DesktopFormat.read(data) }
    }
}
