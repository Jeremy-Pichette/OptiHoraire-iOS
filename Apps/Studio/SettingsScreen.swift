import SwiftUI
import OptiKit
import OptiInterface

struct SettingsScreen: View {
    @Environment(Store.self) private var store
    @Environment(Entitlements.self) private var entitlements
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var calendarToRemove: String?
    @State private var offer: UpgradeReason?
    @State private var managesSubscription = false
    @State private var redeemsCode = false
    @State private var isRestoring = false
    @State private var restoreMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                if SubscriptionSales.isEnabled {
                    plusSection
                }

                Section {
                    Picker("Utilisation", selection: mode) {
                        ForEach(AppMode.allCases, id: \.self) { mode in
                            Label(mode.title, systemImage: mode.systemImage).tag(mode)
                        }
                    }
                    #if !os(macOS)
                    .pickerStyle(.inline)
                    #endif
                    .labelsHidden()
                } header: {
                    Text("Utilisation")
                } footer: {
                    Text(mode.wrappedValue.summary)
                }

                if mode.wrappedValue.includesAgenda {
                    Section {
                        // Three segments no longer fit at the accessibility
                        // text sizes; a menu keeps every word readable.
                        if typeSize.isAccessibilitySize {
                            Picker("Quand deux événements se chevauchent", selection: policy) {
                                ForEach(OverlapPolicy.allCases, id: \.self) { Text($0.label).tag($0) }
                            }
                            .pickerStyle(.menu)
                        } else {
                            Picker("Quand deux événements se chevauchent", selection: policy) {
                                ForEach(OverlapPolicy.allCases, id: \.self) { Text($0.label).tag($0) }
                            }
                            .pickerStyle(.segmented)
                        }
                    } header: {
                        Text("Chevauchements")
                    } footer: {
                        Text(policy.wrappedValue.summary)
                    }

                    if !store.agenda.calendars.isEmpty {
                        Section("Calendriers") {
                            ForEach(store.agenda.calendars, id: \.self) { name in
                                CalendarRow(name: name, isVisible: visibility(of: name)) {
                                    calendarToRemove = name
                                }
                            }
                        }
                    }
                }

                // Rappels avant les cours (Reminders/ReminderSettings.swift).
                ReminderSettingsSection()
                // Rappels de devoirs (Assignments/AssignmentReminders.swift).
                AssignmentReminderSettingsSection(offer: $offer)
                LiveActivitySettingsSection(offer: $offer)

                if !SubscriptionSales.isEnabled {
                    aboutSection
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Réglages")
            .upgradeOffer($offer)
            .onAppear {
                // Capture de l’écran d’abonnement pour la revue.
                if ScreenshotSupport.showsSubscription { offer = .discover }
            }
            // Codes d’offre (iOS, iPadOS, visionOS, macOS 15).
            .offerCodeRedemption(isPresented: $redeemsCode) { _ in
                Task { await entitlements.refresh() }
            }
            #if !os(macOS)
            // La feuille système de gestion des abonnements (absente du SDK
            // macOS 26 : sur Mac, un lien vers le compte App Store).
            .manageSubscriptionsSheet(isPresented: $managesSubscription)
            #endif
            .alert("Restaurer les achats", isPresented: Binding(get: { restoreMessage != nil }, set: { if !$0 { restoreMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(restoreMessage ?? "")
            }
            .confirmationDialog(
                "Retirer le calendrier « \(calendarToRemove ?? "") » ?",
                isPresented: Binding(get: { calendarToRemove != nil }, set: { if !$0 { calendarToRemove = nil } }),
                titleVisibility: .visible
            ) {
                Button("Retirer ses événements", role: .destructive) {
                    if let name = calendarToRemove {
                        store.updateAgenda { $0.removeCalendar(name) }
                    }
                }
            } message: {
                Text("Les événements importés de ce calendrier quittent votre emploi du temps. Le fichier ou le calendrier d’origine n’est pas touché.")
            }
        }
    }

    // MARK: Abonnements

    private var plusSection: some View {
        Section {
            PlusStatusRow(status: entitlements.status)

            if entitlements.isSubscribed {
                #if os(macOS)
                Link(destination: Legal.manageSubscriptionsURL) {
                    Label("Gérer l’abonnement", systemImage: "creditcard")
                }
                .help("Ouvre vos abonnements dans l’App Store.")
                #else
                Button {
                    managesSubscription = true
                } label: {
                    Label("Gérer l’abonnement", systemImage: "creditcard")
                }
                .accessibilityHint("Changer de formule ou annuler, dans la fenêtre de l’App Store.")
                #endif
            }
            // Gratuit : les deux niveaux ; Plus : passer à Pro.
            if entitlements.status != .checking, entitlements.tier < .pro {
                Button {
                    offer = .discover
                } label: {
                    Label(entitlements.tier == .plus
                          ? String(localized: "Passer à OptiHoraire Pro")
                          : String(localized: "Découvrir Plus et Pro"),
                          systemImage: "sparkles")
                }
                .accessibilityHint("Formules, prix et essai gratuit.")
            }

            Button {
                redeemsCode = true
            } label: {
                Label("Utiliser un code", systemImage: "giftcard")
            }
            .accessibilityHint("Échange un code d’offre dans la fenêtre de l’App Store.")

            Button {
                Task {
                    isRestoring = true
                    restoreMessage = await entitlements.restore()
                    isRestoring = false
                    if restoreMessage == nil, entitlements.isSubscribed {
                        Spoken.announce(String(localized: "Abonnement restauré."))
                    }
                }
            } label: {
                HStack {
                    Label("Restaurer les achats", systemImage: "arrow.clockwise")
                    if isRestoring {
                        Spacer()
                        ProgressView()
                            .accessibilityLabel("Restauration en cours")
                    }
                }
            }
            .disabled(isRestoring)
            .accessibilityHint("Retrouve un abonnement déjà payé avec votre identifiant Apple.")

            Link(destination: Legal.termsURL) {
                Label("Conditions d’utilisation", systemImage: "doc.text")
            }
            Link(destination: Legal.privacyURL) {
                Label("Politique de confidentialité", systemImage: "hand.raised")
            }
        } header: {
            Text("Abonnement")
        } footer: {
            Text("Gratuit pour tous\u{00A0}: consulter l’horaire, les widgets, la montre, l’Apple TV, Siri, la synchronisation iCloud, l’emploi du temps avec un calendrier importé et la planification jusqu’à \(PlanLimits.freeCourses)\u{00A0}cours. Plus\u{00A0}: l’emploi du temps complet, les devoirs et examens, et jusqu’à \(PlanLimits.plusCourses)\u{00A0}cours. Pro\u{00A0}: la planification sans limite.")
        }
    }

    /// Sans vente d’abonnements, la politique de confidentialité garde sa
    /// place (elle était dans la section Abonnement).
    private var aboutSection: some View {
        Section {
            Link(destination: Legal.privacyURL) {
                Label("Politique de confidentialité", systemImage: "hand.raised")
            }
        }
    }

    private var mode: Binding<AppMode> {
        Binding { store.mode ?? .both } set: { store.mode = $0 }
    }

    private var policy: Binding<OverlapPolicy> {
        Binding { store.agenda.policy } set: { value in store.updateAgenda { $0.policy = value } }
    }

    private func visibility(of name: String) -> Binding<Bool> {
        Binding {
            !store.agenda.hiddenCalendars.contains(name)
        } set: { visible in
            store.updateAgenda { book in
                if visible { book.hiddenCalendars.remove(name) } else { book.hiddenCalendars.insert(name) }
            }
        }
    }
}

private struct CalendarRow: View {
    let name: String
    @Binding var isVisible: Bool
    let remove: () -> Void

    @Environment(Store.self) private var store

    var body: some View {
        let count = store.agenda.events.filter { $0.calendar == name }.count
        HStack {
            Toggle(isOn: $isVisible) {
                HStack(spacing: 10) {
                    Circle()
                        .fill(Palette.calendarColor(store.agenda.colorIndex(forCalendar: name)))
                        .frame(width: 10, height: 10)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading) {
                        Text(name)
                        Text("\(count) événements")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .accessibilityHint("Affiche ou masque ce calendrier dans l’emploi du temps.")
            .accessibilityInputLabels([Text(name), Text("Afficher \(name)")])
            Button("Retirer « \(name) »", systemImage: "trash", role: .destructive, action: remove)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Retirer ce calendrier et ses événements")
                .accessibilityInputLabels([Text("Retirer \(name)")])
        }
        .contextMenu {
            Toggle("Afficher dans l’emploi du temps", isOn: $isVisible)
            Button("Retirer le calendrier…", systemImage: "trash", role: .destructive, action: remove)
        }
        #if os(iOS)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            // Not a destructive role: the row stays until the dialog is answered.
            Button("Retirer", systemImage: "trash", action: remove)
                .tint(.red)
        }
        #endif
    }
}

/// L’état de l’abonnement, en une phrase lue d’un trait.
private struct PlusStatusRow: View {
    let status: Entitlements.Status

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                ForEach(details, id: \.self) { line in
                    Text(line)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if status == .checking {
                Spacer(minLength: 0)
                ProgressView()
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch status {
        case .checking: "hourglass"
        case .free: "person.crop.circle"
        case .subscribed: "checkmark.seal.fill"
        }
    }

    private var title: String {
        switch status {
        case .checking: String(localized: "Vérification de l’abonnement…")
        case .free: String(localized: "Version gratuite")
        case .subscribed(let subscription): String(localized: "\(subscription.tier.title) actif")
        }
    }

    private var details: [String] {
        switch status {
        case .checking:
            return []
        case .free:
            return [Tier.free.summary]
        case .subscribed(let subscription):
            let plan = subscription.planName
            var lines = [subscription.isFreeTrial
                ? String(localized: "\(plan), essai gratuit en cours")
                : plan]
            if subscription.isFamilyShared {
                lines.append(String(localized: "Partagé par votre groupe familial"))
            }
            if let date = subscription.expirationDate {
                let day = date.formatted(.dateTime.day().month(.wide).year())
                lines.append(subscription.willAutoRenew == false
                    ? String(localized: "Prend fin le \(day)")
                    : String(localized: "Se renouvelle le \(day)"))
            }
            return lines
        }
    }
}
