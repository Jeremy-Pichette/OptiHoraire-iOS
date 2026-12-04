import SwiftUI
import OptiKit
import OptiInterface

/// « Devoirs et examens » (OptiHoraire Plus) : ce qui est à remettre,
/// groupé par échéance (En retard, Aujourd’hui, Demain, Cette semaine, Plus
/// tard, puis Faits). Sans abonnement, l’écran reste ouvert : l’offre est
/// expliquée en tête et les travaux déjà saisis restent visibles et
/// modifiables ; seul l’ajout ouvre l’offre.
struct AssignmentsScreen: View {
    @Environment(Store.self) private var store
    @Environment(Entitlements.self) private var entitlements
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("devoirs.afficherFaits") private var showsDone = true

    @State private var draft: AssignmentDraft?
    @State private var searchText = ""
    @State private var offer: UpgradeReason?
    @State private var pendingDeletion: Assignment?
    /// Relu chaque minute et au retour au premier plan : un travail passe
    /// de « Aujourd’hui » à « En retard » sans action.
    @State private var now = Date.now
    @State private var completions = 0

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Devoirs et examens")
                .toolbar { toolbar }
                .searchable(text: $searchText, prompt: "Titre, cours ou notes")
                .sheet(item: $draft) { draft in
                    AssignmentForm(assignment: draft.assignment, isNew: draft.isNew)
                }
                .upgradeOffer($offer)
                .confirmationDialog(
                    "Supprimer «\u{00A0}\(pendingDeletion?.title ?? "")\u{00A0}»\u{00A0}?",
                    isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
                    titleVisibility: .visible
                ) {
                    Button("Supprimer", role: .destructive) {
                        if let assignment = pendingDeletion { remove(assignment) }
                    }
                } message: {
                    Text("Cette suppression est définitive.")
                }
                .haptic(.success, trigger: completions)
                .task(id: scenePhase) {
                    now = .now
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(60))
                        guard !Task.isCancelled else { return }
                        now = .now
                    }
                }
        }
    }

    // MARK: Contenu

    private var isAllowed: Bool { entitlements.allows(.assignments) }

    @ViewBuilder
    private var content: some View {
        let sections = visibleSections
        if isAllowed, store.assignments.isEmpty {
            ContentUnavailableView {
                Label("Rien à remettre", systemImage: "checklist")
            } description: {
                Text("Ajoutez devoirs, examens, lectures et projets pour les voir par échéance, avec des rappels.")
            } actions: {
                Button("Nouveau travail") { add() }
                    .buttonStyle(.borderedProminent)
                    .accessibilityInputLabels([Text("Nouveau travail"), Text("Ajouter")])
            }
        } else {
            List {
                if !isAllowed {
                    Section {
                        PlusNotice(reason: .capability(.assignments)) {
                            offer = .capability(.assignments)
                        }
                    }
                }
                ForEach(sections) { section in
                    Section {
                        ForEach(section.assignments) { assignment in
                            row(assignment)
                        }
                    } header: {
                        Label(section.period.title, systemImage: section.period.systemImage)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(section.period.title + ", " + String(localized: "\(section.assignments.count) travaux"))
                            .accessibilityAddTraits(.isHeader)
                    }
                }
            }
            .overlay {
                if !searchText.isEmpty, sections.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                } else if !store.assignments.isEmpty, sections.isEmpty {
                    ContentUnavailableView {
                        Label("Tout est fait", systemImage: "checkmark.circle")
                    } description: {
                        Text("Les travaux faits sont masqués. Affichez-les depuis le menu Affichage.")
                    }
                }
            }
            .accessibilityRotor(Text("En retard"), entries: overdue, entryID: \.id, entryLabel: \.title)
            .accessibilityRotor(Text("Examens"), entries: exams, entryID: \.id, entryLabel: \.title)
        }
    }

    private func row(_ assignment: Assignment) -> some View {
        let course = store.library.assignmentCourse(assignment.courseID)
        return AssignmentRow(
            assignment: assignment,
            course: course,
            palette: Palette(store.dataset),
            now: now,
            toggle: { toggle(assignment) },
            open: { edit(assignment) },
            // Les mêmes actions au menu contextuel et dans le rotor Actions
            // de VoiceOver : aucun geste n’est le seul chemin.
            actions: [
                ScheduleAction(assignment.isDone ? String(localized: "Marquer comme à faire") : String(localized: "Marquer comme fait"),
                               systemImage: assignment.isDone ? "arrow.uturn.backward.circle" : "checkmark.circle") {
                    toggle(assignment)
                },
                ScheduleAction(String(localized: "Modifier"), systemImage: "pencil") { edit(assignment) },
                ScheduleAction(String(localized: "Supprimer…"), systemImage: "trash", role: .destructive) { pendingDeletion = assignment },
            ]
        )
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button(assignment.isDone ? String(localized: "À faire") : String(localized: "Fait"),
                   systemImage: assignment.isDone ? "arrow.uturn.backward.circle" : "checkmark.circle") {
                toggle(assignment)
            }
            .tint(.green)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            // Pas de rôle destructif : la ligne reste jusqu’à la réponse.
            Button("Supprimer", systemImage: "trash") { pendingDeletion = assignment }
                .tint(.red)
        }
    }

    // MARK: Barre d’outils

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button("Nouveau travail", systemImage: "plus") { add() }
                .keyboardShortcut("n", modifiers: .command)
                .help("Nouveau travail (⌘N)")
                .accessibilityHint(isAllowed ? "" : String(localized: "Demande \(Capability.assignments.minimumTier.title). Ouvre l’offre."))
                .accessibilityInputLabels([Text("Nouveau travail"), Text("Ajouter")])
        }
        ToolbarItem {
            Menu("Affichage", systemImage: "line.3.horizontal.decrease.circle") {
                Toggle("Afficher les travaux faits", isOn: $showsDone)
            }
            .help("Affichage")
        }
    }

    // MARK: Données

    private var filtered: [Assignment] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.assignments.filter { assignment in
            if !showsDone, assignment.isDone { return false }
            guard !query.isEmpty else { return true }
            let course = store.library.assignmentCourse(assignment.courseID)?.name ?? ""
            return [assignment.title, course, assignment.notes, assignment.kind.label]
                .contains { $0.localizedStandardContains(query) }
        }
    }

    private var visibleSections: [AssignmentSection] {
        Assignment.sections(filtered, at: now)
    }

    private var overdue: [Assignment] {
        filtered.filter { $0.isOverdue(at: now) }.sorted(by: Assignment.areInIncreasingOrder)
    }

    private var exams: [Assignment] {
        filtered.filter { $0.kind == .exam && !$0.isDone }.sorted(by: Assignment.areInIncreasingOrder)
    }

    // MARK: Actions

    private func add() {
        guard isAllowed else {
            offer = .capability(.assignments)
            return
        }
        draft = AssignmentDraft(assignment: Assignment(title: "", due: Self.defaultDue()), isNew: true)
    }

    private func edit(_ assignment: Assignment) {
        draft = AssignmentDraft(assignment: assignment, isNew: false)
    }

    private func toggle(_ assignment: Assignment) {
        let done = !assignment.isDone
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) {
            store.setAssignmentDone(done, id: assignment.id)
        }
        if done { completions += 1 }
        Spoken.announce(done
            ? String(localized: "« \(assignment.title) » fait.")
            : String(localized: "« \(assignment.title) » à faire."))
    }

    private func remove(_ assignment: Assignment) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) {
            store.removeAssignments([assignment.id])
        }
        Spoken.announce(String(localized: "« \(assignment.title) » supprimé."))
    }

    /// Demain, 23 h 59 : l’heure de remise la plus courante.
    static func defaultDue(now: Date = .now, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        return calendar.date(byAdding: .minute, value: 23 * 60 + 59, to: tomorrow) ?? tomorrow
    }
}

/// Ce que la feuille d’édition reçoit.
struct AssignmentDraft: Identifiable {
    var assignment: Assignment
    var isNew: Bool

    var id: UUID { assignment.id }
}

// MARK: - Ligne

/// Une ligne : la case « fait » (un élément à part, comme dans Rappels),
/// puis le travail, qui ouvre la fiche. Le type a son symbole, le cours sa
/// couleur et son nom, le retard un mot et une icône : rien ne repose sur la
/// couleur seule.
private struct AssignmentRow: View {
    let assignment: Assignment
    let course: AssignmentCourse?
    let palette: Palette
    let now: Date
    let toggle: () -> Void
    let open: () -> Void
    let actions: [ScheduleAction]

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title3) private var checkSize: CGFloat = 24

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            checkButton
            Button(action: open) {
                details
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(AssignmentWording.spoken(assignment, course: course?.name, now: now))
            .accessibilityHint("Ouvre la fiche du travail.")
            .accessibilityAddTraits(.isButton)
            .accessibilityInputLabels([Text(assignment.title)])
            .accessibilityActions {
                ForEach(actions) { action in
                    Button(action.title, action: action.perform)
                }
            }
        }
        .padding(.vertical, 2)
        .contextMenu {
            ForEach(actions) { action in
                Button(role: action.role, action: action.perform) {
                    Label(action.title, systemImage: action.systemImage)
                }
            }
        }
    }

    private var checkButton: some View {
        Button(action: toggle) {
            Image(systemName: assignment.isDone ? "checkmark.circle.fill" : "circle")
                .font(.system(size: checkSize))
                .foregroundStyle(assignment.isDone ? AnyShapeStyle(.tint) : AnyShapeStyle(Palette.secondaryStyle))
                .frame(minWidth: Metrics.minimumHitTarget, minHeight: Metrics.minimumHitTarget)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Fait\u{00A0}: \(assignment.title)")
        .accessibilityValue(assignment.isDone ? String(localized: "fait") : String(localized: "à faire"))
        .accessibilityAddTraits(.isToggle)
        .accessibilityHint(assignment.isDone ? String(localized: "Remet le travail à faire.") : String(localized: "Marque le travail comme fait."))
        .accessibilityInputLabels([Text("Fait \(assignment.title)"), Text("Cocher \(assignment.title)")])
        .help(assignment.isDone ? String(localized: "Marquer comme à faire") : String(localized: "Marquer comme fait"))
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(assignment.title)
                .font(.headline)
                .strikethrough(assignment.isDone)
                .foregroundStyle(assignment.isDone ? AnyShapeStyle(Palette.secondaryStyle) : AnyShapeStyle(.primary))
                .fixedSize(horizontal: false, vertical: true)

            // Aux tailles d’accessibilité, chaque renseignement sur sa ligne.
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) { facts }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { facts }
                    VStack(alignment: .leading, spacing: 4) { facts }
                }
            }
        }
        .font(.subheadline)
    }

    @ViewBuilder
    private var facts: some View {
        Label(assignment.kind.label, systemImage: assignment.kind.systemImage)
            .foregroundStyle(Palette.secondaryStyle)
        if let course {
            CourseBadge(name: course.name, color: palette.color(for: course.tint), symbol: palette.symbol(for: course.tint))
                .foregroundStyle(Palette.secondaryStyle)
        }
        Label(AssignmentWording.due(assignment.due, relativeTo: now), systemImage: "clock")
            .foregroundStyle(Palette.secondaryStyle)
        if let weight = assignment.weight {
            Label(AssignmentWording.weight(weight), systemImage: "percent")
                .foregroundStyle(Palette.secondaryStyle)
        }
        if assignment.isOverdue(at: now) {
            StatusBadge(String(localized: "En retard"), systemImage: "exclamationmark.circle")
        }
    }
}
