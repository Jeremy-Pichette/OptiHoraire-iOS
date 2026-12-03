import SwiftUI
import OptiKit
import OptiInterface

/// What an import would add, and what it would collide with, before
/// anything changes. The overlap policy decides what happens to clashes.
struct ImportPreview: View {
    let pending: PendingImport
    let finished: ([AgendaEvent]) -> Void

    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var excluded: Set<UUID> = []

    init(pending: PendingImport, finished: @escaping ([AgendaEvent]) -> Void) {
        self.pending = pending
        self.finished = finished
        _name = State(initialValue: pending.calendarName)
    }

    private var calendarName: String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? pending.calendarName : trimmed
    }

    var body: some View {
        let policy = store.agenda.policy
        let candidates = store.agenda.preview(pending.events)
        let clashing = candidates.filter { !$0.clashes.isEmpty }.count
        NavigationStack {
            Form {
                Section {
                    TextField("Nom du calendrier", text: $name)
                } footer: {
                    Text(summary)
                }

                if clashing > 0 {
                    Section {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(clashing == 1 ? "1 événement en chevauche un autre" : "\(clashing) événements en chevauchent d’autres")
                                    .font(.headline)
                                Text(policyNote(policy))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(policy == .refuse ? .red : .orange)
                        }
                    }
                }

                Section("Événements") {
                    ForEach(candidates) { candidate in
                        CandidateRow(
                            candidate: candidate,
                            policy: policy,
                            isIncluded: inclusion(of: candidate.id))
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Importer")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ajouter") { commit() }
                        .disabled(excluded.count == pending.events.count)
                }
            }
        }
    }

    private var summary: String {
        let count = pending.events.count
        var text = count == 1 ? "1 événement." : "\(count) événements."
        let weekly = pending.events.filter(\.isWeekly).count
        if weekly > 0 {
            text += weekly == 1 ? " 1 revient chaque semaine." : " \(weekly) reviennent chaque semaine."
        }
        if pending.skipped > 0 {
            text += " \(pending.skipped) laissés de côté (journées entières, annulés ou passés)."
        }
        return text
    }

    private func policyNote(_ policy: OverlapPolicy) -> String {
        switch policy {
        case .refuse: "Avec la règle « Refuser », ils ne seront pas ajoutés. Changez la règle dans Réglages pour les garder."
        case .ask: "Ils seront ajoutés et signalés : vous choisirez ensuite lesquels garder."
        case .allow: "Ils seront ajoutés tels quels."
        }
    }

    private func inclusion(of id: UUID) -> Binding<Bool> {
        Binding {
            !excluded.contains(id)
        } set: { included in
            if included { excluded.remove(id) } else { excluded.insert(id) }
        }
    }

    private func commit() {
        let colorIndex = store.agenda.calendars.contains(calendarName)
            ? store.agenda.colorIndex(forCalendar: calendarName)
            : store.agenda.nextColorIndex
        let events = pending.events
            .filter { !excluded.contains($0.id) }
            .map { event in
                var event = event
                event.calendar = calendarName
                event.colorIndex = colorIndex
                return event
            }
        let refused = store.importEvents(events)
        dismiss()
        finished(refused)
    }
}

private struct CandidateRow: View {
    let candidate: ImportCandidate
    let policy: OverlapPolicy
    @Binding var isIncluded: Bool

    var body: some View {
        Toggle(isOn: $isIncluded) {
            VStack(alignment: .leading, spacing: 4) {
                EventRow(event: candidate.event, showsDay: true)
                if let first = candidate.clashes.first {
                    let others = candidate.clashes.count - 1
                    Label(
                        others > 0 ? "Chevauche « \(first.title) » et \(others) autre(s)" : "Chevauche « \(first.title) »",
                        systemImage: policy == .refuse ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(policy == .refuse ? .red : .orange)
                        .padding(.leading, 14)
                }
            }
        }
    }
}

/// Picks which device calendars to bring in.
struct CalendarChooser: View {
    let chosen: (PendingImport) -> Void

    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var sources: [DeviceCalendars.Source]?
    @State private var selection: Set<String> = []
    @State private var error: String?
    @State private var isLoading = false

    var body: some View {
        NavigationStack {
            Group {
                if let error {
                    ContentUnavailableView("Accès impossible", systemImage: "calendar.badge.exclamationmark", description: Text(error))
                } else if let sources {
                    List(sources, selection: $selection) { source in
                        VStack(alignment: .leading) {
                            Text(source.title)
                            Text(source.account)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .tag(source.id)
                    }
                    #if os(iOS) || os(visionOS)
                    .environment(\.editMode, .constant(.active))
                    #endif
                } else {
                    ProgressView()
                }
            }
            .navigationTitle("Calendriers")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isLoading {
                        ProgressView()
                    } else {
                        Button("Suivant") { load() }
                            .disabled(selection.isEmpty)
                    }
                }
            }
        }
        .task {
            do {
                sources = try await DeviceCalendars.sources()
            } catch {
                self.error = error.localizedDescription
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 420)
        #endif
    }

    private func load() {
        let titles = sources?.filter { selection.contains($0.id) }.map(\.title) ?? []
        let name = titles.count == 1 ? titles[0] : "Calendrier"
        let ids = selection
        let colorIndex = store.agenda.nextColorIndex
        isLoading = true
        Task {
            defer { isLoading = false }
            do {
                let events = try await DeviceCalendars.events(in: ids, calendarName: name, colorIndex: colorIndex)
                guard !events.isEmpty else {
                    error = "Aucun événement à l’horaire dans les \(DeviceCalendars.weeksAhead) prochaines semaines."
                    return
                }
                chosen(PendingImport(events: events, calendarName: name))
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
