import SwiftUI
import OptiKit
import OptiInterface

/// Ajoute ou modifie un devoir, un examen, une lecture ou un projet.
/// Enregistrer reste désactivé tant qu’il manque le titre ou que la
/// pondération sort de 0 à 100 %.
struct AssignmentForm: View {
    let isNew: Bool

    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var assignment: Assignment
    @State private var isWeighted: Bool
    @State private var weight: Double
    @State private var error: String?
    @State private var attempts = 0
    @State private var confirmsDeletion = false
    @FocusState private var focus: Field?

    private enum Field: Hashable { case title, weight, notes }

    /// Le travail tel qu’il s’est ouvert, pour protéger la saisie d’un
    /// balayage malencontreux.
    private let original: Assignment

    init(assignment: Assignment, isNew: Bool) {
        self.isNew = isNew
        original = assignment
        _assignment = State(initialValue: assignment)
        _isWeighted = State(initialValue: assignment.weight != nil)
        _weight = State(initialValue: assignment.weight ?? 10)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Titre", text: $assignment.title)
                        .focused($focus, equals: .title)
                        .submitLabel(.done)
                        .onSubmit { focus = nil }
                        .accessibilityInputLabels([Text("Titre")])
                    Picker(selection: $assignment.kind) {
                        ForEach(Assignment.Kind.allCases) { kind in
                            Label(kind.label, systemImage: kind.systemImage).tag(kind)
                        }
                    } label: {
                        Text("Type")
                    }
                    Picker(selection: $assignment.courseID) {
                        Text("Aucun").tag(String?.none)
                        ForEach(courses) { course in
                            Text(course.name).tag(Optional(course.id))
                        }
                        if let missing = missingCourseID {
                            Text("Cours retiré").tag(Optional(missing))
                        }
                    } label: {
                        Text(LocalizedStringResource("course.singular", defaultValue: "Cours", comment: "Un seul cours : champ ou paramètre"))
                    }
                }

                Section {
                    DatePicker("Échéance", selection: $assignment.due, displayedComponents: [.date, .hourAndMinute])
                    if !isNew {
                        Toggle("Fait", isOn: $assignment.isDone)
                    }
                }

                Section {
                    Toggle("Compte dans la note", isOn: $isWeighted.animation(reduceMotion ? nil : .snappy))
                    if isWeighted {
                        LabeledContent("Pondération") {
                            HStack(spacing: 4) {
                                TextField("Pondération", value: $weight, format: .number.precision(.fractionLength(0...1)))
                                    .multilineTextAlignment(.trailing)
                                    .focused($focus, equals: .weight)
                                    #if os(iOS) || os(visionOS)
                                    .keyboardType(.decimalPad)
                                    #endif
                                    .accessibilityLabel("Pondération, en pour cent")
                                    .accessibilityInputLabels([Text("Pondération")])
                                Text(verbatim: "%")
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                } footer: {
                    if weightOutOfRange {
                        Label {
                            Text("La pondération va de 0 à 100\u{00A0}%.")
                                .foregroundStyle(.primary)
                        } icon: {
                            Image(systemName: "exclamationmark.circle.fill")
                                .foregroundStyle(Palette.signal)
                        }
                    }
                }

                Section("Notes") {
                    TextField("Notes", text: $assignment.notes, axis: .vertical)
                        .lineLimit(3...8)
                        .focused($focus, equals: .notes)
                }

                if let error {
                    Section {
                        FormError(message: error)
                    }
                }

                if !isNew {
                    Section {
                        Button("Supprimer le travail", role: .destructive) { confirmsDeletion = true }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(isNew ? String(localized: "Nouveau travail") : String(localized: "Travail"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") { save() }
                        .disabled(!canSave)
                        .accessibilityHint(saveHint)
                }
            }
            .onAppear {
                if isNew { focus = .title }
            }
            .onChange(of: weightOutOfRange) { _, outOfRange in
                if outOfRange { Spoken.announce(String(localized: "La pondération va de 0 à 100 pour cent.")) }
            }
            .interactiveDismissDisabled(hasEdits)
            .haptic(.error, trigger: attempts)
            .confirmationDialog(
                "Supprimer «\u{00A0}\(original.title)\u{00A0}»\u{00A0}?",
                isPresented: $confirmsDeletion,
                titleVisibility: .visible
            ) {
                Button("Supprimer", role: .destructive) {
                    store.removeAssignments([original.id])
                    Spoken.announce(String(localized: "« \(original.title) » supprimé."))
                    dismiss()
                }
            } message: {
                Text("Cette suppression est définitive.")
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 520)
        #endif
    }

    // MARK: Cours

    private var courses: [AssignmentCourse] { store.library.assignmentCourses }

    /// Un cours lié qui n’existe plus : gardé, pour ne rien perdre.
    private var missingCourseID: String? {
        guard let id = assignment.courseID, !courses.contains(where: { $0.id == id }) else { return nil }
        return id
    }

    // MARK: Validation

    private var titleMissing: Bool {
        assignment.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var weightOutOfRange: Bool {
        isWeighted && !(0...100).contains(weight)
    }

    private var canSave: Bool { !titleMissing && !weightOutOfRange }

    private var saveHint: String {
        if titleMissing { return String(localized: "Ajoutez un titre pour enregistrer.") }
        if weightOutOfRange { return String(localized: "Mettez une pondération de 0 à 100 pour cent pour enregistrer.") }
        return ""
    }

    private var hasEdits: Bool {
        var current = assignment
        current.weight = isWeighted ? weight : nil
        return current != original
    }

    // MARK: Enregistrement

    private func save() {
        var result = assignment
        result.weight = isWeighted ? weight : nil
        do {
            try store.saveAssignment(result)
            dismiss()
        } catch {
            let message = (error as? AssignmentError)?.message ?? error.localizedDescription
            withAnimation(reduceMotion ? nil : .snappy) { self.error = message }
            attempts += 1
            Spoken.announce(message)
        }
    }
}
