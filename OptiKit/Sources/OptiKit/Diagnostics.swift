import Foundation

/// Explains, in plain words, why no schedule can be found.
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
            let needed = Week.hours(required)
            let free = Week.hours(available.count)
            let range = describeRange(available)
            let missing = Week.hours(required - available.count)
            messages.append(String(
                localized: "\(subject) : \(needed) de cours par semaine, mais seulement \(free) où enseignant et local sont libres en même temps (\(range)). Il manque au moins \(missing).",
                bundle: .module,
                comment: "Diagnostic de capacité. 1 : « Élève X » ou « Groupe X »; 2, 3, 5 : durées; 4 : plage horaire"))
        }

        for student in dataset.students {
            compare(String(localized: "Élève \(student.id)", bundle: .module), student.courseIDs.sorted())
        }

        var coursesByGroup: [String: [String]] = [:]
        for course in dataset.courses {
            for group in Set(course.groups) {
                coursesByGroup[group, default: []].append(course.id)
            }
        }
        for (group, courseIDs) in coursesByGroup.sorted(by: { $0.key < $1.key }) where courseIDs.count > 1 {
            compare(String(localized: "Groupe \(group)", bundle: .module), courseIDs)
        }

        for teacher in dataset.teachers {
            let required = dataset.courses
                .filter { $0.teacherID == teacher.id }
                .reduce(0) { $0 + $1.weeklySlots }
            if required > teacher.availability.count {
                let needed = Week.hours(required)
                let free = Week.hours(teacher.availability.count)
                messages.append(String(
                    localized: "Enseignant \(teacher.id) : \(needed) à donner, mais \(free) de disponibilités.",
                    bundle: .module))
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
                let kindName = kind.label.lowercased()
                let needed = Week.hours(required)
                let free = Week.hours(available)
                messages.append(String(
                    localized: "Locaux de type \(kindName) : \(needed) demandées, \(free) disponibles au total.",
                    bundle: .module))
            }
        }

        if !messages.isEmpty {
            messages.append(String(
                localized: "Aucun horaire ne peut exister avec ces données : élargissez les disponibilités des enseignants ou des locaux, puis relancez la génération.",
                bundle: .module))
        }
        return messages
    }

    /// Courses that cannot be placed even alone, then the resources that
    /// pairs of courses compete for.
    public static func explainFailure(of dataset: Dataset) -> [String] {
        if dataset.courses.isEmpty {
            return [String(localized: "Ajoutez au moins un cours avant de générer un horaire.", bundle: .module)]
        }
        if dataset.teachers.isEmpty || dataset.rooms.isEmpty {
            return [String(localized: "Ajoutez au moins un enseignant et un local compatibles.", bundle: .module)]
        }

        var messages: [String] = []
        var blocked = false

        for course in dataset.courses {
            guard let teacher = dataset.teacher(course.teacherID) else {
                messages.append(String(localized: "\(course.id) : enseignant « \(course.teacherID) » introuvable.", bundle: .module))
                blocked = true
                continue
            }
            let stuck = course.sessions.indices.filter { index in
                !hasOption(course.sessions[index], of: course, teacher: teacher, rooms: dataset.rooms)
            }
            if !stuck.isEmpty {
                let numbers = stuck.map { String($0 + 1) }.joined(separator: ", ")
                messages.append(String(
                    localized: "\(course.id) : aucune option de placement pour la ou les séances \(numbers); aucun local compatible ou des disponibilités incompatibles. Vérifiez les types de local, capacités et durées.",
                    bundle: .module,
                    comment: "1 : code du cours; 2 : numéros de séances séparés par des virgules"))
                blocked = true
            }
        }
        if blocked { return messages }

        let shared = sharedResources(in: dataset)
        let capacity = capacity(of: dataset)
        if capacity.isEmpty {
            messages.append(String(
                localized: "Chaque cours possède au moins un placement individuel, mais aucune combinaison complète n’a été trouvée. Vérifiez les conflits entre ressources partagées et les disponibilités communes.",
                bundle: .module))
        } else {
            messages += capacity
        }
        messages += shared.prefix(capacity.isEmpty ? 10 : 3)
        return messages
    }

    static func describeRange(_ mask: WeekMask) -> String {
        guard let bounds = mask.slotBounds else { return String(localized: "aucune plage", bundle: .module) }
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
                    reasons.append(String(localized: "enseignant", bundle: .module, comment: "Ressource partagée par deux cours"))
                }
                let groups = Set(a.groups).intersection(b.groups)
                if !groups.isEmpty {
                    let list = groups.sorted().joined(separator: ", ")
                    reasons.append(String(localized: "groupes \(list)", bundle: .module, comment: "Ressource partagée par deux cours"))
                }
                let students = participants[a.id, default: []].intersection(participants[b.id, default: []])
                if !students.isEmpty {
                    reasons.append(String(localized: "\(students.count) élève(s)", bundle: .module, comment: "Ressource partagée par deux cours"))
                }
                let rooms = compatibleRooms(a).intersection(compatibleRooms(b))
                if !rooms.isEmpty {
                    let list = rooms.sorted().joined(separator: ", ")
                    reasons.append(String(localized: "locaux \(list)", bundle: .module, comment: "Ressource partagée par deux cours"))
                }
                if !reasons.isEmpty {
                    let shared = reasons.joined(separator: ", ")
                    lines.append(String(localized: "\(a.id) / \(b.id) partagent : \(shared).", bundle: .module))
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
