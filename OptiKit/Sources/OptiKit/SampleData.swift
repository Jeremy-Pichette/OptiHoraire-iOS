import Foundation

extension Dataset {
    /// The sample college in the app's language: English when the preferred
    /// language starts with "en", French (a Quebec cégep) otherwise.
    ///
    /// - Parameter languageCode: a language identifier such as "en", "en-US"
    ///   or "fr-CA". By default, the app's preferred localization.
    public static func localizedSample(
        languageCode: String? = Bundle.main.preferredLocalizations.first
    ) -> Dataset {
        guard let languageCode, languageCode.lowercased().hasPrefix("en") else { return sample }
        return englishSample
    }

    private static func week(exceptDays: Set<Int> = [], exceptSlots: Range<Int>? = nil) -> WeekMask {
        var mask = WeekMask.full
        for day in exceptDays { mask.subtract(.day(day)) }
        if let exceptSlots { mask.subtract(.everyDay(slots: exceptSlots)) }
        return mask
    }

    /// A small fictional college, ready to schedule: students take courses
    /// in different groups, teachers and rooms have varied availability.
    public static let sample: Dataset = {
        let teachers = [
            Teacher(id: "E-DUP", name: "Mme Dupuis"),
            Teacher(id: "E-MAR", name: "M. Martin", availability: Dataset.week(exceptSlots: 16..<20)),
            Teacher(id: "E-GAR", name: "Mme García", availability: Dataset.week(exceptDays: [0, 4])),
            Teacher(id: "E-TRE", name: "M. Tremblay", availability: Dataset.week(exceptDays: [4])),
            Teacher(id: "E-LEB", name: "Mme Lebrun", availability: Dataset.week(exceptSlots: 0..<2)),
            Teacher(id: "E-NGU", name: "M. Nguyen"),
        ]

        let rooms = [
            Room(id: "A-201", name: "Salle A-201", kind: .classroom, capacity: 40),
            Room(id: "A-202", name: "Salle A-202", kind: .classroom, capacity: 35),
            Room(id: "C-305", name: "Salle C-305", kind: .classroom, capacity: 45),
            Room(id: "B-110", name: "Laboratoire B-110", kind: .lab, capacity: 30),
            Room(id: "B-112", name: "Laboratoire B-112", kind: .lab, capacity: 32),
        ]

        func course(_ id: String, _ name: String, _ teacher: String, _ group: String,
                    _ sessions: [(Int, RoomKind)]) -> Course {
            Course(
                id: id, name: name, teacherID: teacher, groups: [group],
                sessions: sessions.map { Session(minutes: $0.0, roomKind: $0.1) },
                minimumCapacity: 28)
        }

        let courses = [
            course("FRA-0001", "Écriture et littérature", "E-DUP", "0001", [(90, .classroom), (90, .classroom)]),
            course("FRA-0002", "Écriture et littérature", "E-DUP", "0002", [(90, .classroom), (90, .classroom)]),
            course("ANG-0033", "English for College", "E-MAR", "0033", [(120, .classroom)]),
            course("ANG-0034", "English for College", "E-MAR", "0034", [(120, .classroom)]),
            course("ESP-0008", "Español I", "E-GAR", "0008", [(90, .classroom), (60, .classroom)]),
            course("INF-1010", "Programmation", "E-TRE", "1010", [(120, .classroom), (180, .lab)]),
            course("MAT-2001", "Calcul différentiel", "E-LEB", "2001", [(90, .classroom), (90, .classroom)]),
            course("PHI-0101", "Philosophie et rationalité", "E-NGU", "0101", [(120, .classroom)]),
        ]

        func student(_ id: String, _ name: String, _ sections: [String]) -> Student {
            Student(id: id, name: name, enrollments: sections.map { section in
                Enrollment(courseID: section, group: courses.first { $0.id == section }!.groups[0])
            })
        }

        let students = [
            student("2412345", "Léa Bouchard", ["FRA-0001", "ANG-0033", "ESP-0008", "INF-1010"]),
            student("2419876", "Samuel Roy", ["FRA-0002", "ANG-0033", "MAT-2001", "PHI-0101"]),
            student("2405555", "Aïcha Diallo", ["FRA-0001", "ANG-0034", "ESP-0008", "MAT-2001"]),
            student("2403333", "Noah Gagnon", ["FRA-0002", "ANG-0034", "INF-1010", "PHI-0101"]),
        ]

        return Dataset(courses: courses, teachers: teachers, rooms: rooms, students: students)
    }()

    /// The same college for a North American audience: same structure
    /// (teachers' availability, rooms, sessions, enrollments, student IDs),
    /// English names. Generation behaves as with `sample`.
    public static let englishSample: Dataset = {
        let teachers = [
            Teacher(id: "T-DUN", name: "Ms. Duncan"),
            Teacher(id: "T-MAR", name: "Mr. Martin", availability: Dataset.week(exceptSlots: 16..<20)),
            Teacher(id: "T-GAR", name: "Ms. García", availability: Dataset.week(exceptDays: [0, 4])),
            Teacher(id: "T-THO", name: "Mr. Thompson", availability: Dataset.week(exceptDays: [4])),
            Teacher(id: "T-LEE", name: "Dr. Lee", availability: Dataset.week(exceptSlots: 0..<2)),
            Teacher(id: "T-NGU", name: "Mr. Nguyen"),
        ]

        let rooms = [
            Room(id: "A-201", name: "Room A-201", kind: .classroom, capacity: 40),
            Room(id: "A-202", name: "Room A-202", kind: .classroom, capacity: 35),
            Room(id: "C-305", name: "Room C-305", kind: .classroom, capacity: 45),
            Room(id: "B-110", name: "Lab B-110", kind: .lab, capacity: 30),
            Room(id: "B-112", name: "Lab B-112", kind: .lab, capacity: 32),
        ]

        func course(_ id: String, _ name: String, _ teacher: String, _ group: String,
                    _ sessions: [(Int, RoomKind)]) -> Course {
            Course(
                id: id, name: name, teacherID: teacher, groups: [group],
                sessions: sessions.map { Session(minutes: $0.0, roomKind: $0.1) },
                minimumCapacity: 28)
        }

        let courses = [
            course("ENG-101-01", "College Writing", "T-DUN", "01", [(90, .classroom), (90, .classroom)]),
            course("ENG-101-02", "College Writing", "T-DUN", "02", [(90, .classroom), (90, .classroom)]),
            course("COM-110-01", "Public Speaking", "T-MAR", "01", [(120, .classroom)]),
            course("COM-110-02", "Public Speaking", "T-MAR", "02", [(120, .classroom)]),
            course("SPA-101-01", "Spanish I", "T-GAR", "01", [(90, .classroom), (60, .classroom)]),
            course("CS-101-01", "Intro to Programming", "T-THO", "01", [(120, .classroom), (180, .lab)]),
            course("MATH-151-01", "Calculus I", "T-LEE", "01", [(90, .classroom), (90, .classroom)]),
            course("PHIL-101-01", "Critical Thinking", "T-NGU", "01", [(120, .classroom)]),
        ]

        func student(_ id: String, _ name: String, _ sections: [String]) -> Student {
            Student(id: id, name: name, enrollments: sections.map { section in
                Enrollment(courseID: section, group: courses.first { $0.id == section }!.groups[0])
            })
        }

        let students = [
            student("2412345", "Emma Johnson", ["ENG-101-01", "COM-110-01", "SPA-101-01", "CS-101-01"]),
            student("2419876", "Liam Carter", ["ENG-101-02", "COM-110-01", "MATH-151-01", "PHIL-101-01"]),
            student("2405555", "Aisha Diallo", ["ENG-101-01", "COM-110-02", "SPA-101-01", "MATH-151-01"]),
            student("2403333", "Noah Patel", ["ENG-101-02", "COM-110-02", "CS-101-01", "PHIL-101-01"]),
        ]

        return Dataset(courses: courses, teachers: teachers, rooms: rooms, students: students)
    }()
}
