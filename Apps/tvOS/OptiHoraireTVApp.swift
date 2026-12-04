import SwiftUI
import OptiKit
import OptiInterface

/// On the living-room or staff-room screen: browse the week with the remote.
/// Data comes from the user's other devices through iCloud.
///
/// Everything is reachable by focus: native card and bordered buttons, one
/// focus section per row so swiping down moves day by day, and a clear ring
/// on the grids, which are read from three metres away.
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
            // Only once there is something to show. No subscription check:
            // the Apple TV cannot read it, and assignments only exist once a
            // Plus subscriber has entered them on another device.
            if !store.assignments.isEmpty {
                Tab("À remettre", systemImage: "checklist") {
                    TVAssignmentsScreen()
                }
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
                let lessons = store.lessons()
                ScrollView {
                    VStack(alignment: .leading, spacing: 40) {
                        ScopePicker(store: store)
                            .pickerStyle(.menu)
                            .focusSection()
                        // The grid takes focus as a whole, so the remote can
                        // scroll it; each lesson is browsed in « Par jour ».
                        FocusFrame {
                            WeekGrid(lessons: lessons, palette: Palette(store.dataset))
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(TVSpeech.weekSummary(lessons))
                        .accessibilityHint("Pour entendre chaque séance, ouvrez l’onglet Par jour.")
                    }
                    .padding(.horizontal, 60)
                    .padding(.vertical, 20)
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
            if lessons.isEmpty {
                EmptySchedule(hasData: !store.dataset.courses.isEmpty)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 40) {
                        ScopePicker(store: store)
                            .pickerStyle(.menu)
                            .focusSection()
                        ForEach(Week.days, id: \.self) { day in
                            let todays = lessons.filter { $0.day == day }
                            if !todays.isEmpty {
                                dayRow(day, lessons: todays, palette: palette)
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

    private func dayRow(_ day: Int, lessons: [Lesson], palette: Palette) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(Week.dayNames[day])
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 48) {
                    ForEach(lessons) { lesson in
                        Button {
                            selected = lesson
                        } label: {
                            LessonRow(lesson: lesson, color: palette.color(for: lesson.courseName))
                                .frame(width: 480, alignment: .leading)
                                .padding(28)
                        }
                        .buttonStyle(.card)
                        .accessibilityLabel(TVSpeech.lesson(lesson))
                        .accessibilityHint("Affiche le détail de la séance.")
                    }
                }
                .padding(.vertical, 30)
            }
            .scrollClipDisabled()
        }
        // Swiping down from any card lands on the next day, not on whatever
        // card happens to sit below.
        .focusSection()
    }
}

private struct TVGenerateScreen: View {
    @Environment(Store.self) private var store
    @State private var priority = Priority.balanced

    var body: some View {
        VStack(spacing: 40) {
            VStack(spacing: 24) {
                Picker("Priorité", selection: $priority) {
                    ForEach(Priority.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 900)

                Text(priority.summary)
                    .font(.headline.weight(.regular))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .focusSection()

            status
                .focusSection()
        }
        .padding(80)
    }

    @ViewBuilder
    private var status: some View {
        switch store.generation {
        case .running(let progress):
            let fraction = progress?.fraction ?? 0
            VStack(spacing: 24) {
                ProgressView(value: fraction) {
                    Text("Génération en cours…")
                } currentValueLabel: {
                    Text(fraction, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                }
                .frame(maxWidth: 700)
                Button("Arrêter", role: .cancel) { store.cancelGeneration() }
            }
        case .finished(.failed(let reasons, _)):
            VStack(alignment: .leading, spacing: 16) {
                Label("Aucun horaire possible", systemImage: "exclamationmark.triangle")
                    .font(.title3.weight(.semibold))
                ForEach(reasons.prefix(4), id: \.self) { Text($0).font(.callout) }
            }
            .frame(maxWidth: 1200, alignment: .leading)
            .accessibilityElement(children: .combine)
            generateButton
        case .finished(.scheduled(_)):
            Label("Horaire prêt. Consultez l’onglet Semaine.", systemImage: "checkmark.circle")
                .font(.headline)
            generateButton
        default:
            if store.dataset.courses.isEmpty {
                Text("Ajoutez des cours sur l’iPhone, l’iPad ou le Mac pour générer un horaire.")
                    .foregroundStyle(.secondary)
            }
            generateButton
        }
    }

    private var generateButton: some View {
        Button {
            store.generate(with: GenerationOptions(priority: priority))
        } label: {
            Label("Générer l’horaire", systemImage: "wand.and.sparkles")
        }
        .disabled(store.dataset.courses.isEmpty)
    }
}

/// The personal agenda, this week, read from across the room.
struct TVAgendaScreen: View {
    @Environment(Store.self) private var store

    var body: some View {
        let monday = Agenda.monday(of: .now)
        let events = store.agenda.occurrences(inWeekOf: monday)
        let conflicting = Set(store.agenda.conflicts.flatMap { [$0.first.id, $0.second.id] })
        ScrollView {
            FocusFrame {
                AgendaGrid(events: events, weekStart: monday, conflicting: conflicting)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(TVSpeech.agendaSummary(events: events, conflicts: conflicting.count))
            .padding(.horizontal, 60)
            .padding(.vertical, 20)
        }
    }
}

/// « À remettre », read from across the room: what is still to do, late
/// ones first, grouped by due date. Read-only: each card opens the details,
/// nothing here changes an assignment.
private struct TVAssignmentsScreen: View {
    @Environment(Store.self) private var store
    @State private var selected: Assignment?

    var body: some View {
        NavigationStack {
            // Refreshed every minute, so one due at noon moves to « En
            // retard » on its own.
            TimelineView(.everyMinute) { context in
                content(at: context.date)
            }
        }
    }

    @ViewBuilder
    private func content(at now: Date) -> some View {
        let sections = store.library.pendingAssignmentSections(at: now)
        let palette = Palette(store.dataset)
        if sections.isEmpty {
            ContentUnavailableView {
                if store.assignments.isEmpty {
                    Label("Rien à remettre", systemImage: "checkmark.circle")
                } else {
                    Label("Tout est fait", systemImage: "checkmark.circle")
                }
            } description: {
                Text("Les devoirs et examens se saisissent sur l’iPhone, l’iPad ou le Mac, avec OptiHoraire Plus.")
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 48) {
                    ForEach(sections) { section in
                        sectionView(section, palette: palette, now: now)
                    }
                }
                .padding(.horizontal, 80)
                .padding(.vertical, 40)
            }
            .sheet(item: $selected) { assignment in
                ScrollView {
                    AssignmentFacts(
                        assignment: assignment,
                        course: store.library.assignmentCourse(assignment.courseID),
                        palette: palette,
                        now: now)
                    .frame(maxWidth: 1200, alignment: .leading)
                    .padding(60)
                    // Focusable, so the remote can scroll long notes.
                    .focusable()
                }
            }
        }
    }

    private func sectionView(_ section: AssignmentSection, palette: Palette, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            Label(section.period.title, systemImage: section.period.systemImage)
                .font(.title3.weight(.semibold))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "\(section.period.title), \(AssignmentWording.count(section.assignments.count))"))
                .accessibilityAddTraits(.isHeader)
            ForEach(section.assignments) { assignment in
                let course = store.library.assignmentCourse(assignment.courseID)
                Button {
                    selected = assignment
                } label: {
                    PendingAssignmentRow(assignment: assignment, course: course, palette: palette, now: now)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 32)
                    .padding(.vertical, 20)
                }
                .buttonStyle(.card)
                .frame(maxWidth: 1400, alignment: .leading)
                .accessibilityLabel(AssignmentWording.spoken(assignment, course: course?.name, now: now))
                .accessibilityHint("Affiche le détail du travail.")
                .accessibilityInputLabels([Text(assignment.title)])
            }
        }
        // Swiping down from the last card of a period lands on the next
        // period, not on whatever sits below.
        .focusSection()
    }
}

/// A large read-only view the remote can focus (so the screen scrolls),
/// outlined while focused. The outline fades rather than moves, which also
/// suits Reduce Motion.
private struct FocusFrame<Content: View>: View {
    @ViewBuilder var content: Content
    @FocusState private var isFocused: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        content
            .padding(16)
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(.primary, lineWidth: contrast == .increased ? 8 : 5)
                    .opacity(isFocused ? 1 : 0)
            }
            .focusable()
            .focused($isFocused)
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}

/// What VoiceOver says on tvOS: « de 8 h 30 à 10 h 30 » (« from 8:30 AM
/// to 10:30 AM »), not the dash.
private enum TVSpeech {
    /// A minute of the day (0–1440) as the device’s locale writes a time.
    static func time(_ minute: Int) -> String {
        let components = DateComponents(year: 2001, month: 1, day: 1, hour: minute / 60, minute: minute % 60)
        let date = Calendar.current.date(from: components) ?? .now
        return date.formatted(date: .omitted, time: .shortened)
    }

    static func lesson(_ lesson: Lesson) -> String {
        let day = Week.dayNames[lesson.day]
        let start = time(lesson.startMinute)
        let end = time(lesson.endMinute)
        var parts = [
            lesson.courseName,
            String(localized: "\(day) de \(start) à \(end)", comment: "VoiceOver, Apple TV : jour de la semaine, début, fin"),
        ]
        if !lesson.roomName.isEmpty {
            parts.append(String(localized: "local \(lesson.roomName)", comment: "VoiceOver : le local d’une séance"))
        }
        if !lesson.teacherName.isEmpty { parts.append(lesson.teacherName) }
        return parts.joined(separator: ", ")
    }

    static func weekSummary(_ lessons: [Lesson]) -> String {
        let busy = Week.days.filter { day in lessons.contains { $0.day == day } }.map { Week.dayNames[$0] }
        let days = busy.formatted(.list(type: .and))
        // Two arguments: one string per form rather than a plural variation.
        if lessons.count == 1 {
            return String(localized: "Grille de la semaine, une séance, \(days)",
                          comment: "VoiceOver, Apple TV : une seule séance cette semaine, puis le jour occupé")
        }
        return String(localized: "Grille de la semaine, \(lessons.count) séances, \(days)",
                      comment: "VoiceOver, Apple TV : nombre de séances de la semaine, puis les jours occupés")
    }

    static func agendaSummary(events: [AgendaEvent], conflicts: Int) -> String {
        let count = events.count
        if conflicts > 0 {
            return String(localized: "Emploi du temps de la semaine, \(count) événements, dont des chevauchements à régler",
                          comment: "VoiceOver, Apple TV : nombre d’événements de la semaine, avec chevauchements")
        }
        return String(localized: "Emploi du temps de la semaine, \(count) événements",
                      comment: "VoiceOver, Apple TV : nombre d’événements de la semaine")
    }
}
