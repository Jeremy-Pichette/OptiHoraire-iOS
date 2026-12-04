import SwiftUI
import OptiKit
import OptiInterface

/// Every overlap still waiting for a decision: keep both, or drop one.
/// Dropping an event asks first; keeping both does not.
struct ConflictsView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var eventToRemove: AgendaEvent?

    var body: some View {
        let conflicts = store.agenda.conflicts
        NavigationStack {
            content(conflicts)
            .navigationTitle("Chevauchements")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                }
            }
            // Once, when the last overlap is settled.
            .haptic(.success, trigger: conflicts.count, when: { (old: Int, new: Int) in old > 0 && new == 0 })
            .confirmationDialog(
                removalTitle,
                isPresented: Binding(get: { eventToRemove != nil }, set: { if !$0 { eventToRemove = nil } }),
                titleVisibility: .visible,
                presenting: eventToRemove
            ) { event in
                Button("Retirer", role: .destructive) {
                    resolve { $0.remove(event.id) }
                }
            } message: { event in
                Text(removalMessage(for: event))
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 460)
        #endif
    }

    @ViewBuilder
    private func content(_ conflicts: [AgendaConflict]) -> some View {
        if conflicts.isEmpty {
            ContentUnavailableView(
                "Aucun chevauchement",
                systemImage: "checkmark.circle",
                description: Text("Tous les événements ont leur moment."))
        } else {
            conflictList(conflicts)
        }
    }

    private func conflictList(_ conflicts: [AgendaConflict]) -> some View {
        List {
            ForEach(conflicts) { conflict in
                Section {
                    eventRow(conflict.first)
                    eventRow(conflict.second)
                    Button("Garder les deux", systemImage: "square.on.square") {
                        resolve { $0.accept(conflict) }
                    }
                    Button("Retirer « \(conflict.first.title) »", systemImage: "minus.circle", role: .destructive) {
                        eventToRemove = conflict.first
                    }
                    Button("Retirer « \(conflict.second.title) »", systemImage: "minus.circle", role: .destructive) {
                        eventToRemove = conflict.second
                    }
                } header: {
                    Text(heading(for: conflict))
                        .accessibilityLabel(spokenHeading(for: conflict))
                        .accessibilityAddTraits(.isHeader)
                }
            }
        }
        .animation(reduceMotion ? .linear(duration: 0.15) : .snappy, value: conflicts.map(\.id))
    }

    private var removalTitle: String {
        let title = eventToRemove?.title ?? ""
        return String(localized: "Retirer « \(title) »\u{00A0}?")
    }

    private func removalMessage(for event: AgendaEvent) -> String {
        event.isWeekly
            ? String(localized: "Il revient chaque semaine : il disparaîtra de toutes les semaines.")
            : String(localized: "L’événement quitte votre emploi du temps.")
    }

    private func eventRow(_ event: AgendaEvent) -> some View {
        EventRow(event: event, showsDay: true)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Spoken.event(event, showsDay: true))
    }

    private func resolve(_ change: (inout AgendaBook) -> Void) {
        store.updateAgenda(change)
        let left = store.agenda.conflicts.count
        let message = left == 0
            ? String(localized: "Tous les chevauchements sont réglés.")
            : String(localized: "Chevauchement réglé. Il en reste \(left).")
        Spoken.announce(message)
    }

    private func overlap(of conflict: AgendaConflict) -> (start: Int, end: Int, day: String) {
        let start = max(conflict.first.startMinute, conflict.second.startMinute)
        let end = min(conflict.first.endMinute, conflict.second.endMinute)
        let date = conflict.first.date ?? conflict.second.date
        let day = date.map { $0.formatted(.dateTime.weekday(.wide).day().month(.wide)) }
            ?? String(localized: "\(Agenda.dayNames[conflict.first.day]) (chaque semaine)")
        return (start, end, day)
    }

    private func heading(for conflict: AgendaConflict) -> String {
        let span = overlap(of: conflict)
        return "\(span.day), \(Spoken.time(span.start))–\(Spoken.time(span.end))"
    }

    private func spokenHeading(for conflict: AgendaConflict) -> String {
        let span = overlap(of: conflict)
        return String(localized: "Chevauchement \(span.day), \(Spoken.range(span.start, span.end))")
    }
}
