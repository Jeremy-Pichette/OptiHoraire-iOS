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
        let palette = Palette(store.dataset)
        if items.isEmpty {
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
                        Text(isNow ? "En cours" : "À venir")
                    }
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
                if !library.usesAgenda(in: store.mode), !store.dataset.isEmpty {
                    let title = store.scope.title(in: store.dataset)
                    Section {
                        NavigationLink {
                            WatchScopeList()
                        } label: {
                            Label(title, systemImage: "person.2")
                        }
                        .accessibilityLabel("Afficher l’horaire de\u{00A0}: \(title)")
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
        if Calendar.current.isDate(day, inSameDayAs: now) { return "Aujourd’hui" }
        if Calendar.current.isDateInTomorrow(day) { return "Demain" }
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
