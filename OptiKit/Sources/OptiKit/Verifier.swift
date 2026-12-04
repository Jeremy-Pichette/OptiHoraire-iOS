import Foundation

/// Re-checks a schedule against the current data. A schedule generated
/// earlier can go stale when a course, a room or an availability changes.
public enum Verifier {
    /// Every problem found, or an empty array when the schedule is valid.
    public static func problems(in placements: [Placement], for dataset: Dataset) -> [String] {
        issues(in: placements, for: dataset).map(\.message)
    }

    /// One problem, and whether it is a clash between two placements
    /// (counted apart in the scenario comparison, whatever the language).
    struct Issue {
        var message: String
        var isConflict = false
    }

    static func issues(in placements: [Placement], for dataset: Dataset) -> [Issue] {
        var problems: [Issue] = []
        let participants = dataset.participants

        for student in dataset.students {
            for enrollment in student.enrollments where dataset.course(enrollment.courseID) == nil {
                problems.append(Issue(message: String(localized: "Élève \(student.id) inscrit à un cours inconnu : \(enrollment.courseID).", bundle: .module)))
            }
        }

        struct Checked {
            var placement: Placement
            var course: Course
            var span: WeekMask
        }
        var checked: [Checked] = []
        var placedSessions: [String: Set<Int>] = [:]

        for placement in placements {
            guard let course = dataset.course(placement.courseID) else {
                problems.append(Issue(message: String(localized: "Cours inconnu : \(placement.courseID).", bundle: .module)))
                continue
            }
            guard let room = dataset.room(placement.roomID) else {
                problems.append(Issue(message: String(localized: "Local inconnu : \(placement.roomID).", bundle: .module)))
                continue
            }
            guard course.sessions.indices.contains(placement.session - 1),
                  placedSessions[course.id, default: []].insert(placement.session).inserted
            else {
                problems.append(Issue(message: String(localized: "Numéro de séance invalide ou dupliqué pour \(course.id).", bundle: .module)))
                continue
            }
            guard let teacher = dataset.teacher(course.teacherID) else {
                problems.append(Issue(message: String(localized: "Enseignant inconnu pour le cours \(course.id).", bundle: .module)))
                continue
            }
            let session = course.sessions[placement.session - 1]
            guard Week.days.contains(placement.day),
                  placement.start >= 0,
                  session.slots > 0,
                  placement.start + session.slots <= Week.slotsPerDay
            else {
                problems.append(Issue(message: String(localized: "Horaire ou durée invalide pour \(course.id).", bundle: .module)))
                continue
            }
            let span = WeekMask.span(day: placement.day, start: placement.start, length: session.slots)

            if room.kind != session.roomKind {
                problems.append(Issue(message: String(localized: "Type de local incompatible pour \(course.id).", bundle: .module)))
            }
            if room.capacity < course.minimumCapacity {
                problems.append(Issue(message: String(localized: "Capacité insuffisante pour \(course.id).", bundle: .module)))
            }
            if !teacher.availability.contains(span) {
                problems.append(Issue(message: String(localized: "Enseignant indisponible pour \(course.id).", bundle: .module)))
            }
            if !room.availability.contains(span) {
                problems.append(Issue(message: String(localized: "Local indisponible pour \(course.id).", bundle: .module)))
            }
            checked.append(Checked(placement: placement, course: course, span: span))
        }

        for course in dataset.courses {
            let placed = placedSessions[course.id, default: []]
            let missing = course.sessions.indices.map { $0 + 1 }.filter { !placed.contains($0) }
            if !missing.isEmpty {
                let list = missing.map(String.init).joined(separator: ", ")
                problems.append(Issue(message: String(
                    localized: "Séance(s) manquante(s) pour \(course.id) : \(list).", bundle: .module)))
            }
        }

        for (index, a) in checked.enumerated() {
            for b in checked[(index + 1)...] where a.span.intersects(b.span) {
                let pair = String(localized: "\(a.course.id) et \(b.course.id)", bundle: .module, comment: "Deux codes de cours en conflit")
                if a.course.teacherID == b.course.teacherID {
                    problems.append(Issue(message: String(localized: "Conflit d’enseignant : \(pair).", bundle: .module), isConflict: true))
                }
                if !Set(a.course.groups).isDisjoint(with: b.course.groups) {
                    problems.append(Issue(message: String(localized: "Conflit de groupe : \(pair).", bundle: .module), isConflict: true))
                }
                let students = participants[a.course.id, default: []].intersection(participants[b.course.id, default: []])
                if !students.isEmpty, a.course.id != b.course.id {
                    let list = students.sorted().joined(separator: ", ")
                    problems.append(Issue(
                        message: String(localized: "Conflit d’élève : \(pair) (élève(s) \(list)).", bundle: .module),
                        isConflict: true))
                }
                if a.placement.roomID == b.placement.roomID {
                    problems.append(Issue(message: String(localized: "Conflit de local : \(pair).", bundle: .module), isConflict: true))
                }
            }
        }
        return problems
    }
}
