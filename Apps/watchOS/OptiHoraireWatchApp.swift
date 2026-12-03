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
                    Section(isNow ? "En cours" : "À venir") {
                        NavigationLink(value: next) {
                            NextCard(item: next, color: palette.color(for: next.tint), isNow: isNow)
                        }
                    }
                }
                let days = Dictionary(grouping: items.dropFirst()) { Calendar.current.startOfDay(for: $0.start) }
                ForEach(days.keys.sorted(), id: \.self) { day in
                    Section(dayTitle(day, now: date)) {
                        ForEach(days[day] ?? []) { item in
                            NavigationLink(value: item) {
                                OccurrenceRow(item: item, color: palette.color(for: item.tint))
                            }
                        }
                    }
                }
                if !library.usesAgenda(in: store.mode), !store.dataset.isEmpty {
                    Section {
                        NavigationLink("Afficher : \(store.scope.title(in: store.dataset))") {
                            WatchScopeList()
                        }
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

private struct NextCard: View {
    let item: Occurrence
    let color: Color
    let isNow: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.title)
                .font(.headline)
                .foregroundStyle(color)
                .lineLimit(2)
            if !item.place.isEmpty {
                Text(item.place)
                    .font(.body.weight(.semibold))
            }
            if isNow {
                Text("Jusqu’à \(item.end.formatted(date: .omitted, time: .shortened))")
                    .foregroundStyle(.secondary)
            } else {
                Text(item.start, style: .relative)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct OccurrenceRow: View {
    let item: Occurrence
    let color: Color

    var body: some View {
        HStack(spacing: 8) {
            Capsule().fill(color).frame(width: 4)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.headline)
                    .lineLimit(2)
                Text(item.timeRange)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct OccurrenceDetail: View {
    let item: Occurrence
    let color: Color

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(item.title)
                    .font(.title3.bold())
                    .foregroundStyle(color)
                Label(item.timeRange, systemImage: "clock")
                if !item.place.isEmpty {
                    Label(item.place, systemImage: "mappin.and.ellipse")
                }
                Label(item.start.formatted(.dateTime.weekday(.wide).day().month(.wide)), systemImage: "calendar")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(item.title)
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
