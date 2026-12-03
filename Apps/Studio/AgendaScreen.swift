import SwiftUI
import UniformTypeIdentifiers
import OptiKit
import OptiInterface

/// Events waiting for the user to look them over before they join the agenda.
struct PendingImport: Identifiable {
    let id = UUID()
    var events: [AgendaEvent]
    var calendarName: String
    var skipped = 0
}

/// The personal timetable: one real week at a time, from every calendar the
/// user brought in, with overlaps flagged until they are settled.
struct AgendaScreen: View {
    @Environment(Store.self) private var store
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    @State private var weekStart = Agenda.monday(of: .now)
    @State private var editing: EditedEvent?
    @State private var showsConflicts = false
    @State private var importsFile = false
    @State private var choosesCalendars = false
    @State private var pending: PendingImport?
    /// Held while the calendar chooser closes, then shown.
    @State private var queued: PendingImport?
    @State private var message: String?

    private var isCompact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Emploi du temps")
                .toolbar { toolbar }
        }
        .sheet(item: $editing) { edited in
            EventForm(event: edited.event, isNew: edited.isNew)
        }
        .sheet(isPresented: $showsConflicts) {
            ConflictsView()
        }
        .sheet(isPresented: $choosesCalendars, onDismiss: {
            pending = queued
            queued = nil
        }) {
            CalendarChooser { queued = $0 }
        }
        .sheet(item: $pending) { pending in
            ImportPreview(pending: pending) { refused in
                if !refused.isEmpty {
                    message = refused.count == 1
                        ? "« \(refused[0].title) » n’a pas été ajouté : il chevauche un autre événement."
                        : "\(refused.count) événements n’ont pas été ajoutés : ils chevauchent d’autres événements."
                }
            }
        }
        .fileImporter(isPresented: $importsFile, allowedContentTypes: [.calendarEvent, .data]) { result in
            readCalendarFile(result)
        }
        .alert("Importation", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if store.agenda.isEmpty {
            ContentUnavailableView {
                Label("Aucun événement", systemImage: "calendar.badge.plus")
            } description: {
                Text("Importez l’horaire de votre école, vos calendriers ou un horaire généré, puis ajoutez le reste à la main.")
            } actions: {
                VStack(spacing: 10) {
                    Button("Importer un fichier .ics") { importsFile = true }
                        .buttonStyle(.borderedProminent)
                    if DeviceCalendars.isAvailable {
                        Button("Importer depuis Calendrier") { choosesCalendars = true }
                    }
                    if canUseSchedule {
                        Button("Ajouter l’horaire généré") { addGeneratedSchedule() }
                    }
                    Button("Nouvel événement") { editing = EditedEvent(event: blankEvent(), isNew: true) }
                }
            }
        } else {
            let events = store.agenda.occurrences(inWeekOf: weekStart)
            let conflicts = store.agenda.conflicts
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    weekBar
                    if !conflicts.isEmpty {
                        ConflictBanner(count: conflicts.count) { showsConflicts = true }
                    }
                    if events.isEmpty {
                        Text("Rien cette semaine.")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 160)
                    } else if isCompact {
                        DayList(events: events, weekStart: weekStart, conflicting: conflictIDs(conflicts)) { select($0) }
                    } else {
                        AgendaGrid(events: events, weekStart: weekStart, conflicting: conflictIDs(conflicts)) { select($0) }
                    }
                }
                .padding()
            }
            .animation(.snappy, value: conflicts.count)
        }
    }

    private var weekBar: some View {
        HStack {
            Text(weekTitle)
                .font(.title3.weight(.semibold))
                .contentTransition(.numericText())
            Spacer()
            ControlGroup {
                Button("Semaine précédente", systemImage: "chevron.left") { move(by: -1) }
                    .labelStyle(.iconOnly)
                Button("Aujourd’hui") { withAnimation(.snappy) { weekStart = Agenda.monday(of: .now) } }
                    .disabled(Calendar.current.isDate(weekStart, inSameDayAs: Agenda.monday(of: .now)))
                Button("Semaine suivante", systemImage: "chevron.right") { move(by: 1) }
                    .labelStyle(.iconOnly)
            }
            .fixedSize()
        }
    }

    private var weekTitle: String {
        let end = Calendar.current.date(byAdding: .day, value: 6, to: weekStart) ?? weekStart
        let style = Date.FormatStyle.dateTime.day().month(.abbreviated)
        return "\(weekStart.formatted(style)) – \(end.formatted(style))"
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu("Ajouter", systemImage: "plus") {
                Button("Nouvel événement", systemImage: "square.and.pencil") {
                    editing = EditedEvent(event: blankEvent(), isNew: true)
                }
                .keyboardShortcut("n")
                Section("Importer") {
                    Button("Fichier .ics…", systemImage: "doc.badge.plus") { importsFile = true }
                    if DeviceCalendars.isAvailable {
                        Button("Depuis Calendrier…", systemImage: "calendar") { choosesCalendars = true }
                    }
                    if canUseSchedule {
                        Button("Horaire généré", systemImage: "square.grid.3x3.topleft.filled") { addGeneratedSchedule() }
                    }
                }
            }
        }
        if !store.agenda.calendars.isEmpty {
            ToolbarItem {
                Menu("Calendriers", systemImage: "line.3.horizontal.decrease.circle") {
                    ForEach(store.agenda.calendars, id: \.self) { name in
                        Toggle(name, isOn: visibility(of: name))
                    }
                }
            }
        }
    }

    // MARK: Actions

    private var canUseSchedule: Bool {
        (store.mode?.includesPlanning ?? false) && !store.lessons().isEmpty
    }

    private func conflictIDs(_ conflicts: [AgendaConflict]) -> Set<UUID> {
        Set(conflicts.flatMap { [$0.first.id, $0.second.id] })
    }

    private func select(_ event: AgendaEvent) {
        // Weekly events appear in every week; edit the stored one.
        let stored = store.agenda.events.first { $0.id == event.id } ?? event
        editing = EditedEvent(event: stored, isNew: false)
    }

    private func move(by weeks: Int) {
        withAnimation(.snappy) {
            weekStart = Calendar.current.date(byAdding: .weekOfYear, value: weeks, to: weekStart) ?? weekStart
        }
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

    private func blankEvent() -> AgendaEvent {
        let now = Date.now
        let hour = min(max(Agenda.minuteOfDay(now) / 60 + 1, 8), 20)
        return AgendaEvent(
            title: "",
            day: Agenda.dayIndex(of: now),
            startMinute: hour * 60,
            endMinute: hour * 60 + 60,
            calendar: store.agenda.calendars.first ?? "Personnel",
            colorIndex: store.agenda.calendars.isEmpty ? 0 : store.agenda.colorIndex(forCalendar: store.agenda.calendars[0]))
    }

    private func addGeneratedSchedule() {
        let name = "Horaire — \(store.scope.title(in: store.dataset))"
        let events = store.library.agendaEvents(for: store.scope, calendarName: name, colorIndex: store.agenda.colorIndex(forCalendar: name))
        pending = PendingImport(events: events, calendarName: name)
    }

    private func readCalendarFile(_ result: Result<URL, any Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            let contents = try ICalendar.read(
                data,
                calendarName: url.deletingPathExtension().lastPathComponent,
                colorIndex: store.agenda.nextColorIndex)
            pending = PendingImport(events: contents.events, calendarName: contents.name ?? contents.events[0].calendar, skipped: contents.skipped)
        } catch {
            message = error.localizedDescription
        }
    }
}

struct EditedEvent: Identifiable {
    var event: AgendaEvent
    var isNew: Bool
    var id: UUID { event.id }
}

private struct ConflictBanner: View {
    let count: Int
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title3)
                    .foregroundStyle(.red)
                VStack(alignment: .leading, spacing: 2) {
                    Text(count == 1 ? "1 chevauchement à régler" : "\(count) chevauchements à régler")
                        .font(.headline)
                    Text("Gardez les deux événements ou retirez-en un.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
            .background(.red.opacity(0.1), in: .rect(cornerRadius: 14, style: .continuous))
            .contentShape(.rect(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .transition(.opacity.combined(with: .move(edge: .top)))
    }
}

/// The week as a list, for narrow screens.
private struct DayList: View {
    let events: [AgendaEvent]
    let weekStart: Date
    let conflicting: Set<UUID>
    let select: (AgendaEvent) -> Void

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 20) {
            ForEach(0..<7, id: \.self) { day in
                let todays = events.filter { $0.day == day }
                if !todays.isEmpty {
                    let date = Calendar.current.date(byAdding: .day, value: day, to: weekStart) ?? weekStart
                    VStack(alignment: .leading, spacing: 8) {
                        Text(date.formatted(.dateTime.weekday(.wide).day().month(.wide)).capitalized)
                            .font(.headline)
                            .foregroundStyle(Calendar.current.isDateInToday(date) ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                            .accessibilityAddTraits(.isHeader)
                        ForEach(todays) { event in
                            Button { select(event) } label: {
                                HStack {
                                    EventRow(event: event)
                                    Spacer(minLength: 0)
                                    if conflicting.contains(event.id) {
                                        Image(systemName: "exclamationmark.triangle.fill")
                                            .foregroundStyle(.red)
                                            .accessibilityLabel("En conflit")
                                    }
                                }
                                .padding(12)
                                .background(.background.secondary, in: .rect(cornerRadius: 12, style: .continuous))
                                .contentShape(.rect(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
}
