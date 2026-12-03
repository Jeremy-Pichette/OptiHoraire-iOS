import SwiftUI
import OptiKit
import OptiInterface

/// On the living-room or staff-room screen: browse the week with the remote.
/// Data comes from the user's other devices through iCloud.
@main
struct OptiHoraireTVApp: App {
    @State private var store = Store()

    var body: some Scene {
        WindowGroup {
            TVRootView()
                .environment(store)
        }
    }
}

struct TVRootView: View {
    @Environment(Store.self) private var store

    var body: some View {
        TabView {
            if !store.agenda.isEmpty {
                Tab("Emploi du temps", systemImage: "calendar.day.timeline.left") {
                    TVAgendaScreen()
                }
            }
            Tab("Semaine", systemImage: "calendar") {
                TVWeekScreen()
            }
            Tab("Par jour", systemImage: "list.bullet.rectangle") {
                TVDaysScreen()
            }
            Tab("Générer", systemImage: "wand.and.sparkles") {
                TVGenerateScreen()
            }
        }
    }
}

private struct TVWeekScreen: View {
    @Environment(Store.self) private var store

    var body: some View {
        NavigationStack {
            if store.schedule == nil {
                EmptySchedule(hasData: !store.dataset.courses.isEmpty)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 30) {
                        ScopePicker(store: store)
                            .pickerStyle(.menu)
                        WeekGrid(lessons: store.lessons(), palette: Palette(store.dataset))
                    }
                    .padding(.horizontal, 60)
                }
            }
        }
    }
}

private struct TVDaysScreen: View {
    @Environment(Store.self) private var store
    @State private var selected: Lesson?

    var body: some View {
        let lessons = store.lessons()
        let palette = Palette(store.dataset)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 40) {
                    ScopePicker(store: store)
                        .pickerStyle(.menu)
                    ForEach(Week.days, id: \.self) { day in
                        let todays = lessons.filter { $0.day == day }
                        if !todays.isEmpty {
                            VStack(alignment: .leading, spacing: 16) {
                                Text(Week.dayNames[day])
                                    .font(.title3.weight(.semibold))
                                ScrollView(.horizontal) {
                                    LazyHStack(spacing: 40) {
                                        ForEach(todays) { lesson in
                                            Button { selected = lesson } label: {
                                                LessonRow(lesson: lesson, color: palette.color(for: lesson.courseName))
                                                    .frame(width: 420, alignment: .leading)
                                                    .padding(24)
                                            }
                                            .buttonStyle(.card)
                                        }
                                    }
                                    .padding(.vertical, 30)
                                }
                                .scrollClipDisabled()
                            }
                        }
                    }
                }
                .padding(.horizontal, 60)
            }
            .sheet(item: $selected) { lesson in
                LessonDetail(lesson: lesson, color: palette.color(for: lesson.courseName))
                    .padding(60)
            }
        }
    }
}

private struct TVGenerateScreen: View {
    @Environment(Store.self) private var store
    @State private var priority = Priority.balanced

    var body: some View {
        VStack(spacing: 40) {
            Picker("Priorité", selection: $priority) {
                ForEach(Priority.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 900)

            Text(priority.summary)
                .foregroundStyle(.secondary)

            switch store.generation {
            case .running(let progress):
                ProgressView(value: progress?.fraction ?? 0)
                    .frame(maxWidth: 600)
                Button("Arrêter", role: .cancel) { store.cancelGeneration() }
            case .finished(.failed(let reasons, _)):
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(reasons.prefix(4), id: \.self) { Text($0).font(.callout) }
                }
                .frame(maxWidth: 1200)
                generateButton
            default:
                generateButton
            }
        }
        .padding(80)
    }

    private var generateButton: some View {
        Button("Générer l’horaire") {
            store.generate(with: GenerationOptions(priority: priority))
        }
        .disabled(store.dataset.courses.isEmpty)
    }
}

/// The personal agenda, this week, read from across the room.
struct TVAgendaScreen: View {
    @Environment(Store.self) private var store

    var body: some View {
        let monday = Agenda.monday(of: .now)
        ScrollView {
            AgendaGrid(
                events: store.agenda.occurrences(inWeekOf: monday),
                weekStart: monday,
                conflicting: Set(store.agenda.conflicts.flatMap { [$0.first.id, $0.second.id] }))
                .padding(.horizontal, 60)
                .focusable()
        }
    }
}
