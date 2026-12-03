import SwiftUI
import UniformTypeIdentifiers
import OptiKit
import OptiInterface

struct ScheduleScreen: View {
    @Environment(Store.self) private var store
    @Environment(\.horizontalSizeClass) private var sizeClass

    @AppStorage("presentation") private var presentation = Presentation.week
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
            case .week: "Semaine"
            case .list: "Liste"
            }
        }
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(store.scope.title(in: store.dataset))
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar { toolbar }
        }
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
        .confirmationDialog("Tout effacer ?", isPresented: $isConfirmingErase, titleVisibility: .visible) {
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
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if store.isScheduleStale {
                        StaleNotice(problems: store.scheduleProblems) { isGenerating = true }
                    }
                    if let schedule = store.schedule {
                        ScheduleSummary(schedule: schedule, dataset: store.dataset)
                    }
                    if lessons.isEmpty {
                        Text("Aucune séance pour cette sélection.")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 200)
                    } else if usesList {
                        AgendaList(lessons: lessons, palette: palette) { selected = $0 }
                    } else {
                        WeekGrid(lessons: lessons, palette: palette) { selected = $0 }
                    }
                }
                .padding()
                .frame(maxWidth: 1100)
                .frame(maxWidth: .infinity)
            }
            .animation(.smooth, value: lessons)
        }
    }

    private var usesList: Bool {
        sizeClass == .compact && presentation == .list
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
            Button {
                isGenerating = true
            } label: {
                Label("Générer", systemImage: "wand.and.sparkles")
            }
            .keyboardShortcut("g", modifiers: .command)
            .disabled(store.dataset.courses.isEmpty)

            Menu {
                Section {
                    Button("Exporter en PDF", systemImage: "doc.richtext") { exportPDF() }
                        .disabled(store.schedule == nil)
                    Button("Exporter pour la version de bureau", systemImage: "square.and.arrow.up") { exportDesktop() }
                    Button("Importer donnees.json", systemImage: "square.and.arrow.down") { isImporting = true }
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
                Label("Plus", systemImage: "ellipsis.circle")
            }
        }
    }

    // MARK: Files

    private func exportPDF() {
        let palette = Palette(store.dataset)
        let pages = PrintedSchedule.pages(for: store.library)
        guard let data = PrintedSchedule.render(pages, palette: palette) else {
            alert = "Le PDF n’a pas pu être créé."
            return
        }
        transfer = Transfer(document: DataDocument(data: data), type: .pdf, name: "Horaire")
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

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Les données ont changé depuis la génération", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(.orange)
            Text(problems.prefix(3).joined(separator: "\n"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button("Régénérer l’horaire", action: regenerate)
                .buttonStyle(.bordered)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.1), in: .rect(cornerRadius: 14, style: .continuous))
    }
}

private struct ScheduleSummary: View {
    let schedule: Schedule
    let dataset: Dataset

    var body: some View {
        let total = dataset.courses.reduce(0) { $0 + $1.sessions.count }
        HStack(spacing: 0) {
            stat("\(schedule.placements.count)/\(total)", "séances placées")
            Divider().frame(height: 32)
            stat(Week.duration(minutes: schedule.evaluation.gaps * Week.minutesPerSlot), "d’attente cumulée")
            Divider().frame(height: 32)
            stat("\(schedule.evaluation.score)", "score · \(schedule.evaluation.priority.label.lowercased())")
        }
        .padding(.vertical, 12)
        .background(.fill.quinary, in: .rect(cornerRadius: 14, style: .continuous))
    }

    private func stat(_ value: String, _ caption: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title3.weight(.semibold).monospacedDigit())
                .contentTransition(.numericText())
            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// The week as a list, one section per day: easier to read on a narrow screen.
private struct AgendaList: View {
    let lessons: [Lesson]
    let palette: Palette
    let onSelect: (Lesson) -> Void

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
                                LessonRow(lesson: lesson, color: palette.color(for: lesson.courseName))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(12)
                                    .background(.fill.quinary, in: .rect(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)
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

    var body: some View {
        NavigationStack {
            ScrollView {
                LessonDetail(lesson: lesson, color: color)
                    .padding()
            }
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
