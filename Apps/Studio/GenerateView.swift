import SwiftUI
import OptiKit
import OptiInterface

/// Settings for one generation run, then live progress, then the outcome.
struct GenerateView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss

    @AppStorage("priority") private var priority = Priority.balanced
    @AppStorage("schedulesToCompare") private var schedulesToCompare = 100
    @AppStorage("searchLimit") private var searchLimit = 100_000
    @State private var usesFixedSeed = false
    @State private var seedText = ""
    @State private var finished = 0
    @State private var succeeded = false

    var body: some View {
        NavigationStack {
            Group {
                switch store.generation {
                case .idle:
                    settings
                case .running(let progress):
                    RunningView(progress: progress) { store.cancelGeneration() }
                case .finished(let outcome):
                    OutcomeView(outcome: outcome) {
                        store.acknowledgeGeneration()
                    } close: {
                        store.acknowledgeGeneration()
                        dismiss()
                    }
                }
            }
            .navigationTitle("Générer l’horaire")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(store.generation.isRunning ? "Arrêter" : "Fermer") {
                        store.cancelGeneration()
                        store.acknowledgeGeneration()
                        dismiss()
                    }
                }
            }
        }
        .interactiveDismissDisabled(store.generation.isRunning)
        .haptic(succeeded ? .success : .warning, trigger: finished)
        .onChange(of: store.generation.isRunning) { wasRunning, isRunning in
            guard wasRunning, !isRunning else { return }
            if case .finished(.scheduled) = store.generation {
                succeeded = true
            } else {
                succeeded = false
            }
            finished += 1
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 520)
        #endif
    }

    private var settings: some View {
        Form {
            Section {
                Picker("Priorité", selection: $priority) {
                    ForEach(Priority.allCases, id: \.self) { priority in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(priority.label)
                            Text(priority.summary)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .tag(priority)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text("Priorité")
            }

            Section {
                Stepper(value: $schedulesToCompare, in: 10...GenerationOptions.scheduleRange.upperBound, step: 10) {
                    LabeledContent("Horaires à comparer", value: "\(schedulesToCompare)")
                }
            } footer: {
                Text("Plusieurs horaires valides sont construits, puis le meilleur selon la priorité est conservé.")
            }

            Section("Options avancées") {
                Stepper(value: $searchLimit, in: 10_000...2_000_000, step: 10_000) {
                    LabeledContent("Placements examinés au plus",
                                   value: searchLimit.formatted(.number.locale(Locale(identifier: "fr_CA"))))
                }
                Toggle("Tirage reproductible", isOn: $usesFixedSeed.animation())
                if usesFixedSeed {
                    TextField("Graine", text: $seedText, prompt: Text("Par exemple 42"))
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                }
            }
        }
        .formStyle(.grouped)
        .safeAreaInset(edge: .bottom) {
            Button {
                store.generate(with: GenerationOptions(
                    priority: priority,
                    schedulesToCompare: schedulesToCompare,
                    searchLimit: searchLimit,
                    seed: usesFixedSeed ? UInt64(seedText) : nil))
            } label: {
                Text("Générer")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .padding()
            .background(.bar)
        }
    }
}

private struct RunningView: View {
    let progress: GenerationProgress?
    let cancel: () -> Void

    var body: some View {
        VStack(spacing: 28) {
            Spacer()
            ProgressView(value: progress?.fraction ?? 0)
                .progressViewStyle(.linear)
                .frame(maxWidth: 320)
            VStack(spacing: 6) {
                Text("\(progress?.statistics.schedulesCompared ?? 0) horaire(s) comparé(s)")
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .contentTransition(.numericText())
                Text("\(progress?.statistics.placementsExamined ?? 0) placements examinés")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                if let score = progress?.bestScore {
                    Text("Meilleur score : \(score)")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .animation(.snappy, value: progress?.statistics.placementsExamined)
            Button("Arrêter", role: .cancel, action: cancel)
                .buttonStyle(.bordered)
            Spacer()
        }
        .padding()
        .frame(maxWidth: .infinity)
    }
}

private struct OutcomeView: View {
    let outcome: GenerationOutcome
    let adjust: () -> Void
    let close: () -> Void

    var body: some View {
        switch outcome {
        case .scheduled(let schedule):
            ContentUnavailableView {
                Label("Horaire prêt", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } description: {
                Text(summary(of: schedule))
            } actions: {
                Button("Voir l’horaire", action: close)
                    .buttonStyle(.borderedProminent)
            }
        case .failed(let reasons, _):
            List {
                Section {
                    ForEach(reasons, id: \.self) { reason in
                        Text(reason)
                    }
                } header: {
                    Label("Aucun horaire trouvé", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.headline)
                        .textCase(nil)
                }
                Section {
                    Button("Modifier les réglages", action: adjust)
                }
            }
        case .cancelled:
            ContentUnavailableView("Génération arrêtée", systemImage: "stop.circle")
        }
    }

    private func summary(of schedule: Schedule) -> String {
        let stats = schedule.statistics
        var text = "\(stats.schedulesCompared) horaire(s) comparé(s); "
            + "\(Week.duration(minutes: schedule.evaluation.gaps * Week.minutesPerSlot)) d’attente cumulée."
        if !stats.isExhaustive {
            text += " Le meilleur du lot exploré a été retenu."
        }
        return text
    }
}
