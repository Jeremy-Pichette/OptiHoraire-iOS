import SwiftUI
import OptiKit
import OptiInterface

// MARK: - Courses

struct CoursesScreen: View {
    @Environment(Store.self) private var store

    var body: some View {
        let dataset = store.dataset
        let palette = Palette(dataset)
        RecordList(
            title: String(localized: "Cours"),
            newLabel: String(localized: "Nouveau cours"),
            symbol: "books.vertical",
            emptyMessage: String(localized: "Chaque cours indique son enseignant, ses groupes et la durée de ses séances."),
            records: dataset.courses,
            addBlockedReason: dataset.teachers.isEmpty ? String(localized: "Ajoutez d’abord un enseignant\u{00A0}: chaque cours en a un.") : nil,
            limit: .courses,
            section: { course in dataset.teacher(course.teacherID)?.name ?? String(localized: "Sans enseignant") },
            blank: {
                Course(id: "", name: "", teacherID: dataset.teachers.first?.id ?? "", groups: [],
                       sessions: [Session(minutes: 90, roomKind: .classroom)], minimumCapacity: 30)
            },
            row: { course in
                HStack(spacing: 12) {
                    Circle()
                        .fill(palette.color(for: course.name))
                        .frame(width: 10, height: 10)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(course.name)
                        Text("\(course.id) · \(dataset.teacher(course.teacherID)?.name ?? course.teacherID)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(Week.duration(minutes: course.weeklySlots * Week.minutesPerSlot))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("\(PlanningSpeech.hours(course.weeklySlots)) par semaine")
                }
                .accessibilityIdentifier(ScreenshotID.courseRow)
            },
            editor: { CourseForm(draft: $0) },
            delete: { course in
                try store.update { _ = $0.removeCourse(course.id) }
            })
    }
}

struct CourseForm: View {
    @Environment(Store.self) private var store
    @Environment(Entitlements.self) private var entitlements
    @State private var course: Course
    @State private var groupsText: String
    private let isNew: Bool

    init(draft: Draft<Course>) {
        _course = State(initialValue: draft.record)
        _groupsText = State(initialValue: draft.record.groups.joined(separator: ", "))
        isNew = draft.isNew
    }

    var body: some View {
        EditorChrome(title: isNew ? String(localized: "Nouveau cours") : course.id, save: save) {
            Section {
                TextField("Identifiant", text: $course.id, prompt: Text(verbatim: "INF-1010"))
                    .disabled(!isNew)
                    .identifierField()
                TextField("Nom", text: $course.name, prompt: Text("Programmation"))
            } footer: {
                if isNew {
                    Text("L’identifiant ne pourra plus changer\u{00A0}: les élèves y sont inscrits.")
                }
            }

            Section("Enseignement") {
                Picker("Enseignant", selection: $course.teacherID) {
                    ForEach(store.dataset.teachers) { Text($0.name).tag($0.id) }
                }
                TextField("Groupes", text: $groupsText, prompt: Text(verbatim: "0001, 0002"))
                    .identifierField()
                Stepper(value: $course.minimumCapacity, in: 1...500) {
                    LabeledContent("Places requises", value: "\(course.minimumCapacity)")
                }
            }

            Section {
                ForEach(course.sessions.indices, id: \.self) { index in
                    SessionRow(number: index + 1, session: session(at: index))
                }
                .onDelete { course.sessions.remove(atOffsets: $0) }
                Button("Ajouter une séance", systemImage: "plus.circle") {
                    withAnimation {
                        course.sessions.append(course.sessions.last ?? Session(minutes: 90, roomKind: .classroom))
                    }
                }
            } header: {
                Text("Séances de la semaine")
            } footer: {
                let sessions = String(localized: "\(course.sessions.count) séances")
                let total = Week.duration(minutes: course.sessions.reduce(0) { $0 + $1.minutes })
                Text("\(sessions), \(total) par semaine.")
            }
        }
    }

    /// Tolerates the row outliving its index while a deletion animates.
    private func session(at index: Int) -> Binding<Session> {
        Binding {
            course.sessions.indices.contains(index) ? course.sessions[index] : Session(minutes: 30, roomKind: .classroom)
        } set: { newValue in
            if course.sessions.indices.contains(index) {
                course.sessions[index] = newValue
            }
        }
    }

    private func save() throws {
        // La liste ouvre l’offre avant d’arriver ici ; ce garde couvre un
        // abonnement échu pendant la saisie. Modifier un cours reste permis.
        let count = store.dataset.courses.count
        if isNew, !entitlements.canAddCourse(toExisting: count) {
            throw UpgradeRequiredError(reason: .addCourse(existing: count))
        }
        course.groups = groupsText.split(separator: ",").map { String($0) }
        let course = course
        try store.update { try $0.save(course, isNew: isNew) }
    }
}

private struct SessionRow: View {
    let number: Int
    @Binding var session: Session

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Stepper(value: $session.minutes, in: 30...Dataset.maximumSessionMinutes, step: 30) {
                LabeledContent("Séance \(number)", value: Week.duration(minutes: session.minutes))
            }
            .accessibilityValue(Week.duration(minutes: session.minutes))
            // Segments truncate at the largest text sizes; a menu does not.
            if dynamicTypeSize.isAccessibilitySize {
                Picker("Local de la séance \(number)", selection: $session.roomKind) {
                    ForEach(RoomKind.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.menu)
            } else {
                Picker("Local de la séance \(number)", selection: $session.roomKind) {
                    ForEach(RoomKind.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Teachers

struct TeachersScreen: View {
    @Environment(Store.self) private var store

    var body: some View {
        let dataset = store.dataset
        RecordList(
            title: String(localized: "Enseignants"),
            newLabel: String(localized: "Nouvel enseignant"),
            symbol: "person.2",
            emptyMessage: String(localized: "Indiquez pour chaque enseignant les plages où il peut donner cours."),
            records: dataset.teachers,
            blank: { Teacher(id: "", name: "") },
            row: { teacher in
                let courses = String(localized: "\(dataset.coursesTaught(by: teacher.id).count) cours")
                VStack(alignment: .leading, spacing: 2) {
                    Text(teacher.name)
                    Text("\(teacher.id) · \(courses) · \(Week.hours(teacher.availability.count)) libres")
                        .accessibilityLabel("\(teacher.id), \(courses), \(PlanningSpeech.hours(teacher.availability.count)) de disponibilité")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            },
            editor: { TeacherForm(draft: $0) },
            delete: { teacher in
                try store.update { try $0.removeTeacher(teacher.id) }
            })
    }
}

struct TeacherForm: View {
    @Environment(Store.self) private var store
    @State private var teacher: Teacher
    private let isNew: Bool

    init(draft: Draft<Teacher>) {
        _teacher = State(initialValue: draft.record)
        isNew = draft.isNew
    }

    var body: some View {
        EditorChrome(title: isNew ? String(localized: "Nouvel enseignant") : teacher.name, save: save) {
            Section {
                TextField("Identifiant", text: $teacher.id, prompt: Text(verbatim: "E-TRE"))
                    .disabled(!isNew)
                    .identifierField()
                TextField("Nom", text: $teacher.name, prompt: Text("M. Tremblay"))
            }
            Section {
                AvailabilityEditor(mask: $teacher.availability)
            } header: {
                Text("Disponibilités")
            } footer: {
                Text("Glissez sur la grille pour ajouter ou retirer des créneaux de 30\u{00A0}minutes. Au clavier, les flèches déplacent le curseur et la barre d’espace bascule le créneau.")
            }
        }
    }

    private func save() throws {
        let teacher = teacher
        try store.update { try $0.save(teacher, isNew: isNew) }
    }
}

// MARK: - Rooms

struct RoomsScreen: View {
    @Environment(Store.self) private var store

    var body: some View {
        RecordList(
            title: String(localized: "Locaux"),
            newLabel: String(localized: "Nouveau local"),
            symbol: "door.left.hand.open",
            emptyMessage: String(localized: "Les classes et laboratoires, avec leur nombre de places."),
            records: store.dataset.rooms,
            section: { $0.kind.label },
            blank: { Room(id: "", name: "", kind: .classroom, capacity: 35) },
            row: { room in
                HStack {
                    Image(systemName: room.kind == .lab ? "flask" : "rectangle.inset.filled.and.person.filled")
                        .foregroundStyle(.tint)
                        .frame(width: 28)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(room.name)
                        Text("\(room.kind.label) · \(String(localized: "\(room.capacity) places"))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            },
            editor: { RoomForm(draft: $0) },
            delete: { room in
                try store.update { $0.removeRoom(room.id) }
            })
    }
}

struct RoomForm: View {
    @Environment(Store.self) private var store
    @State private var room: Room
    private let isNew: Bool

    init(draft: Draft<Room>) {
        _room = State(initialValue: draft.record)
        isNew = draft.isNew
    }

    var body: some View {
        EditorChrome(title: isNew ? String(localized: "Nouveau local") : room.name, save: save) {
            Section {
                TextField("Identifiant", text: $room.id, prompt: Text(verbatim: "B-110"))
                    .disabled(!isNew)
                    .identifierField()
                TextField("Nom", text: $room.name, prompt: Text("Laboratoire B-110"))
                Picker("Type", selection: $room.kind) {
                    ForEach(RoomKind.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                Stepper(value: $room.capacity, in: 1...1000) {
                    LabeledContent("Places", value: "\(room.capacity)")
                }
            }
            Section {
                AvailabilityEditor(mask: $room.availability)
            } header: {
                Text("Disponibilités")
            } footer: {
                Text("Glissez sur la grille pour ajouter ou retirer des créneaux de 30\u{00A0}minutes. Au clavier, les flèches déplacent le curseur et la barre d’espace bascule le créneau.")
            }
        }
    }

    private func save() throws {
        let room = room
        try store.update { try $0.save(room, isNew: isNew) }
    }
}

// MARK: - Students

struct StudentsScreen: View {
    @Environment(Store.self) private var store

    var body: some View {
        let dataset = store.dataset
        RecordList(
            title: String(localized: "Élèves"),
            newLabel: String(localized: "Nouvel élève"),
            symbol: "graduationcap",
            emptyMessage: String(localized: "Inscrire les élèves évite qu’un même élève ait deux cours en même temps, même dans des groupes différents."),
            records: dataset.students,
            addBlockedReason: dataset.courses.isEmpty ? String(localized: "Ajoutez d’abord des cours auxquels inscrire les élèves.") : nil,
            blank: { Student(id: "", name: "", enrollments: []) },
            row: { student in
                VStack(alignment: .leading, spacing: 2) {
                    Text(student.name)
                    Text("\(student.id) · \(String(localized: "\(student.enrollments.count) cours"))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            },
            editor: { StudentForm(draft: $0) },
            delete: { student in
                try store.update { $0.removeStudent(student.id) }
            })
    }
}

struct StudentForm: View {
    @Environment(Store.self) private var store
    @State private var student: Student
    private let isNew: Bool

    init(draft: Draft<Student>) {
        _student = State(initialValue: draft.record)
        isNew = draft.isNew
    }

    var body: some View {
        EditorChrome(title: isNew ? String(localized: "Nouvel élève") : student.name, save: save) {
            Section {
                TextField("Matricule", text: $student.id, prompt: Text(verbatim: "2412345"))
                    .disabled(!isNew)
                    .identifierField()
                TextField("Nom", text: $student.name, prompt: Text(verbatim: "Léa Bouchard"))
            }
            Section {
                ForEach(store.dataset.courses) { course in
                    Picker(selection: group(for: course)) {
                        Text("Non inscrit").tag(String?.none)
                        ForEach(course.groups, id: \.self) { Text("Groupe \($0)").tag(String?.some($0)) }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(course.name)
                            Text(course.id)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Inscriptions")
            } footer: {
                Text("Un seul groupe par cours.")
            }
        }
    }

    private func group(for course: Course) -> Binding<String?> {
        Binding {
            student.enrollments.first { $0.courseID == course.id }?.group
        } set: { group in
            student.enrollments.removeAll { $0.courseID == course.id }
            if let group {
                student.enrollments.append(Enrollment(courseID: course.id, group: group))
            }
        }
    }

    private func save() throws {
        let order = store.dataset.courses.map(\.id)
        student.enrollments.sort {
            (order.firstIndex(of: $0.courseID) ?? .max) < (order.firstIndex(of: $1.courseID) ?? .max)
        }
        let student = student
        try store.update { try $0.save(student, isNew: isNew) }
    }
}

// MARK: -

private extension View {
    /// Identifiers are codes, not prose: no autocorrection, no capitals.
    func identifierField() -> some View {
        #if os(iOS) || os(visionOS)
        self
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
            .font(.body.monospaced())
        #else
        self
            .autocorrectionDisabled()
            .font(.body.monospaced())
        #endif
    }
}
