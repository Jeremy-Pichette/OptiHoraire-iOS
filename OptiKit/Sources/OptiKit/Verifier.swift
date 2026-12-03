import Foundation

/// Re-checks a schedule against the current data. A schedule generated
/// earlier can go stale when a course, a room or an availability changes.
public enum Verifier {
    /// Every problem found, or an empty array when the schedule is valid.
    public static func problems(in placements: [Placement], for dataset: Dataset) -> [String] {
        var problems: [String] = []
        let participants = dataset.participants

        for student in dataset.students {
            for enrollment in student.enrollments where dataset.course(enrollment.courseID) == nil {
                problems.append("Élève \(student.id) inscrit à un cours inconnu : \(enrollment.courseID).")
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
                problems.append("Cours inconnu : \(placement.courseID).")
                continue
            }
            guard let room = dataset.room(placement.roomID) else {
                problems.append("Local inconnu : \(placement.roomID).")
                continue
            }
            guard course.sessions.indices.contains(placement.session - 1),
                  placedSessions[course.id, default: []].insert(placement.session).inserted
            else {
                problems.append("Numéro de séance invalide ou dupliqué pour \(course.id).")
                continue
            }
            guard let teacher = dataset.teacher(course.teacherID) else {
                problems.append("Enseignant inconnu pour le cours \(course.id).")
                continue
            }
            let session = course.sessions[placement.session - 1]
            guard Week.days.contains(placement.day),
                  placement.start >= 0,
                  session.slots > 0,
                  placement.start + session.slots <= Week.slotsPerDay
            else {
                problems.append("Horaire ou durée invalide pour \(course.id).")
                continue
            }
            let span = WeekMask.span(day: placement.day, start: placement.start, length: session.slots)

            if room.kind != session.roomKind {
                problems.append("Type de local incompatible pour \(course.id).")
            }
            if room.capacity < course.minimumCapacity {
                problems.append("Capacité insuffisante pour \(course.id).")
            }
            if !teacher.availability.contains(span) {
                problems.append("Enseignant indisponible pour \(course.id).")
            }
            if !room.availability.contains(span) {
                problems.append("Local indisponible pour \(course.id).")
            }
            checked.append(Checked(placement: placement, course: course, span: span))
        }

        for course in dataset.courses {
            let placed = placedSessions[course.id, default: []]
            let missing = course.sessions.indices.map { $0 + 1 }.filter { !placed.contains($0) }
            if !missing.isEmpty {
                problems.append(
                    "Séance(s) manquante(s) pour \(course.id) : \(missing.map(String.init).joined(separator: ", ")).")
            }
        }

        for (index, a) in checked.enumerated() {
            for b in checked[(index + 1)...] where a.span.intersects(b.span) {
                let pair = "\(a.course.id) et \(b.course.id)"
                if a.course.teacherID == b.course.teacherID {
                    problems.append("Conflit d’enseignant : \(pair).")
                }
                if !Set(a.course.groups).isDisjoint(with: b.course.groups) {
                    problems.append("Conflit de groupe : \(pair).")
                }
                let students = participants[a.course.id, default: []].intersection(participants[b.course.id, default: []])
                if !students.isEmpty, a.course.id != b.course.id {
                    problems.append("Conflit d’élève : \(pair) (élève(s) \(students.sorted().joined(separator: ", "))).")
                }
                if a.placement.roomID == b.placement.roomID {
                    problems.append("Conflit de local : \(pair).")
                }
            }
        }
        return problems
    }
}
