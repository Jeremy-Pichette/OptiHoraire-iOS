import Foundation
import Observation
import OptiKit
#if canImport(WidgetKit) && !os(visionOS)
import WidgetKit
#endif

/// Where the copy on iCloud stands, for Réglages.
public enum CloudStatus: Equatable {
    /// Changes go to iCloud and come back from the user's other devices.
    case active
    /// No iCloud account on this device, or iCloud Drive is off for the app.
    case unavailable
    /// The data no longer fits in iCloud key-value storage (1 MB).
    case tooLarge
}

public enum GenerationState {
    case idle
    case running(GenerationProgress?)
    case finished(GenerationOutcome)

    public var isRunning: Bool {
        if case .running = self { true } else { false }
    }
}

/// The app's single source of truth. Saves to disk on every change, mirrors
/// to iCloud so the user's other devices follow, and refreshes widgets.
@Observable
public final class Store {
    public private(set) var library: Library
    public private(set) var scheduleProblems: [String] = []
    public private(set) var generation: GenerationState = .idle
    public var scope: Scope {
        didSet {
            if !isEphemeral { LibraryStore.scope = scope }
            reloadWidgets()
        }
    }

    /// Which half of the app is in use; `nil` until the user picks.
    public var mode: AppMode? {
        didSet {
            guard !isEphemeral else { return }
            LibraryStore.mode = mode
            if let mode, !isAdoptingCloudCopy {
                NSUbiquitousKeyValueStore.default.set(mode.rawValue, forKey: Self.cloudModeKey)
            }
            reloadWidgets()
        }
    }

    public private(set) var cloudStatus: CloudStatus = .active

    @ObservationIgnored private var generationTask: Task<Void, Never>?
    @ObservationIgnored private var cloudObserver: (any NSObjectProtocol)?

    @ObservationIgnored private var isAdoptingCloudCopy = false

    /// Previews and App Store screenshots on a real device: changes stay in
    /// memory, never on disk or in iCloud, so the user's data is untouched.
    @ObservationIgnored private var isEphemeral = false

    private static let cloudKey = "bibliotheque"
    private static let cloudModeKey = "mode"
    /// iCloud key-value storage allows 1 MB per key.
    private static let cloudLimit = 1_000_000

    public init() {
        // A device that has never saved anything starts from the distant
        // past, so the copy from the user's other devices always wins over it.
        library = LibraryStore.load() ?? Library(modifiedAt: .distantPast)
        scope = LibraryStore.scope
        mode = LibraryStore.mode
        if !scope.exists(in: library.dataset) {
            scope = .everyone
        }
        refreshProblems()
        observeCloud()
    }

    /// A store that never touches disk or iCloud, for previews.
    public init(previewing library: Library) {
        isEphemeral = true
        self.library = library
        scope = .everyone
        mode = .both
        refreshProblems()
    }

    public var dataset: Dataset { library.dataset }
    public var schedule: Schedule? { library.schedule }
    public var isScheduleStale: Bool { library.schedule != nil && !scheduleProblems.isEmpty }

    public func lessons(for scope: Scope? = nil) -> [Lesson] {
        library.lessons(for: scope ?? self.scope)
    }

    // MARK: Editing

    /// Applies an edit to a copy of the data, and keeps it only if it
    /// succeeds, so a refused edit never leaves things half-changed.
    public func update(_ change: (inout Dataset) throws -> Void) throws {
        var dataset = library.dataset
        try change(&dataset)
        library.dataset = dataset
        if !scope.exists(in: dataset) {
            scope = .everyone
        }
        commit()
    }

    /// Loads the sample college in the app's language (English or French).
    public func loadSample() {
        library = Library(dataset: .localizedSample(), agenda: library.agenda, assignments: library.assignments)
        scope = .everyone
        commit()
    }

    public func eraseEverything() {
        cancelGeneration()
        library = Library()
        scope = .everyone
        commit()
    }

    public func discardSchedule() {
        library.schedule = nil
        commit()
    }

    // MARK: Agenda

    public var agenda: AgendaBook { library.agenda }

    public func updateAgenda(_ change: (inout AgendaBook) -> Void) {
        change(&library.agenda)
        commit()
    }

    /// Adds events under the agenda's overlap policy and returns the ones
    /// it refused.
    @discardableResult
    public func importEvents(_ events: [AgendaEvent]) -> [AgendaEvent] {
        var refused: [AgendaEvent] = []
        updateAgenda { refused = $0.add(events) }
        return refused
    }

    // MARK: Desktop files

    public func importDesktopFile(_ data: Data) throws {
        let contents = try DesktopFormat.read(data)
        var imported = Library(dataset: contents.dataset, agenda: library.agenda, assignments: library.assignments)
        if let placements = contents.placements, !placements.isEmpty,
           Verifier.problems(in: placements, for: contents.dataset).isEmpty {
            imported.schedule = Schedule(
                placements: placements,
                evaluation: Evaluator.evaluate(placements, in: contents.dataset, priority: .balanced),
                statistics: SearchStatistics(),
                seed: 0)
        }
        cancelGeneration()
        library = imported
        scope = .everyone
        commit()
    }

    public func desktopFile() throws -> Data {
        try DesktopFormat.write(library.dataset, schedule: library.schedule)
    }

    // MARK: Generation

    public func generate(with options: GenerationOptions) {
        cancelGeneration()
        generation = .running(nil)
        let dataset = library.dataset
        generationTask = Task {
            let outcome = await Generator.generate(dataset, options: options) { progress in
                Task { @MainActor [weak self] in
                    guard let self, self.generation.isRunning else { return }
                    self.generation = .running(progress)
                }
            }
            guard !Task.isCancelled else { return }
            if case .scheduled(let schedule) = outcome, dataset == self.library.dataset {
                self.library.schedule = schedule
                self.commit()
            }
            self.generation = .finished(outcome)
        }
    }

    public func cancelGeneration() {
        generationTask?.cancel()
        generationTask = nil
        if generation.isRunning {
            generation = .idle
        }
    }

    public func acknowledgeGeneration() {
        if !generation.isRunning {
            generation = .idle
        }
    }

    // MARK: Persistence

    private func commit() {
        library.modifiedAt = .now
        refreshProblems()
        guard !isEphemeral else { return }
        try? LibraryStore.save(library)
        pushToCloud()
        reloadWidgets()
    }

    private func pushToCloud() {
        guard let data = try? library.encoded() else { return }
        guard data.count < Self.cloudLimit else {
            cloudStatus = .tooLarge
            return
        }
        NSUbiquitousKeyValueStore.default.set(data, forKey: Self.cloudKey)
        NSUbiquitousKeyValueStore.default.synchronize()
        // iCloud now holds the whole library, in the current format.
        if library.isFromOlderVersion {
            library.forgetOlderFormat()
        }
        refreshCloudStatus()
    }

    private func refreshProblems() {
        if let schedule = library.schedule {
            scheduleProblems = Verifier.problems(in: schedule.placements, for: library.dataset)
        } else {
            scheduleProblems = []
        }
    }

    private func observeCloud() {
        cloudObserver = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: NSUbiquitousKeyValueStore.default,
            queue: .main
        ) { [weak self] note in
            let reason = note.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
            MainActor.assumeIsolated {
                self?.cloudChanged(reason: reason)
            }
        }
        NSUbiquitousKeyValueStore.default.synchronize()
        refreshCloudStatus()
        adoptCloudCopy()
        // This device has edits iCloud has never seen: send them.
        if library.modifiedAt > .distantPast,
           NSUbiquitousKeyValueStore.default.data(forKey: Self.cloudKey) == nil {
            pushToCloud()
        }
    }

    private func cloudChanged(reason: Int?) {
        switch reason {
        case NSUbiquitousKeyValueStoreQuotaViolationChange:
            cloudStatus = .tooLarge
        case NSUbiquitousKeyValueStoreAccountChange:
            // Another iCloud account: its copy replaces this one.
            refreshCloudStatus()
            adoptCloudCopy(force: true)
        default:
            refreshCloudStatus()
            adoptCloudCopy()
        }
    }

    private func refreshCloudStatus() {
        guard FileManager.default.ubiquityIdentityToken != nil else {
            cloudStatus = .unavailable
            return
        }
        if cloudStatus != .tooLarge { cloudStatus = .active }
    }

    /// Keeps whichever copy was edited last. A copy saved by an older
    /// version of the app lacks what that version did not know about
    /// (scenarios, locks, assignments): it is completed from the other copy
    /// and sent back to iCloud, so nothing is lost on any device. After a
    /// change of iCloud account (`force`), the account's copy is taken as
    /// it is.
    private func adoptCloudCopy(force: Bool = false) {
        if mode == nil,
           let raw = NSUbiquitousKeyValueStore.default.string(forKey: Self.cloudModeKey),
           let remoteMode = AppMode(rawValue: raw) {
            isAdoptingCloudCopy = true
            mode = remoteMode
            isAdoptingCloudCopy = false
        }
        guard let data = NSUbiquitousKeyValueStore.default.data(forKey: Self.cloudKey),
              let remote = try? Library.decode(data)
        else { return }
        if force {
            adopt(remote, sendBack: false)
        } else if remote.modifiedAt > library.modifiedAt {
            if remote.isFromOlderVersion {
                adopt(library.merging(olderFormatCopy: remote), sendBack: true)
            } else {
                adopt(remote, sendBack: false)
            }
        } else if library.isFromOlderVersion, !remote.isFromOlderVersion {
            // This device's file was saved by an older version, after the
            // copy on iCloud: keep its changes, and what it left out.
            adopt(remote.merging(olderFormatCopy: library), sendBack: true)
        }
    }

    /// Replaces the library with `copy`; `sendBack` stamps it as a new
    /// change and pushes it to iCloud too.
    private func adopt(_ copy: Library, sendBack: Bool) {
        cancelGeneration()
        library = copy
        if !scope.exists(in: copy.dataset) {
            scope = .everyone
        }
        if sendBack {
            commit()
        } else {
            refreshProblems()
            guard !isEphemeral else { return }
            try? LibraryStore.save(library)
            reloadWidgets()
        }
    }

    private func reloadWidgets() {
        #if canImport(WidgetKit) && !os(visionOS)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}

// MARK: - Scenarios and locked sessions

extension Store {
    /// Every scenario, in creation order; one of them is active.
    public var scenarios: [Scenario] { library.scenarios }
    public var activeScenario: Scenario { library.activeScenario }
    public var scenarioComparison: ScenarioComparison { library.scenarioComparison }
    public var canAddScenario: Bool { library.canAddScenario }

    /// A copy of the active scenario (or of `id`), made active unless
    /// `activate` is `false`. Refused past `Library.maximumScenarios`, or
    /// when the library would no longer fit in iCloud key-value storage.
    @discardableResult
    public func duplicateScenario(_ id: Scenario.ID? = nil, activate: Bool = true) throws -> Scenario {
        var candidate = library
        let copy = try candidate.duplicateScenario(id, activate: activate)
        if let data = try? candidate.encoded(), data.count >= Self.cloudLimit {
            throw ScenarioError.tooLarge
        }
        if candidate.activeScenarioID != library.activeScenarioID {
            cancelGeneration()
        }
        library = candidate
        commit()
        return copy
    }

    public func renameScenario(_ id: Scenario.ID, to name: String) throws {
        var candidate = library
        try candidate.renameScenario(id, to: name)
        library = candidate
        commit()
    }

    public func removeScenario(_ id: Scenario.ID) throws {
        var candidate = library
        try candidate.removeScenario(id)
        if candidate.activeScenarioID != library.activeScenarioID {
            cancelGeneration()
        }
        library = candidate
        commit()
    }

    /// Shows another scenario everywhere (widgets, watch, Siri, export).
    public func activateScenario(_ id: Scenario.ID) throws {
        guard id != library.activeScenarioID else { return }
        var candidate = library
        try candidate.activateScenario(id)
        // A run under way belongs to the scenario that was active.
        cancelGeneration()
        library = candidate
        commit()
    }

    // MARK: Locks

    public var lockedPlacements: [Placement] { library.lockedPlacements }

    public func isLocked(_ placementID: String) -> Bool {
        library.isLocked(placementID)
    }

    public func setLocked(_ locked: Bool, placementID: String) {
        guard library.isLocked(placementID) != locked else { return }
        library.setLocked(locked, placementID: placementID)
        commit()
    }

    public func unlockAll() {
        guard !library.lockedPlacements.isEmpty else { return }
        library.unlockAll()
        commit()
    }

    /// Generates everything again except the locked sessions, which keep
    /// their day, time and room. The result replaces the active scenario's
    /// schedule, locks included.
    public func regenerateRest(with options: GenerationOptions) {
        cancelGeneration()
        generation = .running(nil)
        let dataset = library.dataset
        let locked = library.lockedPlacements
        let scenarioID = library.activeScenarioID
        generationTask = Task {
            let outcome = await Generator.generate(dataset, options: options, locked: locked) { progress in
                Task { @MainActor [weak self] in
                    guard let self, self.generation.isRunning else { return }
                    self.generation = .running(progress)
                }
            }
            guard !Task.isCancelled else { return }
            if case .scheduled(let schedule) = outcome,
               dataset == self.library.dataset,
               scenarioID == self.library.activeScenarioID {
                self.library.schedule = schedule
                self.commit()
            }
            self.generation = .finished(outcome)
        }
    }
}

// MARK: - Assignments

extension Store {
    /// Homework, exams, readings and projects, in the order they were added.
    public var assignments: [Assignment] { library.assignments }

    /// Adds `assignment`, or replaces the one with the same identifier.
    /// Refused without a title, or when the library would no longer fit in
    /// iCloud key-value storage; nothing changes then.
    public func saveAssignment(_ assignment: Assignment) throws {
        var candidate = library
        try candidate.saveAssignment(assignment)
        if let data = try? candidate.encoded(), data.count >= Self.cloudLimit {
            throw AssignmentError.tooLarge
        }
        library = candidate
        commit()
    }

    public func removeAssignments(_ ids: Set<Assignment.ID>) {
        guard library.assignments.contains(where: { ids.contains($0.id) }) else { return }
        library.removeAssignments(ids)
        commit()
    }

    public func setAssignmentDone(_ done: Bool, id: Assignment.ID) {
        guard let current = library.assignment(id), current.isDone != done else { return }
        try? library.setAssignmentDone(done, id: id)
        commit()
    }

    /// Done becomes to do, and the other way round.
    public func toggleAssignmentDone(_ id: Assignment.ID) {
        guard let current = library.assignment(id) else { return }
        setAssignmentDone(!current.isDone, id: id)
    }
}
