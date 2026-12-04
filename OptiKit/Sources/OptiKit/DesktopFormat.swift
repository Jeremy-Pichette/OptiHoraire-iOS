import Foundation

/// Reads and writes `donnees.json`, the save file of the desktop version
/// (schema 5), so data moves freely between the two.
public enum DesktopFormat {
    public static let schemaVersion = 5

    public struct Contents: Sendable {
        public var dataset: Dataset
        public var placements: [Placement]?
    }

    public enum ReadError: LocalizedError {
        case notAnObject
        case newerVersion(Int)
        case unsupportedVersion(Int)
        case invalid(String)

        public var errorDescription: String? {
            switch self {
            case .notAnObject:
                String(localized: "Le fichier ne contient pas de données OptiHoraire.", bundle: .module)
            case .newerVersion(let version):
                String(localized: "Ce fichier a été créé par une version plus récente d’OptiHoraire (schéma \(version)).", bundle: .module)
            case .unsupportedVersion(let version):
                String(localized: "Ce fichier utilise un ancien format (schéma \(version)). Ouvrez-le une fois dans la version de bureau pour le mettre à jour.", bundle: .module)
            case .invalid(let detail):
                String(localized: "Fichier invalide : \(detail)", bundle: .module)
            }
        }
    }

    // MARK: Reading

    public static func read(_ data: Data) throws -> Contents {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ReadError.notAnObject
        }
        let version = root["version_schema"] as? Int ?? 1
        if version > schemaVersion { throw ReadError.newerVersion(version) }
        if version < 3 { throw ReadError.unsupportedVersion(version) }

        let teachers = try records(root, "enseignants") { id, info in
            try Teacher(id: id, name: string(info, "nom", id), availability: availability(info, id))
        }
        let rooms = try records(root, "locaux") { id, info in
            guard let kind = try RoomKind(rawValue: string(info, "type", id)) else {
                throw ReadError.invalid(String(localized: "type de local inconnu pour \(id).", bundle: .module, comment: "Détail d’une erreur de lecture d’un fichier de bureau; « %@ » est un nom de champ ou un identifiant"))
            }
            return try Room(
                id: id,
                name: string(info, "nom", id),
                kind: kind,
                capacity: int(info, "capacite", id),
                availability: availability(info, id))
        }
        let courses = try records(root, "cours") { id, info in
            try Course(
                id: id,
                name: string(info, "nom", id),
                teacherID: string(info, "enseignant", id),
                groups: info["groupes"] as? [String] ?? [],
                sessions: sessions(info, id),
                minimumCapacity: int(info, "capacite_min", id))
        }
        let students = try records(root, "eleves", required: false) { id, info in
            let enrollments = (info["inscriptions"] as? [[String: Any]] ?? []).compactMap { entry -> Enrollment? in
                guard let course = entry["cours"] as? String, let group = entry["groupe"] as? String else { return nil }
                return Enrollment(courseID: course, group: group)
            }
            return try Student(id: id, name: string(info, "nom", id), enrollments: enrollments)
        }

        var placements: [Placement]?
        if let schedule = root["horaire"] as? [String: Any],
           let entries = schedule["affectations"] as? [[String: Any]] {
            placements = entries.compactMap { entry -> Placement? in
                guard let course = entry["cours"] as? String,
                      let day = entry["jour"] as? Int,
                      let start = (entry["creneau"] ?? entry["periode"]) as? Int,
                      let room = entry["local"] as? String
                else { return nil }
                return Placement(courseID: course, session: entry["seance"] as? Int ?? 1, day: day, start: start, roomID: room)
            }
        }

        return Contents(
            dataset: Dataset(courses: courses, teachers: teachers, rooms: rooms, students: students),
            placements: placements)
    }

    // MARK: Writing

    public static func write(_ dataset: Dataset, schedule: Schedule?) throws -> Data {
        func cells(_ mask: WeekMask) -> [[Int]] { mask.cells.map { [$0.day, $0.slot] } }

        var courses: [String: Any] = [:]
        for course in dataset.courses {
            let first = course.sessions.first
            courses[course.id] = [
                "nom": course.name,
                "enseignant": course.teacherID,
                "groupes": course.groups,
                "durees_seances_minutes": course.sessions.map(\.minutes),
                "duree_minutes": first?.minutes ?? 0,
                "seances_par_semaine": course.sessions.count,
                "types_locaux_seances": course.sessions.map(\.roomKind.rawValue),
                "type_local": (first?.roomKind ?? .classroom).rawValue,
                "capacite_min": course.minimumCapacity,
            ] as [String: Any]
        }
        var teachers: [String: Any] = [:]
        for teacher in dataset.teachers {
            teachers[teacher.id] = ["nom": teacher.name, "disponibilites": cells(teacher.availability)] as [String: Any]
        }
        var rooms: [String: Any] = [:]
        for room in dataset.rooms {
            rooms[room.id] = [
                "nom": room.name,
                "type": room.kind.rawValue,
                "capacite": room.capacity,
                "disponibilites": cells(room.availability),
            ] as [String: Any]
        }
        var students: [String: Any] = [:]
        for student in dataset.students {
            let enrollments: [[String: String]] = student.enrollments.map { ["cours": $0.courseID, "groupe": $0.group] }
            students[student.id] = ["nom": student.name, "inscriptions": enrollments] as [String: Any]
        }

        var root: [String: Any] = [
            "version_schema": schemaVersion,
            "cours": courses,
            "enseignants": teachers,
            "locaux": rooms,
            "eleves": students,
            "horaire": NSNull(),
        ]

        if let schedule {
            let entries: [[String: Any]] = schedule.placements.map { placement in
                [
                    "cours": placement.courseID,
                    "jour": placement.day,
                    "creneau": placement.start,
                    "local": placement.roomID,
                    "seance": placement.session,
                ] as [String: Any]
            }
            // The desktop app also reads the 2D grid (day × slot → placements).
            var grid = Array(repeating: Array(repeating: [[String: Any]](), count: Week.slotsPerDay), count: Week.dayCount)
            for (placement, entry) in zip(schedule.placements, entries) {
                let length = dataset.course(placement.courseID)?.sessions[safe: placement.session - 1]?.slots ?? 0
                for slot in placement.start ..< min(placement.start + length, Week.slotsPerDay) {
                    grid[placement.day][slot].append(entry)
                }
            }
            let stats = schedule.statistics
            let evaluation = schedule.evaluation
            root["horaire"] = [
                "grille": grid,
                "affectations": entries,
                "evaluation": [
                    "trous_libres": evaluation.gaps,
                    "desequilibre_hebdomadaire": evaluation.weeklyImbalance,
                    "desequilibre_global": evaluation.dailyImbalance,
                    "score": evaluation.score,
                    "priorite": evaluation.priority.rawValue,
                    "horaires_compares": stats.schedulesCompared,
                    "placements_examines": stats.placementsExamined,
                    "placements_refuses": stats.placementsRejected,
                    "limite_horaires_atteinte": stats.hitScheduleLimit,
                    "limite_recherche_atteinte": stats.hitSearchLimit,
                    "recherche_exhaustive": stats.isExhaustive,
                    "graine": schedule.seed,
                ] as [String: Any],
            ] as [String: Any]
        }

        return try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
    }

    // MARK: Helpers

    /// JSON objects lose their key order, so records come back sorted by
    /// identifier, the way a person would list them.
    private static func records<Record>(
        _ root: [String: Any],
        _ key: String,
        required: Bool = true,
        _ make: (String, [String: Any]) throws -> Record
    ) throws -> [Record] {
        guard let section = root[key] as? [String: Any] else {
            if required { throw ReadError.invalid(String(localized: "la section « \(key) » est absente.", bundle: .module, comment: "Détail d’une erreur de lecture d’un fichier de bureau; « %@ » est un nom de champ ou un identifiant")) }
            return []
        }
        return try section.keys
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { id in
                guard let info = section[id] as? [String: Any] else {
                    throw ReadError.invalid(String(localized: "entrée « \(id) » illisible.", bundle: .module, comment: "Détail d’une erreur de lecture d’un fichier de bureau; « %@ » est un nom de champ ou un identifiant"))
                }
                return try make(id, info)
            }
    }

    private static func string(_ info: [String: Any], _ key: String, _ id: String) throws -> String {
        guard let value = info[key] as? String else { throw ReadError.invalid(String(localized: "« \(key) » manquant pour \(id).", bundle: .module, comment: "Détail d’une erreur de lecture d’un fichier de bureau; « %@ » est un nom de champ ou un identifiant")) }
        return value
    }

    private static func int(_ info: [String: Any], _ key: String, _ id: String) throws -> Int {
        guard let value = info[key] as? Int else { throw ReadError.invalid(String(localized: "« \(key) » manquant pour \(id).", bundle: .module, comment: "Détail d’une erreur de lecture d’un fichier de bureau; « %@ » est un nom de champ ou un identifiant")) }
        return value
    }

    private static func availability(_ info: [String: Any], _ id: String) throws -> WeekMask {
        guard let pairs = info["disponibilites"] as? [[Int]] else {
            throw ReadError.invalid(String(localized: "disponibilités manquantes pour \(id).", bundle: .module, comment: "Détail d’une erreur de lecture d’un fichier de bureau; « %@ » est un nom de champ ou un identifiant"))
        }
        var mask = WeekMask()
        for pair in pairs where pair.count == 2 && Week.days.contains(pair[0]) && Week.slots.contains(pair[1]) {
            mask[pair[0], pair[1]] = true
        }
        return mask
    }

    private static func sessions(_ info: [String: Any], _ id: String) throws -> [Session] {
        let minutes: [Int]
        if let list = info["durees_seances_minutes"] as? [Int] {
            minutes = list
        } else if let single = info["duree_minutes"] as? Int {
            minutes = Array(repeating: single, count: info["seances_par_semaine"] as? Int ?? 1)
        } else {
            throw ReadError.invalid(String(localized: "durées manquantes pour \(id).", bundle: .module, comment: "Détail d’une erreur de lecture d’un fichier de bureau; « %@ » est un nom de champ ou un identifiant"))
        }
        let kinds = (info["types_locaux_seances"] as? [String])
            ?? Array(repeating: info["type_local"] as? String ?? "", count: minutes.count)
        guard kinds.count == minutes.count else {
            throw ReadError.invalid(String(localized: "un type de local par séance est requis pour \(id).", bundle: .module, comment: "Détail d’une erreur de lecture d’un fichier de bureau; « %@ » est un nom de champ ou un identifiant"))
        }
        return try zip(minutes, kinds).map { minutes, kind in
            guard let roomKind = RoomKind(rawValue: kind) else {
                throw ReadError.invalid(String(localized: "type de local « \(kind) » inconnu pour \(id).", bundle: .module, comment: "Détail d’une erreur de lecture d’un fichier de bureau; « %@ » est un nom de champ ou un identifiant"))
            }
            return Session(minutes: minutes, roomKind: roomKind)
        }
    }
}

extension Collection {
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
