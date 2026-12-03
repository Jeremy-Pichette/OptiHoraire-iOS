import SwiftUI
import OptiKit
import OptiInterface

/// A record being created or edited in a sheet.
struct Draft<Record>: Identifiable {
    let id = UUID()
    var record: Record
    var isNew: Bool
}

/// The list screen shared by courses, teachers, rooms and students.
/// Something a list can be filtered on.
protocol Searchable {
    var searchableText: String { get }
}

extension Course: Searchable {
    var searchableText: String { "\(id) \(name) \(groups.joined(separator: " "))" }
}

extension Teacher: Searchable {
    var searchableText: String { "\(id) \(name)" }
}

extension Room: Searchable {
    var searchableText: String { "\(id) \(name) \(kind.label)" }
}

extension Student: Searchable {
    var searchableText: String { "\(id) \(name)" }
}

struct RecordList<Record: Identifiable & Searchable, Row: View, Editor: View>: View where Record.ID == String {
    let title: String
    let symbol: String
    let emptyMessage: String
    let records: [Record]
    var addBlockedReason: String?
    let blank: () -> Record
    @ViewBuilder let row: (Record) -> Row
    @ViewBuilder let editor: (Draft<Record>) -> Editor
    let delete: (Record) throws -> Void

    @State private var draft: Draft<Record>?
    @State private var searchText = ""
    @State private var alert: String?

    var body: some View {
        NavigationStack {
            Group {
                if records.isEmpty {
                    ContentUnavailableView {
                        Label("Aucun élément", systemImage: symbol)
                    } description: {
                        Text(addBlockedReason ?? emptyMessage)
                    } actions: {
                        if addBlockedReason == nil {
                            Button("Ajouter", action: add)
                                .buttonStyle(.borderedProminent)
                        }
                    }
                } else {
                    List {
                        ForEach(filtered) { record in
                            Button {
                                draft = Draft(record: record, isNew: false)
                            } label: {
                                row(record)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(.rect)
                            }
                            .tint(.primary)
                            .contextMenu {
                                Button("Supprimer", systemImage: "trash", role: .destructive) {
                                    remove(record)
                                }
                            }
                            .swipeActions {
                                Button("Supprimer", systemImage: "trash", role: .destructive) {
                                    remove(record)
                                }
                            }
                        }
                    }
                    .searchable(text: $searchText, prompt: "Rechercher")
                }
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Ajouter", systemImage: "plus", action: add)
                        .disabled(addBlockedReason != nil)
                        .keyboardShortcut("n", modifiers: .command)
                }
            }
            .sheet(item: $draft) { draft in
                editor(draft)
            }
            .alert("Suppression impossible", isPresented: Binding(get: { alert != nil }, set: { if !$0 { alert = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(alert ?? "")
            }
        }
    }

    private var filtered: [Record] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return records }
        return records.filter { record in
            record.searchableText.localizedStandardContains(query)
        }
    }

    private func add() {
        draft = Draft(record: blank(), isNew: true)
    }

    private func remove(_ record: Record) {
        do {
            try delete(record)
        } catch {
            alert = error.localizedDescription
        }
    }
}

/// Bottom-of-form validation message, in the style of Settings.
struct FormError: View {
    let message: String?

    var body: some View {
        if let message {
            Label(message, systemImage: "exclamationmark.circle.fill")
                .foregroundStyle(.red)
                .font(.callout)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
        }
    }
}

/// Cancel / Save toolbar and error handling shared by every form.
struct EditorChrome<Content: View>: View {
    let title: String
    let save: () throws -> Void
    @ViewBuilder let content: () -> Content

    @Environment(\.dismiss) private var dismiss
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
                            withAnimation(.snappy) { self.error = error.localizedDescription }
                            attempts += 1
                        }
                    }
                }
            }
            .sensoryFeedback(.error, trigger: attempts)
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 560)
        #endif
    }
}
