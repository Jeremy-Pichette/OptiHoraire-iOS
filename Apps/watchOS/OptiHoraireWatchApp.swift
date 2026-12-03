import SwiftUI
import OptiKit
import OptiInterface

/// On the wrist: what's next, and the rest of today. The week chosen on the
/// iPhone (a student, a group, a teacher…) carries over through iCloud.
@main
struct OptiHoraireWatchApp: App {
    @State private var store = Store()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(store)
        }
    }
}

struct WatchRootView: View {
    @Environment(Store.self) private var store

    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { context in
                content(at: context.date)
            }
            .navigationTitle("Horaire")
        }
    }

    @ViewBuilder
    private func content(at date: Date) -> some View {
        let lessons = store.lessons()
        let palette = Palette(store.dataset)
        if lessons.isEmpty {
            ContentUnavailableView(
                "Aucun cours",
                systemImage: "calendar",
                description: Text("Générez l’horaire sur l’iPhone, l’iPad ou le Mac."))
        } else {
            List {
                if let next = Agenda.next(after: date, in: lessons) {
                    Section(next.isNow ? "En cours" : "À venir") {
                        NavigationLink(value: next.lesson) {
                            NextLessonCard(lesson: next.lesson, color: palette.color(for: next.lesson.courseName), isNow: next.isNow, now: date)
                        }
                    }
                }
                ForEach(Week.days, id: \.self) { day in
                    let todays = lessons.filter { $0.day == day }
                    if !todays.isEmpty {
                        Section(Week.dayNames[day]) {
                            ForEach(todays) { lesson in
                                NavigationLink(value: lesson) {
                                    LessonRow(lesson: lesson, color: palette.color(for: lesson.courseName))
                                }
                            }
                        }
                    }
                }
                Section {
                    NavigationLink("Afficher : \(store.scope.title(in: store.dataset))") {
                        WatchScopeList()
                    }
                }
            }
            .navigationDestination(for: Lesson.self) { lesson in
                ScrollView {
                    LessonDetail(lesson: lesson, color: palette.color(for: lesson.courseName))
                }
            }
        }
    }
}

private struct NextLessonCard: View {
    let lesson: Lesson
    let color: Color
    let isNow: Bool
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(lesson.courseName)
                .font(.headline)
                .foregroundStyle(color)
                .lineLimit(2)
            Text(lesson.roomName)
                .font(.body.weight(.semibold))
            if isNow {
                Text("Jusqu’à \(Week.time(atSlot: lesson.end))")
                    .foregroundStyle(.secondary)
            } else {
                Text(Agenda.startDate(of: lesson, after: now), style: .relative)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct WatchScopeList: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let dataset = store.dataset
        List {
            row(.everyone, in: dataset)
            if !dataset.students.isEmpty {
                Section("Élèves") {
                    ForEach(dataset.students) { row(.student($0.id), in: dataset) }
                }
            }
            Section("Groupes") {
                ForEach(dataset.groups, id: \.self) { row(.group($0), in: dataset) }
            }
            Section("Enseignants") {
                ForEach(dataset.teachers) { row(.teacher($0.id), in: dataset) }
            }
        }
        .navigationTitle("Afficher")
    }

    private func row(_ scope: Scope, in dataset: Dataset) -> some View {
        Button {
            store.scope = scope
            dismiss()
        } label: {
            HStack {
                Text(scope.title(in: dataset))
                Spacer()
                if store.scope == scope {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                }
            }
        }
    }
}
