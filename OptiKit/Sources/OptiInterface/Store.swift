import Foundation
import Observation
import OptiKit
#if canImport(WidgetKit) && !os(visionOS)
import WidgetKit
#endif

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
            LibraryStore.scope = scope
            reloadWidgets()
        }
    }

    /// Which half of the app is in use; `nil` until the user picks.
    public var mode: AppMode? {
        didSet {
            LibraryStore.mode = mode
            reloadWidgets()
        }
    }

    @ObservationIgnored private var generationTask: Task<Void, Never>?
    @ObservationIgnored private var cloudObserver: (any NSObjectProtocol)?

    private static let cloudKey = "bibliotheque"
    /// iCloud key-value storage allows 1 MB per key.
    private static let cloudLimit = 1_000_000

    public init() {
        library = LibraryStore.load() ?? Library()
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

    public func loadSample() {
        library = Library(dataset: .sample, agenda: library.agenda)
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
        var imported = Library(dataset: contents.dataset, agenda: library.agenda)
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
        try? LibraryStore.save(library)
        if let data = try? library.encoded(), data.count < Self.cloudLimit {
            NSUbiquitousKeyValueStore.default.set(data, forKey: Self.cloudKey)
        }
        reloadWidgets()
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
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.adoptCloudCopy()
            }
        }
        NSUbiquitousKeyValueStore.default.synchronize()
        adoptCloudCopy()
    }

    /// Keeps whichever copy was edited last.
    private func adoptCloudCopy() {
        guard let data = NSUbiquitousKeyValueStore.default.data(forKey: Self.cloudKey),
              let remote = try? Library.decode(data),
              remote.modifiedAt > library.modifiedAt
        else { return }
        library = remote
        if !scope.exists(in: remote.dataset) {
            scope = .everyone
        }
        refreshProblems()
        try? LibraryStore.save(library)
        reloadWidgets()
    }

    private func reloadWidgets() {
        #if canImport(WidgetKit) && !os(visionOS)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}
