import SwiftUI
import OptiKit

/// A lesson in a list: time on the left, details on the right.
public struct LessonRow: View {
    public var lesson: Lesson
    public var color: Color
    public var showsDay: Bool

    public init(lesson: Lesson, color: Color, showsDay: Bool = false) {
        self.lesson = lesson
        self.color = color
        self.showsDay = showsDay
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Capsule()
                .fill(color)
                .frame(width: 4)
            VStack(alignment: .leading, spacing: 2) {
                Text(lesson.courseName)
                    .font(.headline)
                    .lineLimit(2)
                Text(showsDay ? "\(Week.dayNames[lesson.day]) · \(lesson.timeRange)" : lesson.timeRange)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                Text("\(lesson.roomName) · \(lesson.teacherName)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// Everything about one lesson, shown when it is selected on the grid.
public struct LessonDetail: View {
    public var lesson: Lesson
    public var color: Color

    public init(lesson: Lesson, color: Color) {
        self.lesson = lesson
        self.color = color
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(lesson.placement.courseID)
                    .font(.subheadline.weight(.semibold).monospaced())
                    .foregroundStyle(color)
                Text(lesson.courseName)
                    .font(.title2.weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
                Text("Séance \(lesson.placement.session) sur \(lesson.sessionCount)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 10) {
                fact("clock", "\(Week.dayNames[lesson.day]), \(lesson.timeRange)")
                fact("hourglass", Week.duration(minutes: lesson.length * Week.minutesPerSlot))
                fact("mappin.and.ellipse", lesson.roomName)
                fact("person", lesson.teacherName)
                fact("person.3", lesson.groups.count > 1
                    ? "Groupes \(lesson.groups.joined(separator: ", "))"
                    : "Groupe \(lesson.groups.first ?? "—")")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func fact(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(color)
        }
        .font(.body)
    }
}

#if !os(watchOS)
/// Chooses whose week is shown: everyone, a student, a group, a teacher or a room.
public struct ScopePicker: View {
    @Bindable var store: Store

    public init(store: Store) {
        self.store = store
    }

    public var body: some View {
        let dataset = store.dataset
        Picker(selection: $store.scope) {
            Text("Tout l’établissement").tag(Scope.everyone)
            if !dataset.students.isEmpty {
                Section("Élèves") {
                    ForEach(dataset.students) { Text($0.name).tag(Scope.student($0.id)) }
                }
            }
            if !dataset.groups.isEmpty {
                Section("Groupes") {
                    ForEach(dataset.groups, id: \.self) { Text("Groupe \($0)").tag(Scope.group($0)) }
                }
            }
            if !dataset.teachers.isEmpty {
                Section("Enseignants") {
                    ForEach(dataset.teachers) { Text($0.name).tag(Scope.teacher($0.id)) }
                }
            }
            if !dataset.rooms.isEmpty {
                Section("Locaux") {
                    ForEach(dataset.rooms) { Text($0.name).tag(Scope.room($0.id)) }
                }
            }
        } label: {
            Label(store.scope.title(in: dataset), systemImage: "line.3.horizontal.decrease.circle")
        }
    }
}
#endif

/// Shown in place of a schedule when there is nothing to draw yet.
public struct EmptySchedule: View {
    public var hasData: Bool
    public var action: (() -> Void)?

    public init(hasData: Bool, action: (() -> Void)? = nil) {
        self.hasData = hasData
        self.action = action
    }

    public var body: some View {
        ContentUnavailableView {
            Label("Aucun horaire", systemImage: "calendar.badge.clock")
        } description: {
            Text(hasData
                 ? "Lancez la génération pour placer chaque séance de la semaine."
                 : "Ajoutez des cours, des enseignants et des locaux, ou partez des données d’exemple.")
        } actions: {
            if let action {
                Button(hasData ? "Générer l’horaire" : "Utiliser les données d’exemple", action: action)
                    .buttonStyle(.borderedProminent)
            }
        }
    }
}
