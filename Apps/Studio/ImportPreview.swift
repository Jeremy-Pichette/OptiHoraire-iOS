import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
import OptiKit
import OptiInterface

/// What an import would add, and what it would collide with, before
/// anything changes. The overlap policy decides what happens to clashes.
struct ImportPreview: View {
    let pending: PendingImport
    let finished: ([AgendaEvent]) -> Void

    @Environment(Store.self) private var store
    @Environment(Entitlements.self) private var entitlements
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var excluded: Set<UUID> = []
    @State private var offer: UpgradeReason?

    init(pending: PendingImport, finished: @escaping ([AgendaEvent]) -> Void) {
        self.pending = pending
        self.finished = finished
        _name = State(initialValue: pending.calendarName)
    }

    private var calendarName: String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? pending.calendarName : trimmed
    }

    var body: some View {
        let policy = store.agenda.policy
        let candidates = store.agenda.preview(pending.events)
        let clashing = candidates.filter { !$0.clashes.isEmpty }.count
        NavigationStack {
            Form {
                // Dit avant tout ce qui manque pour ajouter ; renommer pour
                // rejoindre un calendrier existant lève la limite à l’instant.
                if let blocked = blockedReason {
                    Section {
                        PlusNotice(reason: blocked) {
                            offer = blocked
                        }
                    }
                }

                Section {
                    TextField("Nom du calendrier", text: $name)
                } footer: {
                    Text(summary)
                }

                if clashing > 0 {
                    Section {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(clashing) événements en chevauchent d’autres")
                                    .font(.headline)
                                Text(policyNote(policy))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            // The symbol differs by rule, so the colour is never
                            // the only cue.
                            Image(systemName: policy == .refuse ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(policy == .refuse ? .red : .orange)
                                .accessibilityHidden(true)
                        }
                        .accessibilityElement(children: .combine)
                        if policy != .allow {
                            Button("Décocher ceux qui chevauchent") {
                                excluded.formUnion(candidates.filter { !$0.clashes.isEmpty }.map(\.id))
                            }
                            .disabled(candidates.allSatisfy { $0.clashes.isEmpty || excluded.contains($0.id) })
                        }
                    }
                }

                Section {
                    ForEach(candidates) { candidate in
                        CandidateRow(
                            candidate: candidate,
                            policy: policy,
                            isIncluded: inclusion(of: candidate.id))
                    }
                } header: {
                    HStack {
                        Text("Événements")
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        Button(excluded.isEmpty ? String(localized: "Tout décocher") : String(localized: "Tout cocher")) {
                            if excluded.isEmpty {
                                excluded = Set(pending.events.map(\.id))
                            } else {
                                excluded = []
                            }
                        }
                        .font(.subheadline)
                        #if os(iOS)
                        .textCase(nil)
                        #endif
                    }
                }
            }
            .formStyle(.grouped)
            .upgradeOffer($offer)
            .navigationTitle("Importer")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ajouter") { commit() }
                        .disabled(includedCount == 0)
                        .accessibilityHint(addHint)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 540)
        #endif
    }

    private var includedCount: Int {
        pending.events.count(where: { !excluded.contains($0.id) })
    }

    private var summary: String {
        let count = pending.events.count
        let skipped = pending.skipped
        var text = String(localized: "\(count) événements.")
        let weekly = pending.events.filter(\.isWeekly).count
        if weekly > 0 {
            text += " " + String(localized: "\(weekly) reviennent chaque semaine.")
        }
        if skipped > 0 {
            text += " " + String(localized: "\(skipped) laissés de côté (journées entières, annulés ou passés).")
        }
        return text
    }

    private func policyNote(_ policy: OverlapPolicy) -> String {
        switch policy {
        case .refuse: String(localized: "Avec la règle « Refuser », ils ne seront pas ajoutés. Changez la règle dans Réglages pour les garder.")
        case .ask: String(localized: "Ils seront ajoutés et signalés : vous choisirez ensuite lesquels garder.")
        case .allow: String(localized: "Ils seront ajoutés tels quels.")
        }
    }

    private func inclusion(of id: UUID) -> Binding<Bool> {
        Binding {
            !excluded.contains(id)
        } set: { included in
            if included { excluded.remove(id) } else { excluded.insert(id) }
        }
    }

    private var addHint: String {
        let count = includedCount
        if count == 0 { return String(localized: "Cochez au moins un événement.") }
        if let blocked = blockedReason { return String(localized: "Demande \(blocked.requiredTier.title)\u{00A0}; ouvre l’offre.") }
        return String(localized: "Ajoute \(count) événements.")
    }

    /// Ce qu’il manque pour ajouter, selon l’origine et les calendriers déjà
    /// importés ; nil quand l’import est permis.
    private var blockedReason: UpgradeReason? {
        let capability: Capability? = switch pending.origin {
        case .deviceCalendars:
            entitlements.allows(.deviceCalendars) ? nil : .deviceCalendars
        case .generatedSchedule:
            entitlements.allows(.agendaFromSchedule) ? nil : .agendaFromSchedule
        case .file:
            entitlements.canImport(into: calendarName, existing: store.agenda.calendars) ? nil : .multipleCalendars
        }
        return capability.map(UpgradeReason.capability)
    }

    private func commit() {
        if let blocked = blockedReason {
            offer = blocked
            return
        }
        let colorIndex = store.agenda.calendars.contains(calendarName)
            ? store.agenda.colorIndex(forCalendar: calendarName)
            : store.agenda.nextColorIndex
        let events = pending.events
            .filter { !excluded.contains($0.id) }
            .map { event in
                var event = event
                event.calendar = calendarName
                event.colorIndex = colorIndex
                return event
            }
        let refused = store.importEvents(events)
        let added = events.count - refused.count
        Spoken.announce(String(localized: "\(added) événements ajoutés."))
        dismiss()
        finished(refused)
    }
}

private struct CandidateRow: View {
    let candidate: ImportCandidate
    let policy: OverlapPolicy
    @Binding var isIncluded: Bool

    var body: some View {
        Toggle(isOn: $isIncluded) {
            VStack(alignment: .leading, spacing: 4) {
                EventRow(event: candidate.event, showsDay: true)
                if !clashText.isEmpty {
                    // Coloured symbol, legible text: orange and red text
                    // fall short of 4.5:1 on a light background.
                    Label {
                        Text(clashText)
                            .foregroundStyle(.secondary)
                    } icon: {
                        Image(systemName: policy == .refuse ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(policy == .refuse ? .red : .orange)
                    }
                    .font(.caption)
                    .padding(.leading, 14)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenLabel)
        }
        .accessibilityInputLabels([Text(candidate.event.title)])
    }

    private var clashText: String {
        guard let first = candidate.clashes.first else { return "" }
        let others = candidate.clashes.count - 1
        if others == 0 { return String(localized: "Chevauche « \(first.title) »") }
        let more = String(localized: "et \(others) autres")
        return String(localized: "Chevauche « \(first.title) » \(more)")
    }

    private var spokenLabel: String {
        var text = Spoken.event(candidate.event, showsDay: true)
        if !clashText.isEmpty {
            text += ". \(clashText)"
            if policy == .refuse { text += ", " + String(localized: "ne sera pas ajouté") }
        }
        return text
    }
}

/// Picks which device calendars to bring in, grouped by account.
struct CalendarChooser: View {
    let chosen: (PendingImport) -> Void

    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    #if os(iOS) || os(visionOS)
    @Environment(\.openURL) private var openURL
    #endif
    @State private var sources: [DeviceCalendars.Source]?
    @State private var selection: Set<String> = []
    /// Access was refused or Calendar is missing: nothing to pick from.
    @State private var accessError: String?
    /// The chosen calendars had nothing to bring in; the list stays.
    @State private var notice: String?
    @State private var isLoading = false

    var body: some View {
        NavigationStack {
            Group {
                if let accessError {
                    ContentUnavailableView {
                        Label("Accès impossible", systemImage: "calendar.badge.exclamationmark")
                    } description: {
                        Text(accessError)
                    } actions: {
                        #if os(iOS) || os(visionOS)
                        Button("Ouvrir Réglages") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                        #endif
                    }
                } else if let sources {
                    if sources.isEmpty {
                        ContentUnavailableView(
                            "Aucun calendrier",
                            systemImage: "calendar",
                            description: Text("Cet appareil n’a aucun calendrier à importer."))
                    } else {
                        list(sources)
                    }
                } else {
                    ProgressView("Chargement des calendriers…")
                }
            }
            .navigationTitle("Calendriers")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isLoading {
                        ProgressView()
                            .accessibilityLabel("Lecture des événements")
                    } else {
                        Button("Suivant") { load() }
                            .disabled(selection.isEmpty)
                            .accessibilityHint(selection.isEmpty ? String(localized: "Choisissez au moins un calendrier.") : "")
                    }
                }
            }
        }
        .task {
            do {
                sources = try await DeviceCalendars.sources()
            } catch {
                accessError = error.localizedDescription
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 420)
        #endif
    }

    private func list(_ sources: [DeviceCalendars.Source]) -> some View {
        let accounts = sources.reduce(into: [String]()) { names, source in
            if names.last != source.account { names.append(source.account) }
        }
        return List {
            ForEach(accounts, id: \.self) { account in
                Section(account) {
                    ForEach(sources.filter { $0.account == account }) { source in
                        row(source)
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let notice {
                Label {
                    Text(notice)
                } icon: {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(.tint)
                }
                .font(.callout)
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.background.secondary)
            }
        }
    }

    private func row(_ source: DeviceCalendars.Source) -> some View {
        let isSelected = selection.contains(source.id)
        return Button {
            if isSelected { selection.remove(source.id) } else { selection.insert(source.id) }
            notice = nil
        } label: {
            HStack {
                Text(source.title)
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityInputLabels([Text(source.title)])
    }

    private func load() {
        let titles = sources?.filter { selection.contains($0.id) }.map(\.title) ?? []
        let name = titles.count == 1 ? titles[0] : String(localized: "Calendrier")
        let ids = selection
        let colorIndex = store.agenda.nextColorIndex
        isLoading = true
        notice = nil
        Task {
            defer { isLoading = false }
            do {
                let events = try await DeviceCalendars.events(in: ids, calendarName: name, colorIndex: colorIndex)
                guard !events.isEmpty else {
                    let weeks = DeviceCalendars.weeksAhead
                    let text = String(localized: "Aucun événement à l’horaire dans les \(weeks) prochaines semaines. Choisissez d’autres calendriers.")
                    notice = text
                    Spoken.announce(text)
                    return
                }
                chosen(PendingImport(events: events, calendarName: name, origin: .deviceCalendars))
                dismiss()
            } catch {
                accessError = error.localizedDescription
            }
        }
    }
}
