import Foundation

public struct EditError: LocalizedError, Hashable, Sendable {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }

    public var errorDescription: String? { message }
}

/// Adding, editing and removing records, with the same rules as the desktop
/// app. Identifiers are keys referenced elsewhere (a course names its
/// teacher, a student names courses), so they cannot change once created.
extension Dataset {
    public static let maximumSessionMinutes = Week.slotsPerDay * Week.minutesPerSlot

    public mutating func save(_ course: Course, isNew: Bool) throws(EditError) {
        var course = course
        course.id = course.id.trimmed
        course.name = course.name.trimmed
        course.groups = course.groups.map(\.trimmed).filter { !$0.isEmpty }.uniqued()

        try checkIdentity(course.id, name: course.name, isNew: isNew, existing: courses.map(\.id), kind: "Ce cours")
        guard teacher(course.teacherID) != nil else {
            throw EditError("Choisissez un enseignant existant.")
        }
        guard !course.groups.isEmpty else {
            throw EditError("Indiquez au moins un groupe.")
        }
        guard !course.sessions.isEmpty else {
            throw EditError("Ajoutez au moins une séance.")
        }
        let limit = Self.maximumSessionMinutes
        guard course.sessions.allSatisfy({ (30...limit).contains($0.minutes) && $0.minutes.isMultiple(of: 30) }) else {
            throw EditError("Chaque durée doit être un multiple de 30 minutes entre 30 et \(limit) minutes.")
        }
        guard course.minimumCapacity > 0 else {
            throw EditError("La capacité minimale doit être positive.")
        }

        if !isNew {
            let orphaned = students.filter { student in
                student.enrollments.contains { $0.courseID == course.id && !course.groups.contains($0.group) }
            }
            if !orphaned.isEmpty {
                throw EditError(
                    "Des élèves sont inscrits à un groupe retiré (\(orphaned.map(\.id).joined(separator: ", "))). "
                        + "Modifiez d’abord leurs inscriptions.")
            }
        }
        Self.upsert(course, in: &courses)
    }

    public mutating func save(_ teacher: Teacher, isNew: Bool) throws(EditError) {
        var teacher = teacher
        teacher.id = teacher.id.trimmed
        teacher.name = teacher.name.trimmed
        try checkIdentity(teacher.id, name: teacher.name, isNew: isNew, existing: teachers.map(\.id), kind: "Cet enseignant")
        Self.upsert(teacher, in: &teachers)
    }

    public mutating func save(_ room: Room, isNew: Bool) throws(EditError) {
        var room = room
        room.id = room.id.trimmed
        room.name = room.name.trimmed
        try checkIdentity(room.id, name: room.name, isNew: isNew, existing: rooms.map(\.id), kind: "Ce local")
        guard room.capacity > 0 else {
            throw EditError("La capacité doit être un entier positif.")
        }
        Self.upsert(room, in: &rooms)
    }

    public mutating func save(_ student: Student, isNew: Bool) throws(EditError) {
        var student = student
        student.id = student.id.trimmed
        student.name = student.name.trimmed
        try checkIdentity(student.id, name: student.name, isNew: isNew, existing: students.map(\.id), kind: "Cet élève")
        guard !courses.isEmpty else {
            throw EditError("Ajoutez des cours avant d’inscrire un élève.")
        }
        guard !student.enrollments.isEmpty else {
            throw EditError("Inscrivez l’élève à au moins un cours.")
        }
        if let problem = enrollmentProblems(student.enrollments).first {
            throw EditError(problem)
        }
        Self.upsert(student, in: &students)
    }

    public func enrollmentProblems(_ enrollments: [Enrollment]) -> [String] {
        var problems: [String] = []
        var seen = Set<String>()
        for enrollment in enrollments {
            guard let course = self.course(enrollment.courseID) else {
                problems.append("Cours inconnu : \(enrollment.courseID).")
                continue
            }
            guard course.groups.contains(enrollment.group) else {
                problems.append("Le groupe \(enrollment.group) n’existe pas dans \(course.id).")
                continue
            }
            guard seen.insert(course.id).inserted else {
                problems.append("Un élève ne peut être inscrit qu’à un seul groupe de \(course.id).")
                continue
            }
        }
        return problems
    }

    /// Courses that still name this teacher.
    public func coursesTaught(by teacherID: String) -> [Course] {
        courses.filter { $0.teacherID == teacherID }
    }

    public func studentsEnrolled(in courseID: String) -> [Student] {
        students.filter { $0.courseIDs.contains(courseID) }
    }

    public mutating func removeTeacher(_ id: String) throws(EditError) {
        let taught = coursesTaught(by: id)
        guard taught.isEmpty else {
            throw EditError(
                "Impossible de supprimer « \(id) » : cet enseignant donne encore "
                    + taught.map(\.id).joined(separator: ", ")
                    + ". Réassignez ces cours à un autre enseignant d’abord.")
        }
        teachers.removeAll { $0.id == id }
    }

    /// Removes the course and every enrollment in it; returns how many
    /// students lost an enrollment.
    @discardableResult
    public mutating func removeCourse(_ id: String) -> Int {
        courses.removeAll { $0.id == id }
        var affected = 0
        for index in students.indices {
            let before = students[index].enrollments.count
            students[index].enrollments.removeAll { $0.courseID == id }
            if students[index].enrollments.count != before { affected += 1 }
        }
        return affected
    }

    public mutating func removeRoom(_ id: String) {
        rooms.removeAll { $0.id == id }
    }

    public mutating func removeStudent(_ id: String) {
        students.removeAll { $0.id == id }
    }

    private func checkIdentity(_ id: String, name: String, isNew: Bool, existing: [String], kind: String) throws(EditError) {
        guard !id.isEmpty else {
            throw EditError("L’identifiant ne peut pas être vide.")
        }
        if isNew, existing.contains(id) {
            throw EditError("\(kind) existe déjà.")
        }
        if !isNew, !existing.contains(id) {
            throw EditError("« \(id) » est introuvable.")
        }
        guard !name.isEmpty else {
            throw EditError("Le nom ne peut pas être vide.")
        }
    }

    private static func upsert<Record: Identifiable>(_ record: Record, in records: inout [Record]) where Record.ID == String {
        if let index = records.firstIndex(where: { $0.id == record.id }) {
            records[index] = record
        } else {
            records.append(record)
        }
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
