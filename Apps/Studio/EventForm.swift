import SwiftUI
import OptiKit
import OptiInterface

/// Adds or edits one agenda event. When the event lands on top of another,
/// the overlap policy decides: refuse, ask, or let it through.
struct EventForm: View {
    let isNew: Bool

    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var event: AgendaEvent
    @State private var start: Date
    @State private var end: Date
    @State private var date: Date
    @State private var repeats: Bool
    @State private var calendarChoice: String
    @State private var newCalendar = ""
    @State private var error: String?
    @State private var clashes: [AgendaEvent] = []
    @State private var confirmsDeletion = false
    @State private var attempts = 0

    private static let newCalendarTag = "\u{0}nouveau"

    init(event: AgendaEvent, isNew: Bool) {
        self.isNew = isNew
        let today = Calendar.current.startOfDay(for: .now)
        _event = State(initialValue: event)
        _start = State(initialValue: Self.time(event.startMinute, on: today))
        _end = State(initialValue: Self.time(event.endMinute, on: today))
        _repeats = State(initialValue: event.isWeekly)
        _date = State(initialValue: event.date ?? Self.nextDate(of: event.day))
        _calendarChoice = State(initialValue: event.calendar)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Titre", text: $event.title)
                    TextField("Lieu", text: $event.location)
                }

                Section {
                    Toggle("Chaque semaine", isOn: $repeats.animation(.snappy))
                    if repeats {
                        Picker("Jour", selection: $event.day) {
                            ForEach(0..<7, id: \.self) { Text(Agenda.dayNames[$0]).tag($0) }
                        }
                    } else {
                        DatePicker("Date", selection: $date, displayedComponents: .date)
                    }
                    DatePicker("Début", selection: $start, displayedComponents: .hourAndMinute)
                    DatePicker("Fin", selection: $end, displayedComponents: .hourAndMinute)
                }

                Section {
                    Picker("Calendrier", selection: $calendarChoice) {
                        ForEach(calendars, id: \.self) { name in
                            Text(name).tag(name)
                        }
                        Text("Nouveau calendrier…").tag(Self.newCalendarTag)
                    }
                    if calendarChoice == Self.newCalendarTag {
                        TextField("Nom du calendrier", text: $newCalendar)
                    }
                    Toggle("Peut en chevaucher d’autres", isOn: $event.allowsOverlap)
                } footer: {
                    Text("Pour une période d’étude, un rappel ou tout ce qui peut se superposer sans créer de conflit.")
                }

                Section("Notes") {
                    TextField("Notes", text: $event.notes, axis: .vertical)
                        .lineLimit(3...8)
                }

                if let error {
                    Section {
                        FormError(message: error)
                    }
                }

                if !isNew {
                    Section {
                        Button("Supprimer l’événement", role: .destructive) { confirmsDeletion = true }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(isNew ? "Nouvel événement" : "Événement")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") { attemptSave() }
                }
            }
            .sensoryFeedback(.error, trigger: attempts)
            .confirmationDialog(
                clashTitle,
                isPresented: Binding(get: { !clashes.isEmpty }, set: { if !$0 { clashes = [] } }),
                titleVisibility: .visible
            ) {
                Button("Garder les deux") { save(accepting: clashes) }
                Button("Modifier l’horaire", role: .cancel) {}
            } message: {
                Text(clashes.map { "\($0.title), \($0.timeRange)" }.joined(separator: "\n"))
            }
            .confirmationDialog("Supprimer « \(event.title) » ?", isPresented: $confirmsDeletion, titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) {
                    store.updateAgenda { $0.remove(event.id) }
                    dismiss()
                }
            }
        }
    }

    private var calendars: [String] {
        var names = store.agenda.calendars
        if !event.calendar.isEmpty, !names.contains(event.calendar) {
            names.insert(event.calendar, at: 0)
        }
        return names
    }

    private var clashTitle: String {
        clashes.count == 1
            ? "Cet événement chevauche « \(clashes[0].title) »"
            : "Cet événement en chevauche \(clashes.count) autres"
    }

    // MARK: Saving

    private func finishedEvent() throws(EditError) -> AgendaEvent {
        var result = event
        result.title = result.title.trimmingCharacters(in: .whitespacesAndNewlines)
        result.location = result.location.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.title.isEmpty else { throw EditError("Donnez un titre à l’événement.") }

        result.startMinute = Agenda.minuteOfDay(start)
        result.endMinute = Agenda.minuteOfDay(end)
        guard result.endMinute > result.startMinute else {
            throw EditError("L’événement doit finir après avoir commencé.")
        }

        if repeats {
            result.date = nil
        } else {
            result.date = Calendar.current.startOfDay(for: date)
            result.day = Agenda.dayIndex(of: date)
        }

        if calendarChoice == Self.newCalendarTag {
            let name = newCalendar.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { throw EditError("Nommez le nouveau calendrier.") }
            result.calendar = name
        } else {
            result.calendar = calendarChoice
        }
        if result.calendar != event.calendar || isNew {
            result.colorIndex = store.agenda.colorIndex(forCalendar: result.calendar)
        }
        return result
    }

    private func attemptSave() {
        let candidate: AgendaEvent
        do {
            candidate = try finishedEvent()
        } catch {
            fail(error.message)
            return
        }
        event = candidate

        let book = store.agenda
        let found = book.clashes(with: candidate, among: book.events.filter { $0.id != candidate.id })
        guard !found.isEmpty else {
            save(accepting: [])
            return
        }
        switch book.policy {
        case .allow:
            save(accepting: [])
        case .ask:
            clashes = found
        case .refuse:
            let names = found.map { "« \($0.title) »" }.formatted(.list(type: .and))
            fail("Chevauche \(names). La règle « Refuser » l’empêche : changez l’heure, cochez « Peut en chevaucher d’autres » ou modifiez la règle dans Réglages.")
        }
    }

    private func save(accepting overlaps: [AgendaEvent]) {
        let saved = event
        store.updateAgenda { book in
            book.save(saved)
            for other in overlaps {
                book.acceptedOverlaps.insert(PairKey(saved.id, other.id))
            }
        }
        dismiss()
    }

    private func fail(_ message: String) {
        withAnimation(.snappy) { error = message }
        attempts += 1
    }

    // MARK: Dates

    private static func time(_ minute: Int, on day: Date) -> Date {
        Calendar.current.date(byAdding: .minute, value: minute, to: day) ?? day
    }

    /// The coming date that falls on `day` (0 for Monday).
    private static func nextDate(of day: Int) -> Date {
        let today = Calendar.current.startOfDay(for: .now)
        let offset = (day - Agenda.dayIndex(of: today) + 7) % 7
        return Calendar.current.date(byAdding: .day, value: offset, to: today) ?? today
    }
}
