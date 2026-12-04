import SwiftUI
import OptiKit
import OptiInterface

/// What the scenario commands ask their screen to present, and the one
/// place where the Pro check happens. Each screen that offers the commands
/// keeps its own (a sheet presents from its own view).
///
/// Creating, duplicating and comparing scenarios is part of OptiHoraire Pro;
/// without it these open the offer. Showing, renaming and deleting stay
/// open to everyone, so scenarios made under a subscription that has ended
/// remain visible and editable.
@Observable
final class ScenarioCoordinator {
    var renaming: Scenario?
    var deleting: Scenario?
    var isComparing = false
    var offer: UpgradeReason?
    var error: String?
    /// Bumped when a scenario is made or shown, for the haptic.
    var changes = 0

    func newFromCurrent(store: Store, entitlements: Entitlements) {
        guard entitlements.allows(.scenarios) else {
            offer = .capability(.scenarios)
            return
        }
        perform {
            let made = try store.duplicateScenario()
            announce(String(localized: "«\u{00A0}\(made.name)\u{00A0}» créé à partir de l’horaire actuel, et affiché."))
        }
    }

    func duplicate(_ scenario: Scenario, store: Store, entitlements: Entitlements) {
        guard entitlements.allows(.scenarios) else {
            offer = .capability(.scenarios)
            return
        }
        perform {
            let made = try store.duplicateScenario(scenario.id, activate: false)
            announce(String(localized: "«\u{00A0}\(made.name)\u{00A0}» créé."))
        }
    }

    func activate(_ scenario: Scenario, store: Store) {
        guard scenario.id != store.activeScenario.id else { return }
        perform {
            try store.activateScenario(scenario.id)
            announce(String(localized: "«\u{00A0}\(scenario.name)\u{00A0}» affiché."))
        }
    }

    func compare(entitlements: Entitlements) {
        guard entitlements.allows(.scenarios) else {
            offer = .capability(.scenarios)
            return
        }
        isComparing = true
    }

    func remove(_ scenario: Scenario, store: Store) {
        perform {
            try store.removeScenario(scenario.id)
            AccessibilityNotification.Announcement(
                String(localized: "«\u{00A0}\(scenario.name)\u{00A0}» supprimé. «\u{00A0}\(store.activeScenario.name)\u{00A0}» est affiché.")).post()
        }
    }

    private func announce(_ message: String) {
        changes += 1
        AccessibilityNotification.Announcement(message).post()
    }

    private func perform(_ body: () throws -> Void) {
        do {
            try body()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Menu

/// The toolbar's « Scénarios » menu: which one is shown, then what to do
/// with them. Every item is a plain menu item, so VoiceOver, Voice Control,
/// Full Keyboard Access and Switch Control reach them the same way.
struct ScenarioMenu: View {
    let coordinator: ScenarioCoordinator

    @Environment(Store.self) private var store
    @Environment(Entitlements.self) private var entitlements

    private var activeSelection: Binding<Scenario.ID> {
        Binding(
            get: { store.activeScenario.id },
            set: { id in
                if let scenario = store.scenarios.first(where: { $0.id == id }) {
                    coordinator.activate(scenario, store: store)
                }
            })
    }

    var body: some View {
        Menu {
            Section("Scénario affiché") {
                Picker("Scénario affiché", selection: activeSelection) {
                    ForEach(store.scenarios) { scenario in
                        Text(scenario.name).tag(scenario.id)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            Section {
                Button("Nouveau scénario depuis l’actuel", systemImage: "plus.square.on.square") {
                    coordinator.newFromCurrent(store: store, entitlements: entitlements)
                }
                .disabled(!store.canAddScenario)
                Button("Comparer les scénarios…", systemImage: "tablecells") {
                    coordinator.compare(entitlements: entitlements)
                }
            }
            Section("Gérer") {
                ForEach(store.scenarios) { scenario in
                    Menu {
                        ScenarioItemActions(scenario: scenario, coordinator: coordinator)
                    } label: {
                        Label(scenario.name, systemImage: scenario.id == store.activeScenario.id ? "checkmark.circle" : "circle")
                    }
                }
            }
            if !store.canAddScenario {
                Section {
                    Text("\(Library.maximumScenarios)\u{00A0}scénarios au plus\u{00A0}: supprimez-en un pour en créer un autre.")
                }
            }
        } label: {
            Label("Scénarios", systemImage: "square.stack.3d.up")
        }
        .help("Scénarios\u{00A0}: \(store.activeScenario.name) affiché")
        .accessibilityLabel("Scénarios")
        .accessibilityValue("\(store.activeScenario.name) affiché, \(String(localized: "\(store.scenarios.count) scénarios")) en tout")
        .accessibilityInputLabels([Text("Scénarios"), Text("Scénario")])
    }
}

/// Afficher, Renommer, Dupliquer, Supprimer for one scenario: in the
/// toolbar menu and in each column's (or section's) menu of the comparison.
struct ScenarioItemActions: View {
    let scenario: Scenario
    let coordinator: ScenarioCoordinator

    @Environment(Store.self) private var store
    @Environment(Entitlements.self) private var entitlements

    var body: some View {
        if scenario.id != store.activeScenario.id {
            Button("Afficher ce scénario", systemImage: "eye") {
                coordinator.activate(scenario, store: store)
            }
        }
        Button("Renommer…", systemImage: "pencil") {
            coordinator.renaming = scenario
        }
        Button("Dupliquer", systemImage: "plus.square.on.square") {
            coordinator.duplicate(scenario, store: store, entitlements: entitlements)
        }
        .disabled(!store.canAddScenario)
        Button("Supprimer…", systemImage: "trash", role: .destructive) {
            coordinator.deleting = scenario
        }
        .disabled(store.scenarios.count < 2)
    }
}

// MARK: - Presentations

extension View {
    /// The rename form, the delete confirmation, the comparison, the offer
    /// and errors, for the screen that owns `coordinator`.
    func scenarioPresentations(_ coordinator: ScenarioCoordinator, comparison: Bool = true) -> some View {
        modifier(ScenarioPresentations(coordinator: coordinator, presentsComparison: comparison))
    }
}

private struct ScenarioPresentations: ViewModifier {
    @Bindable var coordinator: ScenarioCoordinator
    let presentsComparison: Bool

    @Environment(Store.self) private var store

    func body(content: Content) -> some View {
        content
            .sheet(item: $coordinator.renaming) { scenario in
                ScenarioNameForm(scenario: scenario)
            }
            .sheet(isPresented: comparing) {
                ScenarioComparisonView()
            }
            .confirmationDialog(
                deletionTitle,
                isPresented: Binding(get: { coordinator.deleting != nil }, set: { if !$0 { coordinator.deleting = nil } }),
                titleVisibility: .visible,
                presenting: coordinator.deleting
            ) { scenario in
                Button("Supprimer le scénario", role: .destructive) {
                    coordinator.remove(scenario, store: store)
                }
            } message: { _ in
                Text("Son horaire et ses séances verrouillées seront supprimés sur tous vos appareils. Les données de planification ne changent pas.")
            }
            .alert(
                "Opération impossible",
                isPresented: Binding(get: { coordinator.error != nil }, set: { if !$0 { coordinator.error = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(coordinator.error ?? "")
            }
            .upgradeOffer($coordinator.offer)
            .haptic(.selection, trigger: coordinator.changes)
    }

    private var comparing: Binding<Bool> {
        Binding(
            get: { presentsComparison && coordinator.isComparing },
            set: { coordinator.isComparing = $0 })
    }

    private var deletionTitle: String {
        let name = coordinator.deleting?.name ?? ""
        return String(localized: "Supprimer «\u{00A0}\(name)\u{00A0}»\u{00A0}?")
    }
}

/// Renames a scenario; refusals (empty, already used) show in the form.
private struct ScenarioNameForm: View {
    let scenario: Scenario

    @Environment(Store.self) private var store
    @State private var name: String

    init(scenario: Scenario) {
        self.scenario = scenario
        _name = State(initialValue: scenario.name)
    }

    var body: some View {
        EditorChrome(title: String(localized: "Renommer le scénario"), save: save) {
            Section {
                TextField("Nom", text: $name, prompt: Text(scenario.name))
                    .accessibilityInputLabels([Text("Nom"), Text("Nom du scénario")])
            } footer: {
                Text("Par exemple «\u{00A0}Labos le matin\u{00A0}» ou «\u{00A0}Sans cours le vendredi\u{00A0}».")
            }
        }
    }

    private func save() throws {
        try store.renameScenario(scenario.id, to: name)
        let saved = store.scenarios.first { $0.id == scenario.id }?.name ?? name
        AccessibilityNotification.Announcement(String(localized: "Scénario renommé «\u{00A0}\(saved)\u{00A0}».")).post()
    }
}
