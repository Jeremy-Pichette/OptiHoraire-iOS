import SwiftUI
import OptiKit
import OptiInterface

/// On the wrist: what's next, and the rest of today. The week chosen on the
/// iPhone (a student, a group, a teacher…) carries over through iCloud.
///
/// Native lists throughout, so the Digital Crown scrolls with its detents
/// and VoiceOver reads one sentence per item. Rounded type, white text on
/// black; course colours only decorate.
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
        .fontDesign(.rounded)
    }

    @ViewBuilder
    private func content(at date: Date) -> some View {
        let library = store.library
        let items = library.occurrences(from: date, days: 7, scope: store.scope, mode: store.mode)
            .filter { $0.end > date }
        // Late ones first, then by due date. No subscription check here: the
        // watch cannot read it, and assignments only exist once a Plus
        // subscriber has entered them on the iPhone, iPad or Mac.
        let pending = library.pendingAssignments()
        let palette = Palette(store.dataset)
        if items.isEmpty, pending.isEmpty {
            ContentUnavailableView(
                "Rien de prévu",
                systemImage: "calendar",
                description: Text("Importez ou générez un horaire sur l’iPhone, l’iPad ou le Mac."))
        } else {
            List {
                if let next = items.first {
                    let isNow = next.start <= date
                    Section {
                        NavigationLink(value: next) {
                            NextCard(item: next, color: palette.color(for: next.tint), isNow: isNow, now: date)
                        }
                    } header: {
                        isNow ? Text("En cours") : Text("À venir")
                    }
                } else {
                    Section {
                        Text("Aucun cours ni événement d’ici sept jours.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } header: {
                        Text("Horaire")
                    }
                }
                if !pending.isEmpty {
                    WatchPendingSection(pending: pending, palette: palette, now: date)
                }
                let days = Dictionary(grouping: items.dropFirst()) { Calendar.current.startOfDay(for: $0.start) }
                ForEach(days.keys.sorted(), id: \.self) { day in
                    Section(dayTitle(day, now: date)) {
                        ForEach(days[day] ?? []) { item in
                            NavigationLink(value: item) {
                                OccurrenceRow(item: item, color: palette.color(for: item.tint), now: date)
                            }
                        }
                    }
                }
                if !items.isEmpty, !library.usesAgenda(in: store.mode), !store.dataset.isEmpty {
                    let title = store.scope.title(in: store.dataset)
                    Section {
                        NavigationLink {
                            WatchScopeList()
                        } label: {
                            Label(title, systemImage: "person.2")
                        }
                        .accessibilityLabel(String(localized: "Afficher l’horaire de\u{00A0}: \(title)",
                                                   comment: "VoiceOver, montre : choisir quel horaire afficher (élève, groupe, enseignant)"))
                        .accessibilityInputLabels([Text("Afficher"), Text("Changer d’horaire")])
                    } header: {
                        Text("Afficher")
                    }
                }
            }
            .navigationDestination(for: Occurrence.self) { item in
                OccurrenceDetail(item: item, color: palette.color(for: item.tint))
            }
        }
    }

    private func dayTitle(_ day: Date, now: Date) -> String {
        if Calendar.current.isDate(day, inSameDayAs: now) {
            return String(localized: "Aujourd’hui", comment: "En-tête de section : le jour même")
        }
        if Calendar.current.isDateInTomorrow(day) {
            return String(localized: "Demain", comment: "En-tête de section : le lendemain")
        }
        return day.formatted(.dateTime.weekday(.wide).day()).capitalized
    }
}

/// The first item, large: the one glance most people raise their wrist for.
private struct NextCard: View {
    let item: Occurrence
    let color: Color
    let isNow: Bool
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Capsule()
                .fill(color)
                .frame(width: 24, height: 4)
            Text(item.title)
                .font(.title3.weight(.semibold))
                .lineLimit(3)
            if !item.place.isEmpty {
                Label(item.place, systemImage: "mappin.and.ellipse")
                    .font(.body.weight(.medium))
            }
            if isNow {
                Text("Jusqu’à \(SpokenOccurrence.time(item.end))")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                // Fills as the class goes by; the system keeps it live.
                ProgressView(timerInterval: item.start...max(item.start, item.end), countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .tint(color)
            } else {
                Text(caption)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SpokenOccurrence.label(for: item, isNow: isNow, now: now))
    }

    private var caption: String {
        let day = SpokenOccurrence.day(item.start, relativeTo: now)
        return "\(day.prefix(1).uppercased())\(day.dropFirst()), \(item.timeRange)"
    }
}

private struct OccurrenceRow: View {
    let item: Occurrence
    let color: Color
    let now: Date

    var body: some View {
        HStack(spacing: 8) {
            Capsule()
                .fill(color)
                .frame(width: 4)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.headline)
                    .lineLimit(2)
                Text(item.timeRange)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                if !item.place.isEmpty {
                    Text(item.place)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SpokenOccurrence.label(for: item, isNow: false, now: now))
    }
}

private struct OccurrenceDetail: View {
    let item: Occurrence
    let color: Color
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        // A ScrollView, so the Digital Crown scrolls the details.
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(item.title)
                    .font(.title3.bold())
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                fact("clock", item.timeRange, spoken: SpokenOccurrence.range(item))
                fact("hourglass", duration, spoken: duration)
                if !item.place.isEmpty {
                    fact("mappin.and.ellipse", item.place, spoken: item.place)
                }
                fact("calendar", "\(day.prefix(1).uppercased())\(day.dropFirst())", spoken: day)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(item.title)
        // The course colour as a dim wash; plain black with Increase Contrast.
        .containerBackground(
            contrast == .increased ? Color.black.gradient : color.opacity(0.35).gradient,
            for: .navigation)
    }

    private var day: String {
        item.start.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    private var duration: String {
        Week.duration(minutes: Int(item.end.timeIntervalSince(item.start) / 60))
    }

    private func fact(_ symbol: String, _ text: String, spoken: String) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
        }
        .font(.body)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }
}

// MARK: - À remettre

/// The next few assignments, right after the next class: late ones first.
/// Read-only on the wrist; « Tout afficher » opens the full list.
private struct WatchPendingSection: View {
    let pending: [Assignment]
    let palette: Palette
    let now: Date

    private static let shown = 3

    var body: some View {
        Section {
            ForEach(pending.prefix(Self.shown)) { assignment in
                WatchAssignmentLink(assignment: assignment, palette: palette, now: now)
            }
            if pending.count > Self.shown {
                NavigationLink {
                    WatchAssignmentsList()
                } label: {
                    Label("Tout afficher (\(pending.count))", systemImage: "checklist")
                }
                .accessibilityLabel(String(localized: "Tout afficher, \(AssignmentWording.count(pending.count)) à remettre",
                                           comment: "VoiceOver, montre : bouton qui ouvre la liste complète (nombre de travaux)"))
                .accessibilityInputLabels([Text("Tout afficher"), Text("Travaux")])
            }
        } header: {
            Label("À remettre", systemImage: "checklist")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(String(localized: "À remettre, \(AssignmentWording.count(pending.count))",
                                           comment: "VoiceOver, montre : en-tête de section (nombre de travaux)"))
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// Every assignment still to do, grouped by due date (« En retard »,
/// « Aujourd’hui », « Demain »…). Kept current minute by minute, so one due
/// at noon moves to « En retard » on its own.
private struct WatchAssignmentsList: View {
    @Environment(Store.self) private var store

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = context.date
            let sections = store.library.pendingAssignmentSections(at: now)
            let palette = Palette(store.dataset)
            if sections.isEmpty {
                ContentUnavailableView(
                    "Rien à remettre",
                    systemImage: "checkmark.circle",
                    description: Text("Les devoirs et examens se saisissent sur l’iPhone, l’iPad ou le Mac."))
            } else {
                List {
                    ForEach(sections) { section in
                        Section {
                            ForEach(section.assignments) { assignment in
                                WatchAssignmentLink(assignment: assignment, palette: palette, now: now)
                            }
                        } header: {
                            Label(section.period.title, systemImage: section.period.systemImage)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(Text(verbatim: "\(section.period.title), \(AssignmentWording.count(section.assignments.count))"))
                                .accessibilityAddTraits(.isHeader)
                        }
                    }
                }
            }
        }
        .navigationTitle("À remettre")
    }
}

private struct WatchAssignmentLink: View {
    let assignment: Assignment
    let palette: Palette
    let now: Date

    @Environment(Store.self) private var store

    var body: some View {
        let course = store.library.assignmentCourse(assignment.courseID)
        NavigationLink {
            // A ScrollView, so the Digital Crown scrolls long notes.
            ScrollView {
                AssignmentFacts(assignment: assignment, course: course, palette: palette, now: now)
            }
            .navigationTitle(assignment.kind.label)
        } label: {
            PendingAssignmentRow(assignment: assignment, course: course, palette: palette, now: now)
        }
        .accessibilityHint("Affiche le détail.")
        .accessibilityInputLabels([Text(assignment.title)])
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
            if !dataset.groups.isEmpty {
                Section("Groupes") {
                    ForEach(dataset.groups, id: \.self) { row(.group($0), in: dataset) }
                }
            }
            if !dataset.teachers.isEmpty {
                Section("Enseignants") {
                    ForEach(dataset.teachers) { row(.teacher($0.id), in: dataset) }
                }
            }
        }
        .navigationTitle("Afficher")
    }

    private func row(_ scope: Scope, in dataset: Dataset) -> some View {
        let isSelected = store.scope == scope
        return Button {
            store.scope = scope
            dismiss()
        } label: {
            HStack {
                Text(scope.title(in: dataset))
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                }
            }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
