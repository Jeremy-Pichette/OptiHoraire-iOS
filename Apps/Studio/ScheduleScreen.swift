import SwiftUI
import UniformTypeIdentifiers
import OptiKit
import OptiInterface

struct ScheduleScreen: View {
    @Environment(Store.self) private var store
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(Entitlements.self) private var entitlements

    @AppStorage("presentation") private var presentation = Presentation.week
    @State private var scenarios = ScenarioCoordinator()
    @State private var isGenerating = false
    @State private var selected: Lesson?
    @State private var transfer: Transfer?
    @State private var isImporting = false
    @State private var isConfirmingErase = false
    @State private var alert: String?

    enum Presentation: String, CaseIterable {
        case week, list

        var label: String {
            switch self {
            case .week: String(localized: "Semaine")
            case .list: String(localized: "Liste")
            }
        }
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(store.scope.title(in: store.dataset))
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                // Le sélecteur de portée affiche déjà ce nom à côté.
                .toolbar(removing: .title)
                #endif
                .toolbar { toolbar }
        }
        .focusedSceneValue(\.planningCommands, commands)
        .sheet(isPresented: $isGenerating, onDismiss: store.acknowledgeGeneration) {
            GenerateView()
        }
        .sheet(item: $selected) { lesson in
            LessonSheet(lesson: lesson, color: Palette(store.dataset).color(for: lesson.courseName))
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            importFile(result)
        }
        .fileExporter(
            isPresented: Binding(get: { transfer != nil }, set: { if !$0 { transfer = nil } }),
            document: transfer?.document,
            contentType: transfer?.type ?? .data,
            defaultFilename: transfer?.name
        ) { result in
            if case .failure(let error) = result {
                alert = error.localizedDescription
            }
        }
        .confirmationDialog("Tout effacer\u{00A0}?", isPresented: $isConfirmingErase, titleVisibility: .visible) {
            Button("Effacer les données et l’horaire", role: .destructive) {
                store.eraseEverything()
            }
        } message: {
            Text("Les cours, enseignants, locaux et élèves seront supprimés sur tous vos appareils.")
        }
        .alert("Opération impossible", isPresented: Binding(get: { alert != nil }, set: { if !$0 { alert = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alert ?? "")
        }
        .scenarioPresentations(scenarios)
    }

    /// What the Fichier and Horaire menus do while this screen is in front.
    private var commands: PlanningCommands {
        let exportDesktop: @MainActor @Sendable () -> Void = { self.exportDesktop() }
        let importDesktop: @MainActor @Sendable () -> Void = { self.isImporting = true }
        var commands = PlanningCommands(generate: nil, exportPDF: nil, exportDesktop: exportDesktop, importDesktop: importDesktop)
        let compareScenarios: @MainActor @Sendable () -> Void = {
            self.scenarios.compare(entitlements: self.entitlements)
        }
        commands.compareScenarios = compareScenarios
        if store.canAddScenario {
            let newScenario: @MainActor @Sendable () -> Void = {
                self.scenarios.newFromCurrent(store: self.store, entitlements: self.entitlements)
            }
            commands.newScenario = newScenario
        }
        if !store.dataset.courses.isEmpty {
            let generate: @MainActor @Sendable () -> Void = { self.isGenerating = true }
            commands.generate = generate
        }
        if store.schedule != nil {
            let exportPDF: @MainActor @Sendable () -> Void = { self.exportPDF() }
            commands.exportPDF = exportPDF
        }
        return commands
    }

    @ViewBuilder
    private var content: some View {
        if store.schedule == nil {
            EmptySchedule(hasData: !store.dataset.courses.isEmpty) {
                if store.dataset.courses.isEmpty {
                    store.loadSample()
                } else {
                    isGenerating = true
                }
            }
        } else {
            let lessons = store.lessons()
            let palette = Palette(store.dataset)
            let locked = store.lessons(for: .everyone).filter(\.isLocked)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if store.scenarios.count > 1 {
                        ActiveScenarioLine(name: store.activeScenario.name, count: store.scenarios.count) {
                            scenarios.compare(entitlements: entitlements)
                        }
                    }
                    if store.isScheduleStale {
                        StaleNotice(problems: store.scheduleProblems) { isGenerating = true }
                    }
                    if let schedule = store.schedule {
                        ScheduleSummary(schedule: schedule, dataset: store.dataset)
                    }
                    if !locked.isEmpty {
                        LockedLessonsCard(lessons: locked)
                    }
                    if lessons.isEmpty {
                        Text("Aucune séance pour cette sélection.")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 200)
                    } else if usesList {
                        AgendaList(lessons: lessons, palette: palette, actions: lessonActions) { selected = $0 }
                            .accessibilityIdentifier(ScreenshotID.weekGrid)
                    } else {
                        WeekGrid(lessons: lessons, palette: palette) { selected = $0 }
                            .actions(lessonActions)
                            .accessibilityIdentifier(ScreenshotID.weekGrid)
                    }
                }
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.vertical, 16)
                .frame(maxWidth: 1100)
                .frame(maxWidth: .infinity)
            }
            .animation(reduceMotion ? nil : .smooth, value: lessons)
        }
    }

    private var usesList: Bool {
        sizeClass == .compact && presentation == .list
    }

    /// Verrouiller / Déverrouiller, in each lesson's context menu and
    /// VoiceOver actions.
    private func lessonActions(_ lesson: Lesson) -> [ScheduleAction] {
        let coordinator = scenarios
        return [SessionLock.action(for: lesson, store: store, entitlements: entitlements) { reason in
            coordinator.offer = reason
        }]
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            ScopePicker(store: store)
                .pickerStyle(.menu)
        }
        if sizeClass == .compact, store.schedule != nil {
            ToolbarItem(placement: .principal) {
                Picker("Présentation", selection: $presentation) {
                    ForEach(Presentation.allCases, id: \.self) { Text($0.label) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            // ⌘R comes from the Horaire menu (PlanningMenuCommands).
            Button {
                isGenerating = true
            } label: {
                Label("Générer", systemImage: "wand.and.sparkles")
            }
            .help("Générer l’horaire (⌘R)")
            .accessibilityInputLabels([Text("Générer"), Text("Générer l’horaire")])
            .accessibilityIdentifier(ScreenshotID.generateToolbar)
            .disabled(store.dataset.courses.isEmpty)

            ScenarioMenu(coordinator: scenarios)

            Menu {
                Section {
                    Button("Exporter en PDF…", systemImage: "doc.richtext") { exportPDF() }
                        .disabled(store.schedule == nil)
                    Button("Exporter pour la version de bureau…", systemImage: "square.and.arrow.up") { exportDesktop() }
                    Button("Importer donnees.json…", systemImage: "square.and.arrow.down") { isImporting = true }
                }
                Section {
                    Button("Charger les données d’exemple", systemImage: "sparkles.rectangle.stack") { store.loadSample() }
                    if store.schedule != nil {
                        Button("Retirer l’horaire", systemImage: "calendar.badge.minus") { store.discardSchedule() }
                    }
                    Button("Tout effacer", systemImage: "trash", role: .destructive) { isConfirmingErase = true }
                        .disabled(store.dataset.isEmpty)
                }
            } label: {
                Label("Plus d’options", systemImage: "ellipsis.circle")
            }
            .accessibilityInputLabels([Text("Options"), Text("Plus d’options")])
        }
    }

    // MARK: Files

    private func exportPDF() {
        let palette = Palette(store.dataset)
        let pages = PrintedSchedule.pages(for: store.library)
        guard let data = PrintedSchedule.render(pages, palette: palette) else {
            alert = String(localized: "Le PDF n’a pas pu être créé.")
            return
        }
        transfer = Transfer(document: DataDocument(data: data), type: .pdf, name: String(localized: "Horaire"))
    }

    private func exportDesktop() {
        do {
            transfer = Transfer(document: DataDocument(data: try store.desktopFile()), type: .json, name: "donnees")
        } catch {
            alert = error.localizedDescription
        }
    }

    private func importFile(_ result: Result<URL, any Error>) {
        do {
            let url = try result.get()
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            try store.importDesktopFile(try Data(contentsOf: url))
        } catch {
            alert = error.localizedDescription
        }
    }

    private struct Transfer {
        var document: DataDocument
        var type: UTType
        var name: String
    }
}

// MARK: - Pieces

private struct StaleNotice: View {
    let problems: [String]
    let regenerate: () -> Void

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        VStack(alignment: .leading, spacing: 10) {
            // The orange is on the symbol only: orange text on a pale tint
            // would fall short of 4.5:1.
            Label {
                Text("Les données ont changé depuis la génération")
                    .foregroundStyle(.primary)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
            Text(details)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Régénérer l’horaire", action: regenerate)
                .buttonStyle(.bordered)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(reduceTransparency || contrast == .increased ? 0.18 : 0.1), in: shape)
        .overlay {
            if contrast == .increased {
                shape.strokeBorder(.orange, lineWidth: 1.5)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var details: String {
        var lines = Array(problems.prefix(3))
        if problems.count > 3 {
            lines.append(String(localized: "Et \(problems.count - 3) autres problèmes."))
        }
        return lines.joined(separator: "\n")
    }
}

private struct ScheduleSummary: View {
    let schedule: Schedule
    let dataset: Dataset

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let total = dataset.courses.reduce(0) { $0 + $1.sessions.count }
        let placed = schedule.placements.count
        let gaps = schedule.evaluation.gaps
        // Side by side normally; stacked at accessibility text sizes so no
        // figure is truncated.
        let stacked = dynamicTypeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 0))
        layout {
            stat("\(placed)/\(total)", String(localized: "séances placées"),
                 spoken: String(localized: "\(placed) séances placées sur \(total)"))
            separator(stacked)
            stat(Week.duration(minutes: gaps * Week.minutesPerSlot), String(localized: "d’attente cumulée"),
                 spoken: String(localized: "\(PlanningSpeech.hours(gaps)) d’attente cumulée"))
            separator(stacked)
            stat("\(schedule.evaluation.score)", String(localized: "score · \(schedule.evaluation.priority.label.lowercased())"),
                 spoken: String(localized: "Score \(schedule.evaluation.score), priorité \(schedule.evaluation.priority.label.lowercased())"))
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 8)
        .background(.fill.quinary, in: .rect(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder
    private func separator(_ stacked: Bool) -> some View {
        if stacked {
            Divider().padding(.horizontal)
        } else {
            Divider().frame(height: 36)
        }
    }

    private func stat(_ value: String, _ caption: String, spoken: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.title3.weight(.semibold).monospacedDigit())
                .contentTransition(reduceMotion ? .identity : .numericText())
            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }
}

/// The scenario on display, when there are several.
private struct ActiveScenarioLine: View {
    let name: String
    let count: Int
    let compare: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                label
                Spacer(minLength: 0)
                button
            }
            VStack(alignment: .leading, spacing: 8) {
                label
                button
            }
        }
    }

    /// « 3 scénarios », with the catalog's plural rules.
    private var scenarioCount: String {
        String(localized: "\(count) scénarios")
    }

    private var label: some View {
        Label {
            Text("\(name) · \(scenarioCount)")
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "square.stack.3d.up")
        }
        .font(.subheadline.weight(.medium))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Scénario affiché\u{00A0}: \(name), sur \(scenarioCount)")
    }

    private var button: some View {
        Button("Comparer", systemImage: "tablecells", action: compare)
            .buttonStyle(.bordered)
            .accessibilityLabel("Comparer les scénarios")
            .accessibilityInputLabels([Text("Comparer"), Text("Comparer les scénarios")])
    }
}

/// The week as a list, one section per day: easier to read on a narrow screen.
private struct AgendaList: View {
    let lessons: [Lesson]
    let palette: Palette
    let actions: (Lesson) -> [ScheduleAction]
    let onSelect: (Lesson) -> Void

    /// « Programmation, de 8 h à 9 h 30, B-110, M. Tremblay, verrouillée ».
    private func spokenLabel(for lesson: Lesson) -> String {
        var parts = [
            lesson.courseName,
            PlanningSpeech.range(minutes: lesson.startMinute, to: lesson.endMinute),
            lesson.roomName,
            lesson.teacherName,
        ]
        if lesson.isLocked { parts.append(String(localized: "verrouillée")) }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 18) {
            ForEach(Week.days, id: \.self) { day in
                let todays = lessons.filter { $0.day == day }
                if !todays.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(Week.dayNames[day])
                            .font(.title3.weight(.semibold))
                            .accessibilityAddTraits(.isHeader)
                        ForEach(todays) { lesson in
                            Button { onSelect(lesson) } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    LessonRow(lesson: lesson, color: palette.color(for: lesson.courseName))
                                    if lesson.isLocked {
                                        LockBadge()
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background(.fill.quinary, in: .rect(cornerRadius: 12, style: .continuous))
                                .contentShape(.rect(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(spokenLabel(for: lesson))
                            .accessibilityHint("Affiche le détail de la séance.")
                            .scheduleActions(actions(lesson))
                        }
                    }
                }
            }
        }
    }
}

private struct LessonSheet: View {
    let lesson: Lesson
    let color: Color
    @Environment(\.dismiss) private var dismiss
    @State private var offer: UpgradeReason?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    LessonDetail(lesson: lesson, color: color)
                    LessonLockSection(lesson: lesson) { offer = $0 }
                }
                .padding()
            }
            .upgradeOffer($offer)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Plain bytes handed to the system's save panel.
nonisolated struct DataDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json, .pdf]

    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

// MARK: - Menu bar and keyboard

/// What the menu bar (Mac) and the keyboard shortcut list (iPad) can do on
/// the schedule screen. A `nil` action shows its item disabled.
nonisolated struct PlanningCommands: Sendable {
    var generate: (@MainActor @Sendable () -> Void)?
    var exportPDF: (@MainActor @Sendable () -> Void)?
    var exportDesktop: @MainActor @Sendable () -> Void
    var importDesktop: @MainActor @Sendable () -> Void
    var newScenario: (@MainActor @Sendable () -> Void)? = nil
    var compareScenarios: (@MainActor @Sendable () -> Void)? = nil
}

nonisolated struct PlanningCommandsKey: FocusedValueKey {
    typealias Value = PlanningCommands
}

extension FocusedValues {
    var planningCommands: PlanningCommands? {
        get { self[PlanningCommandsKey.self] }
        set { self[PlanningCommandsKey.self] = newValue }
    }
}

/// Fichier › Nouveau…, Importer, Exporter and a Horaire menu, shared by the
/// iPad and Mac apps. Items follow the screen on display: a data list
/// offers « Nouveau cours », the schedule offers generation and export.
struct PlanningMenuCommands: Commands {
    @FocusedValue(\.planningCommands) private var planning
    @FocusedValue(\.recordCommands) private var records

    var body: some Commands {
        // Only while a data list is on screen, so ⌘N stays free for the
        // agenda’s own « nouvel événement » button elsewhere.
        CommandGroup(replacing: .newItem) {
            if let records {
                Button("\(records.newLabel)…") {
                    records.add?()
                }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(records.add == nil)
            }
        }
        CommandGroup(replacing: .importExport) {
            Button("Importer donnees.json…") {
                planning?.importDesktop()
            }
            .keyboardShortcut("i", modifiers: [.command, .shift])
            .disabled(planning == nil)
            Button("Exporter pour la version de bureau…") {
                planning?.exportDesktop()
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            .disabled(planning == nil)
            Button("Exporter en PDF…") {
                planning?.exportPDF?()
            }
            .disabled(planning?.exportPDF == nil)
        }
        CommandMenu("Horaire") {
            Button("Générer l’horaire…") {
                planning?.generate?()
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(planning?.generate == nil)
            Divider()
            Button("Nouveau scénario depuis l’actuel") {
                planning?.newScenario?()
            }
            .keyboardShortcut("n", modifiers: [.command, .option])
            .disabled(planning?.newScenario == nil)
            Button("Comparer les scénarios…") {
                planning?.compareScenarios?()
            }
            .keyboardShortcut("k", modifiers: [.command, .option])
            .disabled(planning?.compareScenarios == nil)
        }
    }
}

/// Shared spacing for the full-width screens (horaire, emploi du temps).
enum Spacing {
    /// The space between the screen's edges and its content: a little more
    /// than the system's 16 pt, so the grids don't run to the edges.
    static let screenMargin: CGFloat = 20
}
