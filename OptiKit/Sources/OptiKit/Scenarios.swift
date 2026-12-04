import Foundation

/// One named version of the timetable: « Scénario A », « Scénario B »…
/// The library keeps a few side by side so they can be compared; one is
/// active at a time.
public struct Scenario: Identifiable, Codable, Hashable, Sendable {
    /// The scenario every library starts with, and the one older libraries
    /// open into.
    public static let primaryID = "principal"

    public var id: String
    public var name: String
    /// `nil` for the first scenario of a library made before scenarios.
    public var createdAt: Date?
    public var schedule: Schedule?

    public init(id: String = UUID().uuidString, name: String, createdAt: Date? = .now, schedule: Schedule? = nil) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.schedule = schedule
    }

    static func primary(schedule: Schedule?) -> Scenario {
        Scenario(id: primaryID, name: Library.scenarioName(at: 0), createdAt: nil, schedule: schedule)
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, createdAt, schedule
    }

    /// Lenient, so a scenario written by a later version still opens.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? String(localized: "Scénario", bundle: .module)
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt)
        schedule = try container.decodeIfPresent(Schedule.self, forKey: .schedule)
    }
}

/// Why a change to the scenarios was refused, in words for the user.
public enum ScenarioError: Error, LocalizedError, Hashable, Sendable {
    case limitReached
    case emptyName
    case nameTaken(String)
    case notFound
    case lastScenario
    /// The library would no longer fit in iCloud key-value storage.
    case tooLarge

    public var message: String {
        switch self {
        case .limitReached:
            String(localized: "Vous gardez déjà \(Library.maximumScenarios)\u{00A0}scénarios, le maximum. Supprimez-en un pour en créer un autre.", bundle: .module)
        case .emptyName:
            String(localized: "Donnez un nom au scénario.", bundle: .module)
        case .nameTaken(let name):
            String(localized: "Un scénario s’appelle déjà «\u{00A0}\(name)\u{00A0}». Choisissez un autre nom.", bundle: .module)
        case .notFound:
            String(localized: "Ce scénario n’existe plus.", bundle: .module)
        case .lastScenario:
            String(localized: "Il faut garder au moins un scénario.", bundle: .module)
        case .tooLarge:
            String(localized: "Ce scénario de plus dépasserait la place offerte par iCloud pour la synchronisation. Supprimez un scénario ou allégez les données d’abord.", bundle: .module)
        }
    }

    public var errorDescription: String? { message }
}

// MARK: - Managing scenarios

extension Library {
    /// Each scenario holds a whole schedule, and the library must stay
    /// under iCloud's 1 MB: a handful is plenty to compare.
    public static let maximumScenarios = 5
    public static let maximumNameLength = 60

    /// « Scénario A », « Scénario B »…, then « Scénario 27 ».
    static func scenarioName(at index: Int) -> String {
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        guard letters.indices.contains(index) else {
            return String(localized: "Scénario \(index + 1)", bundle: .module, comment: "Nom par défaut d’un scénario, au-delà de Z")
        }
        let letter = String(letters[index])
        return String(localized: "Scénario \(letter)", bundle: .module, comment: "Nom par défaut d’un scénario : Scénario A, B…")
    }

    public var activeScenario: Scenario {
        scenarios.first { $0.id == activeScenarioID } ?? scenarios[0]
    }

    public func scenario(_ id: Scenario.ID) -> Scenario? {
        scenarios.first { $0.id == id }
    }

    public var canAddScenario: Bool { scenarios.count < Self.maximumScenarios }

    /// The first « Scénario X » not yet in use.
    public var nextScenarioName: String {
        var index = 0
        while isNameTaken(Self.scenarioName(at: index)) { index += 1 }
        return Self.scenarioName(at: index)
    }

    /// A copy of a scenario (the active one by default) under a new name,
    /// made active unless `activate` is `false`.
    @discardableResult
    public mutating func duplicateScenario(
        _ id: Scenario.ID? = nil,
        named name: String? = nil,
        activate: Bool = true,
        now: Date = .now
    ) throws(ScenarioError) -> Scenario {
        guard canAddScenario else { throw ScenarioError.limitReached }
        guard let source = scenario(id ?? activeScenarioID) else { throw ScenarioError.notFound }
        let finalName: String
        if let name {
            finalName = try validated(name, renaming: nil)
        } else if id == nil || id == activeScenarioID {
            finalName = nextScenarioName
        } else {
            finalName = copyName(of: source.name)
        }
        let copy = Scenario(name: finalName, createdAt: now, schedule: source.schedule)
        if let index = scenarios.firstIndex(where: { $0.id == source.id }) {
            scenarios.insert(copy, at: index + 1)
        } else {
            scenarios.append(copy)
        }
        if activate { activeScenarioID = copy.id }
        return copy
    }

    public mutating func renameScenario(_ id: Scenario.ID, to name: String) throws(ScenarioError) {
        guard let index = scenarios.firstIndex(where: { $0.id == id }) else { throw ScenarioError.notFound }
        scenarios[index].name = try validated(name, renaming: id)
    }

    /// Removes a scenario; when it was the active one, its neighbour takes
    /// over.
    public mutating func removeScenario(_ id: Scenario.ID) throws(ScenarioError) {
        guard let index = scenarios.firstIndex(where: { $0.id == id }) else { throw ScenarioError.notFound }
        guard scenarios.count > 1 else { throw ScenarioError.lastScenario }
        scenarios.remove(at: index)
        if id == activeScenarioID {
            activeScenarioID = scenarios[max(0, index - 1)].id
        }
    }

    public mutating func activateScenario(_ id: Scenario.ID) throws(ScenarioError) {
        guard scenario(id) != nil else { throw ScenarioError.notFound }
        activeScenarioID = id
    }

    private func isNameTaken(_ name: String, except id: Scenario.ID? = nil) -> Bool {
        scenarios.contains {
            $0.id != id && $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
    }

    private func validated(_ name: String, renaming id: Scenario.ID?) throws(ScenarioError) -> String {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maximumNameLength))
        guard !trimmed.isEmpty else { throw ScenarioError.emptyName }
        guard !isNameTaken(trimmed, except: id) else { throw ScenarioError.nameTaken(trimmed) }
        return trimmed
    }

    /// « Scénario B (copie) », then « Scénario B (copie 2) »…
    private func copyName(of name: String) -> String {
        let base = String(name.prefix(Self.maximumNameLength - 12))
        var candidate = String(localized: "\(base) (copie)", bundle: .module, comment: "Nom d’un scénario dupliqué")
        var number = 2
        while isNameTaken(candidate) {
            candidate = String(localized: "\(base) (copie \(number))", bundle: .module, comment: "Nom d’un scénario dupliqué, deuxième copie et suivantes")
            number += 1
        }
        return candidate
    }
}

// MARK: - Locked sessions

extension Library {
    /// The active schedule's pinned placements.
    public var lockedPlacements: [Placement] {
        schedule?.lockedPlacements ?? []
    }

    public func isLocked(_ placementID: String) -> Bool {
        schedule?.isLocked(placementID) ?? false
    }

    /// Pins or frees one session of the active schedule. Does nothing for a
    /// session that is not in it.
    public mutating func setLocked(_ locked: Bool, placementID: String) {
        guard var current = schedule,
              current.placements.contains(where: { $0.id == placementID })
        else { return }
        if locked {
            current.lockedIDs.insert(placementID)
        } else {
            current.lockedIDs.remove(placementID)
        }
        schedule = current
    }

    public mutating func unlockAll() {
        guard var current = schedule, !current.lockedIDs.isEmpty else { return }
        current.lockedIDs = []
        schedule = current
    }
}

// MARK: - Comparing scenarios

/// What a scenario's schedule is worth, measured against the current data.
public struct ScenarioMetrics: Identifiable, Hashable, Sendable {
    public var id: Scenario.ID
    public var name: String
    public var isActive: Bool
    public var generatedAt: Date?
    /// Re-evaluated with today's data, under the priority it was built for;
    /// `nil` when the scenario has no schedule.
    public var evaluation: Evaluation?
    /// Clashes between two sessions (teacher, group, student or room).
    public var conflicts: Int
    /// Everything the Verifier finds, clashes included.
    public var problems: Int
    public var placedSessions: Int
    public var totalSessions: Int
    public var lockedSessions: Int
    public var schedulesCompared: Int?
    public var isExhaustive: Bool?

    public var hasSchedule: Bool { evaluation != nil }
}

/// A row of the comparison.
public enum ScenarioCriterion: String, CaseIterable, Identifiable, Hashable, Sendable {
    case score, gaps, weeklyImbalance, dailyImbalance, conflicts, problems, placed, locked

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .score: String(localized: "Score", bundle: .module, comment: "Critère de comparaison des scénarios")
        case .gaps: String(localized: "Trous", bundle: .module, comment: "Critère de comparaison des scénarios")
        case .weeklyImbalance: String(localized: "Déséquilibre des groupes", bundle: .module, comment: "Critère de comparaison des scénarios")
        case .dailyImbalance: String(localized: "Déséquilibre des journées", bundle: .module, comment: "Critère de comparaison des scénarios")
        case .conflicts: String(localized: "Conflits", bundle: .module, comment: "Critère de comparaison des scénarios")
        case .problems: String(localized: "Problèmes", bundle: .module, comment: "Critère de comparaison des scénarios")
        case .placed: String(localized: "Séances placées", bundle: .module, comment: "Critère de comparaison des scénarios")
        case .locked: String(localized: "Séances verrouillées", bundle: .module, comment: "Critère de comparaison des scénarios")
        }
    }

    /// `true` when less is better, `false` when more is, `nil` when the
    /// value is a fact rather than a quality.
    public var lowerIsBetter: Bool? {
        switch self {
        case .score, .gaps, .weeklyImbalance, .dailyImbalance, .conflicts, .problems: true
        case .placed: false
        case .locked: nil
        }
    }

    /// The raw number, or `nil` when the scenario has no schedule.
    public func value(in metrics: ScenarioMetrics) -> Int? {
        guard let evaluation = metrics.evaluation else { return nil }
        return switch self {
        case .score: evaluation.score
        case .gaps: evaluation.gaps
        case .weeklyImbalance: evaluation.weeklyImbalance
        case .dailyImbalance: evaluation.dailyImbalance
        case .conflicts: metrics.conflicts
        case .problems: metrics.problems
        case .placed: metrics.placedSessions
        case .locked: metrics.lockedSessions
        }
    }
}

/// Several scenarios measured side by side, against a reference (the active
/// one, normally).
public struct ScenarioComparison: Hashable, Sendable {
    public var scenarios: [ScenarioMetrics]
    public var referenceID: Scenario.ID

    public init(scenarios: [ScenarioMetrics], referenceID: Scenario.ID) {
        self.scenarios = scenarios
        self.referenceID = referenceID
    }

    public var reference: ScenarioMetrics? {
        scenarios.first { $0.id == referenceID }
    }

    /// `value − reference value`; `nil` when either has no schedule.
    public func difference(_ criterion: ScenarioCriterion, for metrics: ScenarioMetrics) -> Int? {
        guard let reference,
              let value = criterion.value(in: metrics),
              let base = criterion.value(in: reference)
        else { return nil }
        return value - base
    }

    /// `true` better than the reference, `false` worse, `nil` same or not
    /// comparable.
    public func isBetter(_ criterion: ScenarioCriterion, for metrics: ScenarioMetrics) -> Bool? {
        guard let lowerIsBetter = criterion.lowerIsBetter,
              let difference = difference(criterion, for: metrics),
              difference != 0
        else { return nil }
        return lowerIsBetter ? difference < 0 : difference > 0
    }

    /// The scenarios holding the best value for the criterion; empty when
    /// all are equal, when fewer than two have a schedule, or for a neutral
    /// criterion.
    public func best(_ criterion: ScenarioCriterion) -> Set<Scenario.ID> {
        guard let lowerIsBetter = criterion.lowerIsBetter else { return [] }
        var values: [Scenario.ID: Int] = [:]
        for metrics in scenarios {
            if let value = criterion.value(in: metrics) { values[metrics.id] = value }
        }
        let distinct = Set(values.values)
        guard values.count > 1, distinct.count > 1,
              let target = lowerIsBetter ? distinct.min() : distinct.max()
        else { return [] }
        return Set(values.filter { $0.value == target }.keys)
    }
}

extension Library {
    /// Measures one scenario against the current data.
    public func metrics(for scenario: Scenario) -> ScenarioMetrics {
        let total = dataset.courses.reduce(0) { $0 + $1.sessions.count }
        var metrics = ScenarioMetrics(
            id: scenario.id,
            name: scenario.name,
            isActive: scenario.id == activeScenarioID,
            generatedAt: scenario.schedule?.generatedAt,
            evaluation: nil,
            conflicts: 0,
            problems: 0,
            placedSessions: 0,
            totalSessions: total,
            lockedSessions: 0)
        guard let schedule = scenario.schedule else { return metrics }
        let problems = Verifier.issues(in: schedule.placements, for: dataset)
        metrics.evaluation = Evaluator.evaluate(schedule.placements, in: dataset, priority: schedule.evaluation.priority)
        metrics.problems = problems.count
        metrics.conflicts = problems.filter(\.isConflict).count
        metrics.placedSessions = schedule.placements.count
        metrics.lockedSessions = schedule.lockedPlacements.count
        metrics.schedulesCompared = schedule.statistics.schedulesCompared
        metrics.isExhaustive = schedule.statistics.isExhaustive
        return metrics
    }

    /// Every scenario measured, compared with the active one.
    public var scenarioComparison: ScenarioComparison {
        ScenarioComparison(scenarios: scenarios.map(metrics(for:)), referenceID: activeScenarioID)
    }
}
