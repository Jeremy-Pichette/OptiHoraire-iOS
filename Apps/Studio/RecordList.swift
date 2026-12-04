import SwiftUI
import OptiKit
import OptiInterface

/// A record being created or edited in a sheet.
struct Draft<Record>: Identifiable {
    let id = UUID()
    var record: Record
    var isNew: Bool
}

/// Something a list can be filtered and sorted on.
protocol Searchable {
    var searchableText: String { get }
    var sortName: String { get }
}

extension Course: Searchable {
    var searchableText: String { "\(id) \(name) \(groups.joined(separator: " "))" }
    var sortName: String { name }
}

extension Teacher: Searchable {
    var searchableText: String { "\(id) \(name)" }
    var sortName: String { name }
}

extension Room: Searchable {
    var searchableText: String { "\(id) \(name) \(kind.label)" }
    var sortName: String { name }
}

extension Student: Searchable {
    var searchableText: String { "\(id) \(name)" }
    var sortName: String { name }
}

/// How a data list is ordered.
enum RecordSort: String, CaseIterable, Identifiable {
    case name, identifier

    var id: Self { self }

    var label: String {
        switch self {
        case .name: String(localized: "Nom")
        case .identifier: String(localized: "Identifiant")
        }
    }
}

/// What the menu bar (Mac) and the keyboard shortcut list (iPad) can do in
/// the data list on screen.
nonisolated struct RecordCommands: Sendable {
    var newLabel: String
    var add: (@MainActor @Sendable () -> Void)?
}

extension FocusedValues {
    var recordCommands: RecordCommands? {
        get { self[RecordCommandsKey.self] }
        set { self[RecordCommandsKey.self] = newValue }
    }
}

nonisolated struct RecordCommandsKey: FocusedValueKey {
    typealias Value = RecordCommands
}

/// The list screen shared by courses, teachers, rooms and students: search,
/// sort, sections, swipe and context menus, multiple selection (Edit on
/// iPhone and iPad, Shift/Command-click on Mac) and deletion from the
/// keyboard.
struct RecordList<Record: Identifiable & Searchable, Row: View, Editor: View>: View where Record.ID == String {
    let title: String
    /// « Nouveau cours », « Nouvel élève »: the add button and menu item.
    let newLabel: String
    let symbol: String
    let emptyMessage: String
    let records: [Record]
    var addBlockedReason: String?
    /// Limite du niveau en cours (les cours) : une fois atteinte, le bouton
    /// d’ajout ouvre l’offre au niveau qui suffit et la liste l’explique.
    var limit: RecordLimit?
    /// Groups rows under headers; without it, rows sorted by name are
    /// grouped by initial, as in Contacts.
    var section: ((Record) -> String)?
    let blank: () -> Record
    @ViewBuilder let row: (Record) -> Row
    @ViewBuilder let editor: (Draft<Record>) -> Editor
    let delete: (Record) throws -> Void

    @State private var draft: Draft<Record>?
    @State private var searchText = ""
    @State private var alert: String?
    @State private var sort = RecordSort.name
    @State private var selection = Set<String>()
    @State private var pendingDeletion = Set<String>()
    @State private var offer: UpgradeReason?
    #if !os(macOS)
    @State private var editMode = EditMode.inactive
    #endif

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(Entitlements.self) private var entitlements

    private struct RecordSection: Identifiable {
        var id: String
        var title: String?
        var records: [Record]
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(title)
                .toolbar { toolbar }
                .modifier(DataSectionTitleMenu())
                .sheet(item: $draft) { draft in
                    editor(draft)
                }
                .upgradeOffer($offer)
                .alert("Suppression impossible", isPresented: Binding(get: { alert != nil }, set: { if !$0 { alert = nil } })) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(alert ?? "")
                }
                .confirmationDialog(
                    "Supprimer \(pendingDeletion.count) éléments\u{00A0}?",
                    isPresented: Binding(get: { !pendingDeletion.isEmpty }, set: { if !$0 { pendingDeletion = [] } }),
                    titleVisibility: .visible
                ) {
                    Button("Supprimer", role: .destructive) {
                        remove(pendingDeletion)
                    }
                } message: {
                    Text("Cette suppression est définitive.")
                }
                .focusedSceneValue(\.recordCommands, commands)
        }
    }

    /// What Fichier › Nouveau does while this list is in front.
    private var commands: RecordCommands {
        var commands = RecordCommands(newLabel: newLabel, add: nil)
        if addBlockedReason == nil {
            let add: @MainActor @Sendable () -> Void = { self.add() }
            commands.add = add
        }
        return commands
    }

    @ViewBuilder
    private var content: some View {
        if records.isEmpty {
            ContentUnavailableView {
                Label("Aucun élément", systemImage: symbol)
            } description: {
                Text(addBlockedReason ?? emptyMessage)
            } actions: {
                if addBlockedReason == nil {
                    Button(newLabel, action: add)
                        .buttonStyle(.borderedProminent)
                }
            }
        } else {
            let groups = sections
            List(selection: $selection) {
                if isAtLimit, let limit {
                    Section {
                        PlusNotice(reason: limit.reason(count: records.count)) {
                            offer = limit.reason(count: records.count)
                        }
                    }
                }
                ForEach(groups) { section in
                    Section {
                        ForEach(section.records) { record in
                            rowView(record)
                        }
                    } header: {
                        if let title = section.title {
                            Text(title)
                        }
                    }
                }
            }
            .contextMenu(forSelectionType: String.self) { ids in
                menu(for: ids)
            } primaryAction: { ids in
                if ids.count == 1, let id = ids.first, let record = record(id) {
                    open(record)
                }
            }
            .searchable(text: $searchText, prompt: "Rechercher")
            .overlay {
                if groups.allSatisfy(\.records.isEmpty) {
                    ContentUnavailableView.search(text: searchText)
                }
            }
            #if os(macOS)
            .onDeleteCommand {
                requestDelete(selection)
            }
            #else
            .environment(\.editMode, $editMode)
            #endif
        }
    }

    private func rowView(_ record: Record) -> some View {
        row(record)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .accessibilityElement(children: .combine)
            .accessibilityAction(named: "Modifier") { open(record) }
            .swipeActions {
                Button("Supprimer", systemImage: "trash", role: .destructive) {
                    remove([record.id])
                }
            }
    }

    @ViewBuilder
    private func menu(for ids: Set<String>) -> some View {
        if ids.count == 1, let id = ids.first, let record = record(id) {
            Button("Modifier", systemImage: "pencil") { open(record) }
        }
        if !ids.isEmpty {
            Button(ids.count == 1 ? String(localized: "Supprimer") : String(localized: "Supprimer \(ids.count) éléments"),
                   systemImage: "trash", role: .destructive) {
                requestDelete(ids)
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            #if os(macOS)
            addButton
            #else
            if editMode.isEditing {
                Button("Supprimer", systemImage: "trash", role: .destructive) {
                    requestDelete(selection)
                }
                .disabled(selection.isEmpty)
                .keyboardShortcut(.delete, modifiers: .command)
                .accessibilityInputLabels([Text("Supprimer"), Text("Supprimer la sélection")])
            } else {
                addButton
            }
            #endif
            if !records.isEmpty {
                sortMenu
            }
        }
        #if !os(macOS)
        if !records.isEmpty {
            ToolbarItem(placement: .topBarLeading) {
                Button(editMode.isEditing ? String(localized: "OK") : String(localized: "Sélectionner")) {
                    selection = []
                    editMode = editMode.isEditing ? .inactive : .active
                }
                .fontWeight(editMode.isEditing ? .semibold : .regular)
            }
        }
        #endif
    }

    private var addButton: some View {
        Button(newLabel, systemImage: "plus", action: add)
            .disabled(addBlockedReason != nil)
            .help(addBlockedReason ?? (isAtLimit ? limit?.addHint(count: records.count) ?? newLabel : newLabel))
            .accessibilityHint(isAtLimit ? limit?.addHint(count: records.count) ?? "" : "")
            .accessibilityInputLabels([Text("Ajouter"), Text(newLabel)])
    }

    private var sortMenu: some View {
        Menu {
            Picker("Trier par", selection: $sort) {
                ForEach(RecordSort.allCases) { sort in
                    Text(sort.label).tag(sort)
                }
            }
        } label: {
            Label("Trier", systemImage: "arrow.up.arrow.down")
        }
        .help("Trier par \(sort.label.lowercased())")
        .accessibilityInputLabels([Text("Trier"), Text("Trier par")])
    }

    // MARK: Data

    private var visibleRecords: [Record] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        let matching = query.isEmpty ? records : records.filter { $0.searchableText.localizedStandardContains(query) }
        switch sort {
        case .name:
            return matching.sorted { $0.sortName.localizedStandardCompare($1.sortName) == .orderedAscending }
        case .identifier:
            return matching.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
        }
    }

    private var sections: [RecordSection] {
        let visible = visibleRecords
        var key: ((Record) -> String)? = section
        if key == nil, sort == .name {
            key = { record in Self.initial(of: record) }
        }
        guard let key else {
            return [RecordSection(id: "", title: nil, records: visible)]
        }
        let grouped = Dictionary(grouping: visible, by: key)
        return grouped.keys
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { RecordSection(id: $0, title: $0, records: grouped[$0] ?? []) }
    }

    /// « É » and « E » share a header, as in Contacts.
    private static func initial(of record: Record) -> String {
        guard let first = record.sortName.first else { return "#" }
        let letter = String(first).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).uppercased()
        return letter.first?.isLetter == true ? letter : "#"
    }

    private func record(_ id: String) -> Record? {
        records.first { $0.id == id }
    }

    // MARK: Actions

    /// À la limite du niveau : rien n’est retiré ni masqué ; seul l’ajout
    /// demande le niveau suivant.
    private var isAtLimit: Bool {
        limit?.isReached(count: records.count, in: entitlements) ?? false
    }

    private func add() {
        if isAtLimit, let limit {
            offer = limit.reason(count: records.count)
            return
        }
        draft = Draft(record: blank(), isNew: true)
    }

    private func open(_ record: Record) {
        draft = Draft(record: record, isNew: false)
    }

    /// One record goes at once, like a swipe; several ask first.
    private func requestDelete(_ ids: Set<String>) {
        switch ids.count {
        case 0: break
        case 1: remove(ids)
        default: pendingDeletion = ids
        }
    }

    private func remove(_ ids: Set<String>) {
        var failures: [String] = []
        var removed = 0
        withAnimation(reduceMotion ? nil : .default) {
            for record in records where ids.contains(record.id) {
                do {
                    try delete(record)
                    removed += 1
                    selection.remove(record.id)
                } catch {
                    failures.append(error.localizedDescription)
                }
            }
        }
        pendingDeletion = []
        if !failures.isEmpty {
            alert = failures.joined(separator: "\n")
        } else if removed > 1 {
            AccessibilityNotification.Announcement(String(localized: "\(removed) éléments supprimés")).post()
        }
        #if !os(macOS)
        if records.isEmpty { editMode = .inactive }
        #endif
    }
}

/// Bottom-of-form validation message, in the style of Settings.
struct FormError: View {
    let message: String?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let message {
            Label {
                Text(message)
                    .foregroundStyle(.primary)
            } icon: {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.red)
            }
            .font(.callout)
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
        }
    }
}

/// Cancel / Save toolbar and error handling shared by every form.
struct EditorChrome<Content: View>: View {
    let title: String
    let save: () throws -> Void
    @ViewBuilder let content: () -> Content

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var error: String?
    @State private var attempts = 0

    var body: some View {
        NavigationStack {
            Form {
                content()
                if error != nil {
                    Section {
                        FormError(message: error)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        do {
                            try save()
                            dismiss()
                        } catch {
                            let message = error.localizedDescription
                            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .snappy) { self.error = message }
                            attempts += 1
                            AccessibilityNotification.Announcement(message).post()
                        }
                    }
                }
            }
            .haptic(.error, trigger: attempts)
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 560)
        #endif
    }
}
