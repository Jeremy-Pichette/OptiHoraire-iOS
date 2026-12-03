import SwiftUI
import OptiKit
import OptiInterface

struct SettingsScreen: View {
    @Environment(Store.self) private var store
    @State private var calendarToRemove: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Utilisation", selection: mode) {
                        ForEach(AppMode.allCases, id: \.self) { mode in
                            Label(mode.title, systemImage: mode.systemImage).tag(mode)
                        }
                    }
                    #if !os(macOS)
                    .pickerStyle(.inline)
                    #endif
                    .labelsHidden()
                } header: {
                    Text("Utilisation")
                } footer: {
                    Text(mode.wrappedValue.summary)
                }

                if mode.wrappedValue.includesAgenda {
                    Section {
                        Picker("Quand deux événements se chevauchent", selection: policy) {
                            ForEach(OverlapPolicy.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    } header: {
                        Text("Chevauchements")
                    } footer: {
                        Text(policy.wrappedValue.summary)
                    }

                    if !store.agenda.calendars.isEmpty {
                        Section("Calendriers") {
                            ForEach(store.agenda.calendars, id: \.self) { name in
                                CalendarRow(name: name, isVisible: visibility(of: name)) {
                                    calendarToRemove = name
                                }
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Réglages")
            .confirmationDialog(
                "Retirer le calendrier « \(calendarToRemove ?? "") » ?",
                isPresented: Binding(get: { calendarToRemove != nil }, set: { if !$0 { calendarToRemove = nil } }),
                titleVisibility: .visible
            ) {
                Button("Retirer ses événements", role: .destructive) {
                    if let name = calendarToRemove {
                        store.updateAgenda { $0.removeCalendar(name) }
                    }
                }
            } message: {
                Text("Les événements importés de ce calendrier quittent votre emploi du temps. Le fichier ou le calendrier d’origine n’est pas touché.")
            }
        }
    }

    private var mode: Binding<AppMode> {
        Binding { store.mode ?? .both } set: { store.mode = $0 }
    }

    private var policy: Binding<OverlapPolicy> {
        Binding { store.agenda.policy } set: { value in store.updateAgenda { $0.policy = value } }
    }

    private func visibility(of name: String) -> Binding<Bool> {
        Binding {
            !store.agenda.hiddenCalendars.contains(name)
        } set: { visible in
            store.updateAgenda { book in
                if visible { book.hiddenCalendars.remove(name) } else { book.hiddenCalendars.insert(name) }
            }
        }
    }
}

private struct CalendarRow: View {
    let name: String
    @Binding var isVisible: Bool
    let remove: () -> Void

    @Environment(Store.self) private var store

    var body: some View {
        let count = store.agenda.events.filter { $0.calendar == name }.count
        HStack {
            Toggle(isOn: $isVisible) {
                HStack(spacing: 10) {
                    Circle()
                        .fill(Palette.calendarColor(store.agenda.colorIndex(forCalendar: name)))
                        .frame(width: 10, height: 10)
                    VStack(alignment: .leading) {
                        Text(name)
                        Text(count == 1 ? "1 événement" : "\(count) événements")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Button("Retirer", systemImage: "trash", role: .destructive, action: remove)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
        }
    }
}
