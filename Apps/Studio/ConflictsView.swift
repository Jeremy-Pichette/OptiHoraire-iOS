import SwiftUI
import OptiKit
import OptiInterface

/// Every overlap still waiting for a decision: keep both, or drop one.
struct ConflictsView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var resolved = 0

    var body: some View {
        let conflicts = store.agenda.conflicts
        NavigationStack {
            Group {
                if conflicts.isEmpty {
                    ContentUnavailableView(
                        "Aucun chevauchement",
                        systemImage: "checkmark.circle",
                        description: Text("Tous les événements ont leur moment."))
                } else {
                    List {
                        ForEach(conflicts) { conflict in
                            Section {
                                EventRow(event: conflict.first, showsDay: true)
                                EventRow(event: conflict.second, showsDay: true)
                                Button("Garder les deux", systemImage: "square.on.square") {
                                    resolve { $0.accept(conflict) }
                                }
                                Button("Retirer « \(conflict.first.title) »", systemImage: "minus.circle", role: .destructive) {
                                    resolve { $0.remove(conflict.first.id) }
                                }
                                Button("Retirer « \(conflict.second.title) »", systemImage: "minus.circle", role: .destructive) {
                                    resolve { $0.remove(conflict.second.id) }
                                }
                            } header: {
                                Text(heading(for: conflict))
                            }
                        }
                    }
                    .animation(.snappy, value: conflicts.map(\.id))
                }
            }
            .navigationTitle("Chevauchements")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                }
            }
            .sensoryFeedback(.success, trigger: resolved)
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 460)
        #endif
    }

    private func resolve(_ change: (inout AgendaBook) -> Void) {
        store.updateAgenda(change)
        resolved += 1
    }

    private func heading(for conflict: AgendaConflict) -> String {
        let start = max(conflict.first.startMinute, conflict.second.startMinute)
        let end = min(conflict.first.endMinute, conflict.second.endMinute)
        let day = conflict.first.date ?? conflict.second.date
        let dayText = day.map { $0.formatted(.dateTime.weekday(.wide).day().month(.wide)) }
            ?? "\(Agenda.dayNames[conflict.first.day]) (chaque semaine)"
        return "\(dayText), \(Agenda.clock(start))–\(Agenda.clock(end))"
    }
}
