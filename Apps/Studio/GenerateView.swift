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
    @State private var successes = 0
    @State private var failures = 0
    @State private var offer: UpgradeReason?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(Entitlements.self) private var entitlements

    /// Which of the three screens is up, for the cross-fade between them.
    private enum Phase: Equatable {
        case settings, running, outcome
    }

    private var phase: Phase {
        switch store.generation {
        case .idle: .settings
        case .running: .running
        case .finished: .outcome
        }
    }

    private var seed: UInt64? {
        UInt64(seedText.trimmingCharacters(in: .whitespaces))
    }

    private var seedIsInvalid: Bool {
        usesFixedSeed && seed == nil
    }

    /// Au-delà de la limite de cours du niveau (par exemple après l’import
    /// d’un fichier de la version de bureau) : les données restent
    /// entières, seule la génération demande le niveau qui suffit.
    private var exceedsCourseLimit: Bool {
        !entitlements.canGenerate(courseCount: store.dataset.courses.count)
    }

    private var generationReason: UpgradeReason {
        .generate(courses: store.dataset.courses.count)
    }

    /// Sessions pinned in the scenario on display.
    private var lockedCount: Int { store.lockedPlacements.count }

    private var regenerateRestHint: String {
        if exceedsCourseLimit {
            return String(localized: "Ouvre l’offre d’\(generationReason.requiredTier.title).")
        }
        if !entitlements.allows(.scenarios) {
            return String(localized: "Fait partie d’OptiHoraire Pro\u{00A0}: ouvre l’offre.")
        }
        return String(localized: "Garde en place \(lockedCount) séances verrouillées.")
    }

    private var options: GenerationOptions {
        GenerationOptions(
            priority: priority,
            schedulesToCompare: schedulesToCompare,
            searchLimit: searchLimit,
            seed: usesFixedSeed ? seed : nil)
    }

    /// « Régénérer le reste » keeps the locked sessions in place (OptiHoraire
    /// Pro); otherwise everything is generated anew and the locks go.
    private func start(keepingLocks: Bool) {
        guard !exceedsCourseLimit else {
            offer = generationReason
            return
        }
        if keepingLocks {
            guard entitlements.allows(.scenarios) else {
                offer = .capability(.scenarios)
                return
            }
            store.regenerateRest(with: options)
        } else {
            store.generate(with: options)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                switch store.generation {
                case .idle:
                    settings
                        .transition(.opacity)
                case .running(let progress):
                    RunningView(progress: progress) { store.cancelGeneration() }
                        .transition(.opacity)
                case .finished(let outcome):
                    OutcomeView(outcome: outcome) {
                        store.acknowledgeGeneration()
                    } close: {
                        store.acknowledgeGeneration()
                        dismiss()
                    }
                    .transition(.opacity)
                }
            }
            // A short cross-fade: the screen changes state in place, nothing
            // travels, so the same motion suits Reduce Motion.
            .animation(.easeOut(duration: reduceMotion ? 0.15 : 0.25), value: phase)
            .navigationTitle("Générer l’horaire")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .upgradeOffer($offer)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(store.generation.isRunning ? String(localized: "Arrêter") : String(localized: "Fermer")) {
                        store.cancelGeneration()
                        store.acknowledgeGeneration()
                        dismiss()
                    }
                }
            }
        }
        .interactiveDismissDisabled(store.generation.isRunning)
        // Haptics only for the outcome that matters; stopping on purpose is silent.
        .haptic(.success, trigger: successes)
        .haptic(.error, trigger: failures)
        .onChange(of: store.generation.isRunning) { wasRunning, isRunning in
            if isRunning, !wasRunning {
                AccessibilityNotification.Announcement(String(localized: "Génération en cours")).post()
            }
            guard wasRunning, !isRunning, case .finished(let outcome) = store.generation else { return }
            switch outcome {
            case .scheduled(let schedule):
                successes += 1
                AccessibilityNotification.Announcement(String(localized: "Horaire prêt. \(OutcomeView.summary(of: schedule))")).post()
            case .failed(let reasons, _):
                failures += 1
                AccessibilityNotification.Announcement(
                    String(localized: "Aucun horaire trouvé. \(reasons.count) raisons dans la liste.")).post()
            case .cancelled:
                AccessibilityNotification.Announcement(String(localized: "Génération arrêtée")).post()
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 520)
        #endif
    }

    private var settings: some View {
        Form {
            if exceedsCourseLimit {
                Section {
                    PlusNotice(reason: generationReason) {
                        offer = generationReason
                    }
                }
            }

            if lockedCount > 0 {
                Section {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(lockedCount) séances verrouillées")
                                .font(.headline)
                            Text("«\u{00A0}Régénérer le reste\u{00A0}» les garde à leur jour, leur heure et leur local, et place tout le reste autour. «\u{00A0}Tout régénérer\u{00A0}» les libère.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } icon: {
                        Image(systemName: "lock.fill")
                    }
                    .accessibilityElement(children: .combine)
                }
            }

            if store.scenarios.count > 1 {
                Section {
                    LabeledContent("Scénario", value: store.activeScenario.name)
                } footer: {
                    Text("L’horaire obtenu remplace celui de ce scénario\u{00A0}; les autres ne changent pas.")
                }
            }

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
                                   value: searchLimit.formatted(.number))
                }
                Toggle("Tirage reproductible", isOn: $usesFixedSeed.animation(reduceMotion ? nil : .default))
                if usesFixedSeed {
                    TextField("Graine", text: $seedText, prompt: Text("Par exemple 42"))
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                    if seedIsInvalid, !seedText.isEmpty {
                        FormError(message: String(localized: "La graine est un nombre entier positif."))
                    }
                }
            }
        }
        .formStyle(.grouped)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                if lockedCount > 0 {
                    Button {
                        start(keepingLocks: true)
                    } label: {
                        Label("Régénérer le reste", systemImage: "arrow.triangle.2.circlepath")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .disabled(seedIsInvalid)
                    .accessibilityInputLabels([Text("Régénérer le reste"), Text("Générer le reste")])
                    .accessibilityHint(regenerateRestHint)
                    .accessibilityIdentifier(ScreenshotID.generateStart)

                    Button {
                        start(keepingLocks: false)
                    } label: {
                        Text("Tout régénérer")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(seedIsInvalid)
                    .accessibilityInputLabels([Text("Tout régénérer")])
                    .accessibilityHint("Libère les séances verrouillées et génère tout l’horaire.")
                } else {
                    Button {
                        start(keepingLocks: false)
                    } label: {
                        Text(exceedsCourseLimit ? String(localized: "Générer avec \(generationReason.requiredTier.title)") : String(localized: "Générer"))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .disabled(seedIsInvalid)
                    .accessibilityInputLabels([Text("Générer"), Text("Générer l’horaire"), Text("Lancer")])
                    .accessibilityIdentifier(ScreenshotID.generateStart)
                    .accessibilityHint(exceedsCourseLimit ? String(localized: "Ouvre l’offre d’\(generationReason.requiredTier.title).") : "")
                }
            }
            .padding()
            .background(.bar)
        }
    }
}

private struct RunningView: View {
    let progress: GenerationProgress?
    let cancel: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var fraction: Double { progress?.fraction ?? 0 }

    private var percent: String {
        fraction.formatted(.percent.precision(.fractionLength(0)))
    }

    var body: some View {
        let compared = progress?.statistics.schedulesCompared ?? 0
        let examined = progress?.statistics.placementsExamined ?? 0
        // Centred when it fits; scrolls at the largest text sizes.
        ViewThatFits(in: .vertical) {
            content(compared: compared, examined: examined)
                .frame(maxHeight: .infinity)
            ScrollView {
                content(compared: compared, examined: examined)
            }
        }
    }

    private func content(compared: Int, examined: Int) -> some View {
        VStack(spacing: 28) {
            // A determinate bar: VoiceOver reads its percentage as the value.
            ProgressView(value: fraction) {
                Text("Génération de l’horaire")
                    .font(.headline)
            } currentValueLabel: {
                Text(percent)
                    .monospacedDigit()
            }
            .progressViewStyle(.linear)
            .frame(maxWidth: 320)
            .accessibilityValue(percent)
            .accessibilityIdentifier(ScreenshotID.generationRunning)

            VStack(spacing: 6) {
                Text("\(compared) horaires comparés")
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .contentTransition(reduceMotion ? .identity : .numericText(value: Double(compared)))
                Text("\(examined) placements examinés")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(reduceMotion ? .identity : .numericText(value: Double(examined)))
                if let score = progress?.bestScore {
                    Text("Meilleur score\u{00A0}: \(score)")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.center)
            .accessibilityElement(children: .combine)
            // Digits roll only when motion is welcome; otherwise they just change.
            .animation(reduceMotion ? nil : .snappy, value: examined)

            Button("Arrêter", role: .cancel, action: cancel)
                .buttonStyle(.bordered)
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
                Label {
                    Text("Horaire prêt")
                } icon: {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            } description: {
                Text(Self.summary(of: schedule))
            } actions: {
                Button("Voir l’horaire", action: close)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier(ScreenshotID.showSchedule)
            }
        case .failed(let reasons, _):
            List {
                Section {
                    ForEach(reasons, id: \.self) { reason in
                        Text(reason)
                    }
                } header: {
                    Label {
                        Text("Aucun horaire trouvé")
                            .foregroundStyle(.primary)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                    .font(.headline)
                    .textCase(nil)
                    .accessibilityAddTraits(.isHeader)
                }
                Section {
                    Button("Modifier les réglages", action: adjust)
                }
            }
        case .cancelled:
            ContentUnavailableView("Génération arrêtée", systemImage: "stop.circle")
        }
    }

    static func summary(of schedule: Schedule) -> String {
        let stats = schedule.statistics
        let compared = String(localized: "\(stats.schedulesCompared) horaires comparés")
        let waiting = Week.duration(minutes: schedule.evaluation.gaps * Week.minutesPerSlot)
        var text = String(localized: "\(compared)\u{00A0}; \(waiting) d’attente cumulée.")
        if !stats.isExhaustive {
            text += " " + String(localized: "Le meilleur du lot exploré a été retenu.")
        }
        return text
    }
}
