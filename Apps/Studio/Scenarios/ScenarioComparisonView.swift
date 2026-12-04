import SwiftUI
import OptiKit
import OptiInterface

/// Every scenario side by side, measured with today's data against the one
/// on display: a table on iPad and Mac, one section per scenario on iPhone
/// and at accessibility text sizes. VoiceOver reads each figure with its
/// difference from the scenario on display (« 6 de moins que Scénario A,
/// mieux »), never as a color alone.
struct ScenarioComparisonView: View {
    @Environment(Store.self) private var store
    @Environment(Entitlements.self) private var entitlements
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var coordinator = ScenarioCoordinator()

    private var usesList: Bool {
        sizeClass == .compact || typeSize.isAccessibilitySize
    }

    var body: some View {
        let comparison = store.scenarioComparison
        NavigationStack {
            Group {
                if usesList {
                    ComparisonList(comparison: comparison, coordinator: coordinator)
                } else {
                    // Wide enough for five scenarios on iPad and Mac; scrolls
                    // sideways rather than squeezing a figure.
                    ScrollView([.vertical, .horizontal]) {
                        ComparisonTable(comparison: comparison, coordinator: coordinator)
                            .padding()
                    }
                }
            }
            .navigationTitle("Comparer les scénarios")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Nouveau scénario depuis l’actuel", systemImage: "plus.square.on.square") {
                        coordinator.newFromCurrent(store: store, entitlements: entitlements)
                    }
                    .disabled(!store.canAddScenario)
                    .help(store.canAddScenario
                          ? Text("Nouveau scénario depuis l’actuel")
                          : Text("\(Library.maximumScenarios)\u{00A0}scénarios au plus"))
                    .accessibilityInputLabels([Text("Nouveau scénario"), Text("Créer un scénario")])
                }
            }
            .scenarioPresentations(coordinator, comparison: false)
        }
        #if os(macOS)
        .frame(minWidth: 640, minHeight: 520)
        #endif
    }
}

// MARK: - Wording

/// Figures as shown and as spoken.
enum ScenarioWording {
    /// « 42 », « 1 h 30 », « 18/18 », or a dash without a schedule.
    static func value(_ criterion: ScenarioCriterion, _ metrics: ScenarioMetrics) -> String {
        guard let value = criterion.value(in: metrics) else { return "—" }
        return switch criterion {
        case .gaps: Week.duration(minutes: value * Week.minutesPerSlot)
        case .placed: "\(value)/\(metrics.totalSessions)"
        default: "\(value)"
        }
    }

    static func spokenValue(_ criterion: ScenarioCriterion, _ metrics: ScenarioMetrics) -> String {
        guard let value = criterion.value(in: metrics) else { return String(localized: "aucun horaire") }
        return switch criterion {
        case .gaps: PlanningSpeech.hours(value)
        case .placed: String(localized: "\(value) sur \(metrics.totalSessions)")
        default: "\(value)"
        }
    }

    /// « −6 », « +1 h 30 », « = »; `nil` for the reference itself or when
    /// there is nothing to compare.
    static func delta(_ criterion: ScenarioCriterion, _ metrics: ScenarioMetrics, in comparison: ScenarioComparison) -> String? {
        guard metrics.id != comparison.referenceID,
              let difference = comparison.difference(criterion, for: metrics)
        else { return nil }
        if difference == 0 { return "=" }
        let sign = difference > 0 ? "+" : "\u{2212}"
        let amount = criterion == .gaps
            ? Week.duration(minutes: abs(difference) * Week.minutesPerSlot)
            : "\(abs(difference))"
        return sign + amount
    }

    /// « 6 de moins que Scénario A, mieux ».
    static func spokenDelta(_ criterion: ScenarioCriterion, _ metrics: ScenarioMetrics, in comparison: ScenarioComparison) -> String? {
        guard metrics.id != comparison.referenceID,
              let reference = comparison.reference,
              let difference = comparison.difference(criterion, for: metrics)
        else { return nil }
        let name = reference.name
        if difference == 0 { return String(localized: "comme \(name)") }
        let amount = criterion == .gaps ? PlanningSpeech.hours(abs(difference)) : abs(difference).formatted()
        var text = difference > 0
            ? String(localized: "\(amount) de plus que \(name)")
            : String(localized: "\(amount) de moins que \(name)")
        if let better = comparison.isBetter(criterion, for: metrics) {
            text += ", " + (better ? String(localized: "mieux") : String(localized: "moins bien"))
        }
        return text
    }

    /// Everything VoiceOver says about one figure.
    static func spoken(_ criterion: ScenarioCriterion, _ metrics: ScenarioMetrics, in comparison: ScenarioComparison) -> String {
        var parts = [spokenValue(criterion, metrics)]
        if let delta = spokenDelta(criterion, metrics, in: comparison) { parts.append(delta) }
        if comparison.best(criterion).contains(metrics.id) { parts.append(String(localized: "meilleur résultat")) }
        return parts.joined(separator: ", ")
    }

    static func generated(_ metrics: ScenarioMetrics) -> String {
        guard let date = metrics.generatedAt else { return String(localized: "Pas encore généré") }
        return date.formatted(.dateTime.day().month(.abbreviated).hour().minute())
    }

    static func spokenGenerated(_ metrics: ScenarioMetrics) -> String {
        guard let date = metrics.generatedAt else { return String(localized: "pas encore généré") }
        let when = date.formatted(.dateTime.day().month(.wide).hour().minute())
        return String(localized: "généré le \(when)")
    }

    static func priority(_ metrics: ScenarioMetrics) -> String {
        metrics.evaluation?.priority.label ?? "—"
    }

    /// What the criterion means, read as the row's hint.
    static func hint(_ criterion: ScenarioCriterion) -> String {
        switch criterion {
        case .score: String(localized: "Plus bas, c’est mieux. Calculé selon la priorité de chaque scénario.")
        case .gaps: String(localized: "Attente entre deux cours, cumulée pour les enseignants, les groupes et les élèves. Moins, c’est mieux.")
        case .weeklyImbalance: String(localized: "Écart de charge d’un jour à l’autre pour chaque groupe. Moins, c’est mieux.")
        case .dailyImbalance: String(localized: "Écart de charge d’un jour à l’autre pour tout l’établissement. Moins, c’est mieux.")
        case .conflicts: String(localized: "Séances qui se chevauchent pour un enseignant, un groupe, un élève ou un local.")
        case .problems: String(localized: "Tout ce qui ne va plus avec les données actuelles, conflits compris.")
        case .placed: String(localized: "Plus, c’est mieux.")
        case .locked: String(localized: "Séances gardées en place quand le reste est régénéré.")
        }
    }
}

// MARK: - Table (iPad, Mac)

private struct ComparisonTable: View {
    let comparison: ScenarioComparison
    let coordinator: ScenarioCoordinator

    @ScaledMetric(relativeTo: .body) private var columnWidth: CGFloat = 132
    @ScaledMetric(relativeTo: .body) private var labelWidth: CGFloat = 190

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ReferenceNote(comparison: comparison)
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 16) {
                    Text("Critère")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.secondaryStyle)
                        .frame(width: labelWidth, alignment: .leading)
                        .accessibilityHidden(true)
                    ForEach(comparison.scenarios) { metrics in
                        ScenarioHeader(metrics: metrics, coordinator: coordinator)
                            .frame(width: columnWidth, alignment: .leading)
                    }
                }
                Divider()
                ForEach(ScenarioCriterion.allCases) { criterion in
                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        Text(criterion.label)
                            .font(.body)
                            .frame(width: labelWidth, alignment: .leading)
                        ForEach(comparison.scenarios) { metrics in
                            ComparisonCell(criterion: criterion, metrics: metrics, comparison: comparison)
                                .frame(width: columnWidth, alignment: .leading)
                        }
                    }
                    // One stop per row: the criterion, then each scenario's
                    // figure and its difference.
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(criterion.label)
                    .accessibilityValue(rowValue(criterion))
                    .accessibilityHint(ScenarioWording.hint(criterion))
                }
                Divider()
                infoRow("Priorité", spoken: { ScenarioWording.priority($0) }) { ScenarioWording.priority($0) }
                infoRow("Généré", spoken: { ScenarioWording.spokenGenerated($0) }) { ScenarioWording.generated($0) }
                infoRow("Horaires comparés", spoken: { metrics in
                    metrics.schedulesCompared.map { "\($0)" } ?? String(localized: "aucun")
                }) { metrics in
                    metrics.schedulesCompared.map { "\($0)" } ?? "—"
                }
            }
        }
    }

    private func rowValue(_ criterion: ScenarioCriterion) -> String {
        comparison.scenarios
            .map { String(localized: "\($0.name)\u{00A0}: \(ScenarioWording.spoken(criterion, $0, in: comparison))") }
            .joined(separator: " ; ")
    }

    private func infoRow(
        _ title: LocalizedStringKey,
        spoken: @escaping (ScenarioMetrics) -> String,
        value: @escaping (ScenarioMetrics) -> String
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(title)
                .foregroundStyle(Palette.secondaryStyle)
                .frame(width: labelWidth, alignment: .leading)
            ForEach(comparison.scenarios) { metrics in
                Text(value(metrics))
                    .font(.subheadline)
                    .foregroundStyle(Palette.secondaryStyle)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: columnWidth, alignment: .leading)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(comparison.scenarios.map { String(localized: "\($0.name)\u{00A0}: \(spoken($0))") }.joined(separator: " ; "))
    }
}

/// A column's heading: the name, « Affiché » for the reference, and the
/// scenario's actions in a menu.
private struct ScenarioHeader: View {
    let metrics: ScenarioMetrics
    let coordinator: ScenarioCoordinator

    @Environment(Store.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(metrics.name)
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if metrics.isActive {
                StatusBadge(String(localized: "Affiché"), systemImage: "eye.fill", tint: .primary)
            }
            if let scenario = store.scenarios.first(where: { $0.id == metrics.id }) {
                Menu {
                    ScenarioItemActions(scenario: scenario, coordinator: coordinator)
                } label: {
                    Label("Actions", systemImage: "ellipsis.circle")
                        .labelStyle(.iconOnly)
                        .frame(minWidth: Metrics.minimumHitTarget, minHeight: Metrics.minimumHitTarget, alignment: .leading)
                        .contentShape(.rect)
                }
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Actions pour \(metrics.name)")
                .accessibilityInputLabels([Text("Actions \(metrics.name)")])
            }
        }
    }
}

/// A figure, its difference from the reference, and « Meilleur » when it
/// leads the row: words and symbols, so nothing rests on color.
private struct ComparisonCell: View {
    let criterion: ScenarioCriterion
    let metrics: ScenarioMetrics
    let comparison: ScenarioComparison

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(ScenarioWording.value(criterion, metrics))
                .font(.body.monospacedDigit().weight(isBest ? .semibold : .regular))
            if let delta = ScenarioWording.delta(criterion, metrics, in: comparison) {
                DeltaLabel(text: delta, better: comparison.isBetter(criterion, for: metrics))
            }
            if isBest {
                StatusBadge(String(localized: "Meilleur"), systemImage: "star.fill", tint: .primary)
            }
        }
    }

    private var isBest: Bool { comparison.best(criterion).contains(metrics.id) }
}

/// « −6 · mieux » with an arrow; « = » when equal.
private struct DeltaLabel: View {
    let text: String
    let better: Bool?

    var body: some View {
        Label {
            Text(better.map { "\(text) · " + ($0 ? String(localized: "mieux") : String(localized: "moins bien")) } ?? text)
                .monospacedDigit()
        } icon: {
            Image(systemName: symbol)
        }
        .font(.caption)
        .foregroundStyle(Palette.secondaryStyle)
    }

    private var symbol: String {
        switch better {
        case true?: "arrow.up.circle"
        case false?: "arrow.down.circle"
        case nil: "equal.circle"
        }
    }
}

private struct ReferenceNote: View {
    let comparison: ScenarioComparison

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(Palette.secondaryStyle)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var text: String {
        let name = comparison.reference?.name ?? ""
        var text = String(localized: "Écarts mesurés avec les données actuelles, par rapport à «\u{00A0}\(name)\u{00A0}», le scénario affiché.")
        if comparison.scenarios.count < 2 {
            text += " " + String(localized: "Créez un autre scénario pour comparer.")
        }
        return text
    }
}

// MARK: - List (iPhone, large text)

private struct ComparisonList: View {
    let comparison: ScenarioComparison
    let coordinator: ScenarioCoordinator

    @Environment(Store.self) private var store

    var body: some View {
        List {
            Section {
                ReferenceNote(comparison: comparison)
            }
            ForEach(comparison.scenarios) { metrics in
                Section {
                    if metrics.hasSchedule {
                        ForEach(ScenarioCriterion.allCases) { criterion in
                            row(criterion, metrics)
                        }
                        LabeledContent("Priorité", value: ScenarioWording.priority(metrics))
                    }
                    LabeledContent("Généré", value: ScenarioWording.generated(metrics))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(ScenarioWording.spokenGenerated(metrics))
                    if let scenario = store.scenarios.first(where: { $0.id == metrics.id }) {
                        Menu {
                            ScenarioItemActions(scenario: scenario, coordinator: coordinator)
                        } label: {
                            Label("Actions pour \(metrics.name)", systemImage: "ellipsis.circle")
                        }
                    }
                } header: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(metrics.name)
                        if metrics.isActive {
                            StatusBadge(String(localized: "Affiché"), systemImage: "eye.fill", tint: .primary)
                        }
                    }
                    .textCase(nil)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                }
            }
        }
    }

    private func row(_ criterion: ScenarioCriterion, _ metrics: ScenarioMetrics) -> some View {
        let best = comparison.best(criterion).contains(metrics.id)
        return LabeledContent {
            VStack(alignment: .trailing, spacing: 2) {
                Text(ScenarioWording.value(criterion, metrics))
                    .monospacedDigit()
                    .fontWeight(best ? .semibold : .regular)
                    .foregroundStyle(.primary)
                if let delta = ScenarioWording.delta(criterion, metrics, in: comparison) {
                    DeltaLabel(text: delta, better: comparison.isBetter(criterion, for: metrics))
                }
                if best {
                    StatusBadge(String(localized: "Meilleur"), systemImage: "star.fill", tint: .primary)
                }
            }
        } label: {
            Text(criterion.label)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(criterion.label)
        .accessibilityValue(ScenarioWording.spoken(criterion, metrics, in: comparison))
        .accessibilityHint(ScenarioWording.hint(criterion))
    }
}
