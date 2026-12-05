import SwiftUI
import UniformTypeIdentifiers
import OptiKit
import OptiInterface

/// Events waiting for the user to look them over before they join the agenda.
struct PendingImport: Identifiable {
    /// D’où viennent les événements : décide ce qu’OptiHoraire Plus couvre.
    enum Origin {
        /// Un fichier .ics : gratuit, un calendrier importé à la fois.
        case file
        /// Les calendriers de l’appareil (`Capability.deviceCalendars`).
        case deviceCalendars
        /// L’horaire généré (`Capability.agendaFromSchedule`).
        case generatedSchedule
    }

    let id = UUID()
    var events: [AgendaEvent]
    var calendarName: String
    var skipped = 0
    var origin = Origin.file
}

/// The personal timetable: one real week at a time, from every calendar the
/// user brought in, with overlaps flagged until they are settled.
///
/// The week shows as a grid on wide screens and as a list of days on narrow
/// ones, at the accessibility text sizes, and by default with VoiceOver.
/// Weeks change with the arrows, ⌘← ⌘→ and ⌘T, or a horizontal swipe.
struct AgendaScreen: View {
    enum Layout: String, CaseIterable {
        case grid, list

        var title: String {
            switch self {
            case .grid: String(localized: "Semaine")
            case .list: String(localized: "Liste")
            }
        }

        var systemImage: String {
            switch self {
            case .grid: "calendar.day.timeline.left"
            case .list: "list.bullet"
            }
        }
    }

    @Environment(Store.self) private var store
    @Environment(Entitlements.self) private var entitlements
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    /// What the user picked on a wide screen; nil until they pick.
    @AppStorage("agendaLayout") private var chosenLayout: Layout?
    @State private var weekStart = Agenda.monday(of: .now)
    /// Which side the next week comes from: -1 earlier, 1 later.
    @State private var direction = 0
    /// Whether the last change came from a swipe, the one case where the
    /// week slides; buttons and shortcuts only cross-fade.
    @State private var slides = false
    @State private var editing: EditedEvent?
    @State private var eventToDelete: AgendaEvent?
    @State private var showsConflicts = false
    @State private var importsFile = false
    @State private var choosesCalendars = false
    @State private var pending: PendingImport?
    /// Held while the calendar chooser closes, then shown.
    @State private var queued: PendingImport?
    @State private var message: String?
    @State private var offer: UpgradeReason?
    @Namespace private var rotor

    private var isCompact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    /// The list is the only layout that fits a narrow screen or very large
    /// text; elsewhere the user decides, with the list first for VoiceOver.
    private var canChooseLayout: Bool { !isCompact && !typeSize.isAccessibilitySize }

    private var layout: Layout {
        guard canChooseLayout else { return .list }
        return chosenLayout ?? (voiceOver ? .list : .grid)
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
                        ? String(localized: "« \(refused[0].title) » n’a pas été ajouté : il chevauche un autre événement.")
                        : String(localized: "\(refused.count) événements n’ont pas été ajoutés : ils chevauchent d’autres événements.")
                }
            }
        }
        .fileImporter(isPresented: $importsFile, allowedContentTypes: [.calendarEvent, .data]) { result in
            readCalendarFile(result)
        }
        .upgradeOffer($offer)
        .alert("Importation", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
        .confirmationDialog(
            "Supprimer « \(eventToDelete?.title ?? "") » ?",
            isPresented: Binding(get: { eventToDelete != nil }, set: { if !$0 { eventToDelete = nil } }),
            titleVisibility: .visible,
            presenting: eventToDelete
        ) { event in
            Button("Supprimer", role: .destructive) { delete(event) }
        } message: { event in
            Text(event.isWeekly
                 ? String(localized: "Il revient chaque semaine : il disparaîtra de toutes les semaines.")
                 : String(localized: "L’événement quitte votre emploi du temps."))
        }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if store.agenda.isEmpty {
            emptyAgenda
        } else {
            let events = store.agenda.occurrences(inWeekOf: weekStart)
            let conflicts = store.agenda.conflicts
            let conflicting = Set(conflicts.flatMap { [$0.first.id, $0.second.id] })
            Group {
                switch layout {
                case .grid:
                    weekGrid(events: events, conflicting: conflicting, conflictCount: conflicts.count)
                case .list:
                    weekList(events: events, conflicting: conflicting, conflictCount: conflicts.count)
                }
            }
            .animation(reduceMotion ? .linear(duration: 0.15) : .snappy, value: conflicts.count)
            #if os(visionOS)
            .ornament(attachmentAnchor: .scene(.bottom), contentAlignment: .top) {
                weekControls
                    .padding(12)
                    .glassBackgroundEffect()
            }
            #endif
        }
    }

    private var emptyAgenda: some View {
        ContentUnavailableView {
            Label("Aucun événement", systemImage: "calendar.badge.plus")
        } description: {
            Text("Importez l’horaire de votre école, vos calendriers ou un horaire généré, puis ajoutez le reste à la main.")
        } actions: {
            VStack(spacing: 10) {
                Button("Importer un fichier .ics") { importsFile = true }
                    .buttonStyle(.borderedProminent)
                if DeviceCalendars.isAvailable {
                    Button(lockedTitle(String(localized: "Importer depuis Calendrier"), .deviceCalendars)) { openDeviceCalendars() }
                }
                if canUseSchedule {
                    Button(lockedTitle(String(localized: "Ajouter l’horaire généré"), .agendaFromSchedule)) { addGeneratedSchedule() }
                }
                Button("Nouvel événement") { newEvent() }
            }
        }
    }

    /// The grid scrolls vertically; a horizontal swipe anywhere changes week.
    private func weekGrid(events: [AgendaEvent], conflicting: Set<UUID>, conflictCount: Int) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                weekBar
                if conflictCount > 0 {
                    ConflictBanner(count: conflictCount, inList: false) { showsConflicts = true }
                        .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.opacity.combined(with: .move(edge: .top)))
                }
                Group {
                    if events.isEmpty {
                        emptyWeek
                    } else {
                        AgendaGrid(events: events, weekStart: weekStart, conflicting: conflicting) { select($0) }
                    }
                }
                .id(weekStart)
                .transition(weekTransition)
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.vertical, 16)
        }
        .accessibilityIdentifier(ScreenshotID.agendaContent)
        #if os(iOS)
        .simultaneousGesture(weekSwipe)
        #endif
    }

    /// Days as sections, so VoiceOver's headings rotor jumps from day to
    /// day. Rows keep their own swipe actions, so the week swipe lives on
    /// the week bar only.
    private func weekList(events: [AgendaEvent], conflicting: Set<UUID>, conflictCount: Int) -> some View {
        List {
            Section {
                weekBar
                    #if os(iOS)
                    .contentShape(.rect)
                    .simultaneousGesture(weekSwipe)
                    #endif
                if conflictCount > 0 {
                    ConflictBanner(count: conflictCount, inList: true) { showsConflicts = true }
                }
            }
            if events.isEmpty {
                Section { emptyWeek }
            } else {
                ForEach(0..<7, id: \.self) { day in
                    let todays = events.filter { $0.day == day }
                    if !todays.isEmpty {
                        Section {
                            ForEach(todays) { event in
                                row(event, isConflicting: conflicting.contains(event.id))
                            }
                        } header: {
                            dayHeader(day)
                        }
                    }
                }
            }
        }
        .accessibilityIdentifier(ScreenshotID.agendaContent)
        // Jumps between the events that overlap, wherever they are in the week.
        .accessibilityRotor("Chevauchements") {
            ForEach(events.filter { conflicting.contains($0.id) }) { event in
                AccessibilityRotorEntry(Text(event.title), id: event.id, in: rotor)
            }
        }
    }

    private func dayHeader(_ day: Int) -> some View {
        let date = Calendar.current.date(byAdding: .day, value: day, to: weekStart) ?? weekStart
        let isToday = Calendar.current.isDateInToday(date)
        let title = date.formatted(.dateTime.weekday(.wide).day().month(.wide)).capitalized
        // "Aujourd’hui" is written out, not only tinted.
        return HStack(spacing: 6) {
            Text(title)
            if isToday {
                Text("Aujourd’hui")
                    .fontWeight(.semibold)
                    .foregroundStyle(.tint)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func row(_ event: AgendaEvent, isConflicting: Bool) -> some View {
        Button { select(event) } label: {
            HStack {
                EventRow(event: event)
                Spacer(minLength: 0)
                if isConflicting {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }
            .contentShape(.rect)
        }
        .foregroundStyle(.primary)
        .accessibilityLabel(Spoken.event(event, isConflicting: isConflicting))
        .accessibilityHint("Ouvre l’événement pour le modifier.")
        .accessibilityInputLabels([Text(event.title)])
        .accessibilityRotorEntry(id: event.id, in: rotor)
        .contextMenu {
            Button("Modifier…", systemImage: "pencil") { select(event) }
            if isConflicting {
                Button("Voir les chevauchements", systemImage: "exclamationmark.triangle") { showsConflicts = true }
            }
            Divider()
            Button("Supprimer…", systemImage: "trash", role: .destructive) { eventToDelete = stored(event) }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            // Not a destructive role: the row stays put until the
            // confirmation is answered.
            Button("Supprimer", systemImage: "trash") { eventToDelete = stored(event) }
                .tint(.red)
            Button("Modifier", systemImage: "pencil") { select(event) }
        }
        .swipeActions(edge: .leading) {
            if isConflicting {
                Button("Chevauchements", systemImage: "exclamationmark.triangle") { showsConflicts = true }
                    .tint(.orange)
            }
        }
    }

    private var emptyWeek: some View {
        ContentUnavailableView {
            Label("Rien cette semaine", systemImage: "calendar")
        } description: {
            Text("Changez de semaine ou ajoutez un événement.")
        }
        .frame(maxWidth: .infinity, minHeight: 160)
    }

    // MARK: Week navigation

    /// Title and arrows side by side when they fit, stacked otherwise.
    private var weekBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                weekHeading
                Spacer()
                inlineControls
            }
            VStack(alignment: .leading, spacing: 12) {
                weekHeading
                inlineControls
            }
        }
    }

    private var weekHeading: some View {
        Text(weekTitle)
            .font(.title3.weight(.semibold))
            .contentTransition(reduceMotion ? .opacity : .numericText())
            .accessibilityLabel(spokenWeek(weekStart))
            .accessibilityAddTraits(.isHeader)
    }

    /// On Vision Pro the arrows live in an ornament under the window.
    @ViewBuilder
    private var inlineControls: some View {
        #if os(visionOS)
        EmptyView()
        #else
        weekControls
        #endif
    }

    private var weekControls: some View {
        HStack(spacing: 8) {
            Button("Semaine précédente", systemImage: "chevron.left") { move(by: -1) }
                .labelStyle(.iconOnly)
                .keyboardShortcut(.leftArrow, modifiers: .command)
                .help("Semaine précédente (⌘←)")
                .accessibilityInputLabels([Text("Semaine précédente"), Text("Précédente")])
            Button("Aujourd’hui") { goToToday() }
                .keyboardShortcut("t", modifiers: .command)
                .disabled(isThisWeek)
                .help("Revenir à la semaine en cours (⌘T)")
            Button("Semaine suivante", systemImage: "chevron.right") { move(by: 1) }
                .labelStyle(.iconOnly)
                .keyboardShortcut(.rightArrow, modifiers: .command)
                .help("Semaine suivante (⌘→)")
                .accessibilityInputLabels([Text("Semaine suivante"), Text("Suivante")])
        }
        .buttonStyle(.bordered)
        #if !os(macOS)
        .controlSize(.large)
        #endif
        .fixedSize()
    }

    #if os(iOS)
    /// A deliberate horizontal flick: mostly sideways, and far enough once
    /// its momentum is counted.
    private var weekSwipe: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { value in
                let width = value.translation.width
                guard abs(width) > abs(value.translation.height) * 1.5,
                      abs(value.predictedEndTranslation.width) > 90 else { return }
                move(by: width < 0 ? 1 : -1, swiped: true)
            }
    }
    #endif

    /// Slides in the swipe's direction; everything else cross-fades, and
    /// Reduce Motion always cross-fades.
    private var weekTransition: AnyTransition {
        guard slides, !reduceMotion else { return AnyTransition.opacity }
        return AnyTransition.push(from: direction > 0 ? .trailing : .leading)
    }

    private var isThisWeek: Bool {
        Calendar.current.isDate(weekStart, inSameDayAs: Agenda.monday(of: .now))
    }

    private var weekTitle: String {
        let end = Calendar.current.date(byAdding: .day, value: 6, to: weekStart) ?? weekStart
        let style = Date.FormatStyle.dateTime.day().month(.abbreviated)
        return "\(weekStart.formatted(style)) – \(end.formatted(style))"
    }

    private func spokenWeek(_ start: Date) -> String {
        let end = Calendar.current.date(byAdding: .day, value: 6, to: start) ?? start
        let style = Date.FormatStyle.dateTime.day().month(.wide)
        return String(localized: "Semaine du \(start.formatted(style)) au \(end.formatted(style))")
    }

    private func move(by weeks: Int, swiped: Bool = false) {
        let target = Calendar.current.date(byAdding: .weekOfYear, value: weeks, to: weekStart) ?? weekStart
        show(week: target, direction: weeks, swiped: swiped)
    }

    private func goToToday() {
        let target = Agenda.monday(of: .now)
        show(week: target, direction: target > weekStart ? 1 : -1, swiped: false)
    }

    private func show(week: Date, direction: Int, swiped: Bool) {
        guard week != weekStart else { return }
        self.direction = direction
        slides = swiped
        let animation: Animation = swiped && !reduceMotion
            ? .spring(duration: 0.35, bounce: 0)
            : .easeOut(duration: 0.15)
        withAnimation(animation) { weekStart = week }
        Spoken.announce(spokenWeek(week))
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button("Nouvel événement", systemImage: "plus") { newEvent() }
                .keyboardShortcut("n", modifiers: .command)
                .help("Nouvel événement (⌘N)")
        }
        ToolbarItem {
            Menu("Importer", systemImage: "square.and.arrow.down") {
                Button("Fichier .ics…", systemImage: "doc.badge.plus") { importsFile = true }
                    .keyboardShortcut("o", modifiers: .command)
                if DeviceCalendars.isAvailable {
                    Button(lockedTitle(String(localized: "Depuis Calendrier…"), .deviceCalendars), systemImage: "calendar") { openDeviceCalendars() }
                }
                if canUseSchedule {
                    Button(lockedTitle(String(localized: "Horaire généré"), .agendaFromSchedule), systemImage: "square.grid.3x3.topleft.filled") { addGeneratedSchedule() }
                }
            }
            .help("Importer des événements")
        }
        if canChooseLayout || !store.agenda.calendars.isEmpty {
            ToolbarItem {
                Menu("Affichage", systemImage: "line.3.horizontal.decrease.circle") {
                    if canChooseLayout {
                        Picker("Disposition", selection: layoutChoice) {
                            ForEach(Layout.allCases, id: \.self) { layout in
                                Label(layout.title, systemImage: layout.systemImage).tag(layout)
                            }
                        }
                        .pickerStyle(.inline)
                    }
                    if !store.agenda.calendars.isEmpty {
                        Section("Calendriers") {
                            ForEach(store.agenda.calendars, id: \.self) { name in
                                Toggle(name, isOn: visibility(of: name))
                            }
                        }
                    }
                }
                .help("Disposition et calendriers affichés")
            }
        }
    }

    private var layoutChoice: Binding<Layout> {
        Binding { layout } set: { chosenLayout = $0 }
    }

    // MARK: Actions

    private var canUseSchedule: Bool {
        (store.mode?.includesPlanning ?? false) && !store.lessons().isEmpty
    }

    /// « Depuis Calendrier… (Plus) » tant que le niveau manque : la mention
    /// est dans le titre, lue par VoiceOver et visible dans les menus.
    private func lockedTitle(_ title: String, _ capability: Capability) -> String {
        entitlements.allows(capability) ? title : "\(title) (\(capability.minimumTier == .pro ? "Pro" : "Plus"))"
    }

    /// Les calendriers de l’appareil demandent un abonnement ; l’import
    /// d’un fichier .ics reste gratuit.
    private func openDeviceCalendars() {
        if entitlements.allows(.deviceCalendars) {
            choosesCalendars = true
        } else {
            offer = .capability(.deviceCalendars)
        }
    }

    /// Weekly events appear in every week; edits go to the stored one.
    private func stored(_ event: AgendaEvent) -> AgendaEvent {
        store.agenda.events.first { $0.id == event.id } ?? event
    }

    private func select(_ event: AgendaEvent) {
        editing = EditedEvent(event: stored(event), isNew: false)
    }

    private func newEvent() {
        editing = EditedEvent(event: blankEvent(), isNew: true)
    }

    private func delete(_ event: AgendaEvent) {
        store.updateAgenda { $0.remove(event.id) }
        Spoken.announce(String(localized: "« \(event.title) » supprimé."))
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
            calendar: store.agenda.calendars.first ?? PlanLimits.personalCalendarName,
            colorIndex: store.agenda.calendars.isEmpty ? 0 : store.agenda.colorIndex(forCalendar: store.agenda.calendars[0]))
    }

    private func addGeneratedSchedule() {
        guard entitlements.allows(.agendaFromSchedule) else {
            offer = .capability(.agendaFromSchedule)
            return
        }
        let name = String(localized: "Horaire — \(store.scope.title(in: store.dataset))")
        let events = store.library.agendaEvents(for: store.scope, calendarName: name, colorIndex: store.agenda.colorIndex(forCalendar: name))
        guard !events.isEmpty else {
            message = String(localized: "L’horaire généré ne contient aucun cours à ajouter.")
            return
        }
        pending = PendingImport(events: events, calendarName: name, origin: .generatedSchedule)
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
            guard let first = contents.events.first else {
                message = String(localized: "Ce fichier ne contient aucun événement à ajouter.")
                return
            }
            pending = PendingImport(events: contents.events, calendarName: contents.name ?? first.calendar, skipped: contents.skipped)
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

/// Points to the overlaps still waiting for a decision. A triangle and the
/// words carry the warning; the red is extra.
private struct ConflictBanner: View {
    let count: Int
    let inList: Bool
    let open: () -> Void

    @Environment(\.colorSchemeContrast) private var contrast

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 14, style: .continuous) }

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title3)
                    .foregroundStyle(.red)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(count) chevauchements à régler")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text("Gardez les deux événements ou retirez-en un.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(inList ? 0 : 14)
            .background {
                if !inList {
                    shape.fill(.red.opacity(contrast == .increased ? 0.16 : 0.1))
                }
            }
            .overlay {
                if !inList, contrast == .increased {
                    shape.strokeBorder(.red, lineWidth: 1)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        #if os(iOS) || os(visionOS)
        .hoverEffect(.highlight)
        #endif
        .accessibilityElement(children: .combine)
        .accessibilityHint("Ouvre la liste des chevauchements.")
        .accessibilityInputLabels([Text("Chevauchements")])
        .accessibilityIdentifier(ScreenshotID.conflictBanner)
        .keyboardShortcut("k", modifiers: [.command, .shift])
    }
}
