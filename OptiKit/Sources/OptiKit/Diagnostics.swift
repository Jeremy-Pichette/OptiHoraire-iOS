import Foundation

/// Explains, in plain French, why no schedule can be found.
public enum Diagnostics {
    /// Necessary conditions checked by simple arithmetic: if a student, a
    /// group, a teacher or a room type needs more hours than it has available,
    /// no schedule exists and there is no point in searching.
    public static func capacity(of dataset: Dataset) -> [String] {
        var messages: [String] = []
        var cache: [PossibleKey: WeekMask] = [:]

        func possible(_ course: Course, _ kind: RoomKind) -> WeekMask {
            let key = PossibleKey(teacher: course.teacherID, kind: kind, capacity: course.minimumCapacity)
            if let cached = cache[key] { return cached }
            let rooms = dataset.rooms
                .filter { $0.kind == kind && $0.capacity >= course.minimumCapacity }
                .reduce(WeekMask.empty) { $0.union($1.availability) }
            let result = (dataset.teacher(course.teacherID)?.availability ?? .empty).intersection(rooms)
            cache[key] = result
            return result
        }

        func compare(_ subject: String, _ courseIDs: [String]) {
            var required = 0
            var available = WeekMask.empty
            for course in courseIDs.compactMap(dataset.course) {
                for session in course.sessions {
                    required += session.slots
                    available.formUnion(possible(course, session.roomKind))
                }
            }
            guard required > available.count else { return }
            messages.append(
                "\(subject) : \(Week.hours(required)) de cours par semaine, mais seulement "
                    + "\(Week.hours(available.count)) où enseignant et local sont libres en même temps "
                    + "(\(describeRange(available))). Il manque au moins \(Week.hours(required - available.count)).")
        }

        for student in dataset.students {
            compare("Élève \(student.id)", student.courseIDs.sorted())
        }

        var coursesByGroup: [String: [String]] = [:]
        for course in dataset.courses {
            for group in Set(course.groups) {
                coursesByGroup[group, default: []].append(course.id)
            }
        }
        for (group, courseIDs) in coursesByGroup.sorted(by: { $0.key < $1.key }) where courseIDs.count > 1 {
            compare("Groupe \(group)", courseIDs)
        }

        for teacher in dataset.teachers {
            let required = dataset.courses
                .filter { $0.teacherID == teacher.id }
                .reduce(0) { $0 + $1.weeklySlots }
            if required > teacher.availability.count {
                messages.append(
                    "Enseignant \(teacher.id) : \(Week.hours(required)) à donner, "
                        + "mais \(Week.hours(teacher.availability.count)) de disponibilités.")
            }
        }

        for kind in RoomKind.allCases {
            let required = dataset.courses
                .flatMap(\.sessions)
                .filter { $0.roomKind == kind }
                .reduce(0) { $0 + $1.slots }
            guard required > 0 else { continue }
            let available = dataset.rooms
                .filter { $0.kind == kind }
                .reduce(0) { $0 + $1.availability.count }
            if required > available {
                messages.append(
                    "Locaux de type \(kind.rawValue) : \(Week.hours(required)) demandées, "
                        + "\(Week.hours(available)) disponibles au total.")
            }
        }

        if !messages.isEmpty {
            messages.append(
                "Aucun horaire ne peut exister avec ces données : élargissez les disponibilités "
                    + "des enseignants ou des locaux, puis relancez la génération.")
        }
        return messages
    }

    /// Courses that cannot be placed even alone, then the resources that
    /// pairs of courses compete for.
    public static func explainFailure(of dataset: Dataset) -> [String] {
        if dataset.courses.isEmpty {
            return ["Ajoutez au moins un cours avant de générer un horaire."]
        }
        if dataset.teachers.isEmpty || dataset.rooms.isEmpty {
            return ["Ajoutez au moins un enseignant et un local compatibles."]
        }

        var messages: [String] = []
        var blocked = false

        for course in dataset.courses {
            guard let teacher = dataset.teacher(course.teacherID) else {
                messages.append("\(course.id) : enseignant « \(course.teacherID) » introuvable.")
                blocked = true
                continue
            }
            let stuck = course.sessions.indices.filter { index in
                !hasOption(course.sessions[index], of: course, teacher: teacher, rooms: dataset.rooms)
            }
            if !stuck.isEmpty {
                let numbers = stuck.map { String($0 + 1) }.joined(separator: ", ")
                messages.append(
                    "\(course.id) : aucune option de placement pour la ou les séances \(numbers); "
                        + "aucun local compatible ou des disponibilités incompatibles. "
                        + "Vérifiez les types de local, capacités et durées.")
                blocked = true
            }
        }
        if blocked { return messages }

        let shared = sharedResources(in: dataset)
        let capacity = capacity(of: dataset)
        if capacity.isEmpty {
            messages.append(
                "Chaque cours possède au moins un placement individuel, mais aucune combinaison "
                    + "complète n’a été trouvée. Vérifiez les conflits entre ressources partagées "
                    + "et les disponibilités communes.")
        } else {
            messages += capacity
        }
        messages += shared.prefix(capacity.isEmpty ? 10 : 3)
        return messages
    }

    static func describeRange(_ mask: WeekMask) -> String {
        guard let bounds = mask.slotBounds else { return "aucune plage" }
        return "\(Week.time(atSlot: bounds.lowerBound))-\(Week.time(atSlot: bounds.upperBound))"
    }

    private static func hasOption(_ session: Session, of course: Course, teacher: Teacher, rooms: [Room]) -> Bool {
        guard session.slots > 0, session.slots <= Week.slotsPerDay else { return false }
        let compatible = rooms.filter { $0.accepts(course, session: session) }
        for day in Week.days {
            for start in 0...(Week.slotsPerDay - session.slots) {
                let span = WeekMask.span(day: day, start: start, length: session.slots)
                if teacher.availability.contains(span), compatible.contains(where: { $0.availability.contains(span) }) {
                    return true
                }
            }
        }
        return false
    }

    private static func sharedResources(in dataset: Dataset) -> [String] {
        let participants = dataset.participants
        let courses = dataset.courses
        var lines: [String] = []

        func compatibleRooms(_ course: Course) -> Set<String> {
            Set(course.sessions.flatMap { session in
                dataset.rooms.filter { $0.accepts(course, session: session) }.map(\.id)
            })
        }

        for (index, a) in courses.enumerated() {
            for b in courses[(index + 1)...] {
                var reasons: [String] = []
                if a.teacherID == b.teacherID {
                    reasons.append("enseignant")
                }
                let groups = Set(a.groups).intersection(b.groups)
                if !groups.isEmpty {
                    reasons.append("groupes " + groups.sorted().joined(separator: ", "))
                }
                let students = participants[a.id, default: []].intersection(participants[b.id, default: []])
                if !students.isEmpty {
                    reasons.append("\(students.count) élève(s)")
                }
                let rooms = compatibleRooms(a).intersection(compatibleRooms(b))
                if !rooms.isEmpty {
                    reasons.append("locaux " + rooms.sorted().joined(separator: ", "))
                }
                if !reasons.isEmpty {
                    lines.append("\(a.id) / \(b.id) partagent : \(reasons.joined(separator: ", ")).")
                }
            }
        }
        return lines
    }

    private struct PossibleKey: Hashable {
        var teacher: String
        var kind: RoomKind
        var capacity: Int
    }
}
