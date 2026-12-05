import SwiftUI
import StoreKit
import OptiInterface

/// L’offre des abonnements OptiHoraire : Plus et Pro, deux niveaux d’un même
/// groupe. Tout ce que demande l’App Review (3.1.2) est à l’écran : nom et
/// durée de chaque formule, prix localisé fourni par StoreKit (jamais écrit
/// ici), essai gratuit ou offre en cours (textes tirés de StoreKit),
/// renouvellement automatique, conditions d’utilisation, confidentialité,
/// restauration et codes d’offre.
///
/// Le niveau qui débloque ce que l’utilisateur vient de demander est mis en
/// avant et présélectionné (formule annuelle). Sans pression : pas de compte
/// à rebours, « Fermer » toujours en haut à gauche, comme toute feuille.
struct PlusPaywall: View {
    var reason: UpgradeReason = .discover

    @Environment(Entitlements.self) private var entitlements
    @Environment(\.dismiss) private var dismiss
    @Environment(\.purchase) private var purchase
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private enum Loading: Equatable { case loading, loaded, failed }

    @State private var products: [Product] = []
    @State private var loading = Loading.loading
    @State private var selectedID: String?
    @State private var isEligibleForTrial = false
    /// Offres de reconquête auxquelles l’App Store dit l’utilisateur admissible.
    @State private var winBackIDs: Set<String> = []
    @State private var isPurchasing = false
    @State private var isRestoring = false
    @State private var redeemsCode = false
    @State private var message: String?
    @State private var completed = 0

    /// Le niveau mis en avant : celui qu’il faut pour la demande, ou le
    /// suivant quand l’offre s’ouvre depuis Réglages.
    private var featuredTier: Tier {
        guard case .discover = reason else { return reason.requiredTier }
        return entitlements.tier >= .plus ? .pro : .plus
    }

    /// Les niveaux proposés : ceux qui suffisent à la demande (les deux
    /// depuis Réglages), jamais sous le niveau en cours. Un abonné Plus voit
    /// donc Plus (sa formule marquée « actuelle ») et Pro.
    private var offeredTiers: [Tier] {
        let floor: Tier
        if case .discover = reason { floor = .plus } else { floor = reason.requiredTier }
        return [Tier.plus, .pro].filter { $0 >= floor && $0 >= entitlements.tier }
    }

    /// Déjà au niveau voulu (ou au plus haut) : rien à vendre.
    private var isSatisfied: Bool {
        entitlements.tier == .pro || (reason != .discover && entitlements.tier >= reason.requiredTier)
    }

    private var selected: Product? { products.first { $0.id == selectedID } }

    var body: some View {
        NavigationStack {
            Group {
                if isSatisfied {
                    subscribed
                } else {
                    offer
                }
            }
            .navigationTitle("Abonnements")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                        .accessibilityHint("Revient à l’app sans s’abonner.")
                }
            }
            .alert("Abonnements OptiHoraire", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(message ?? "")
            }
        }
        .task { await load() }
        // Codes d’offre : la feuille système d’échange (iOS, iPadOS,
        // visionOS, macOS 15). Le droit arrive aussi par Transaction.updates.
        .offerCodeRedemption(isPresented: $redeemsCode) { _ in
            Task { await entitlements.refresh() }
        }
        .haptic(.success, trigger: completed)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .smooth(duration: 0.3), value: isSatisfied)
        #if os(macOS)
        .frame(minWidth: 500, idealWidth: 560, minHeight: 620, idealHeight: 760)
        #endif
    }

    // MARK: Offer

    private var offer: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header
                switch loading {
                case .loading:
                    ProgressView("Chargement des formules…")
                        .frame(maxWidth: .infinity, minHeight: 160)
                case .failed:
                    unavailable
                case .loaded:
                    ForEach(offeredTiers, id: \.self) { tier in
                        tierSection(tier)
                    }
                }
                // Aux tailles d’accessibilité, le bouton suit le contenu
                // plutôt que de couvrir la moitié de l’écran.
                if typeSize.isAccessibilitySize {
                    purchaseArea
                }
                legal
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .haptic(.selection, trigger: selectedID)
        .safeAreaInset(edge: .bottom) {
            if !typeSize.isAccessibilitySize {
                purchaseArea
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                    #if !os(visionOS)
                    .background {
                        if reduceTransparency {
                            Rectangle().fill(.background).ignoresSafeArea()
                        } else {
                            Rectangle().fill(.bar).ignoresSafeArea()
                        }
                    }
                    #endif
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(reason.title, systemImage: reason.systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(entitlements.tier == .plus
                 ? String(localized: "Passez à OptiHoraire Pro")
                 : String(localized: "Allez plus loin avec OptiHoraire"))
                .font(.title.bold())
            Text(reason.reason)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var unavailable: some View {
        ContentUnavailableView {
            Label("Formules indisponibles", systemImage: "wifi.exclamationmark")
        } description: {
            Text("L’App Store ne répond pas pour l’instant. Vérifiez la connexion Internet, puis réessayez.")
        } actions: {
            Button("Réessayer") {
                Task { await load() }
            }
        }
    }

    private func tierSection(_ tier: Tier) -> some View {
        let tierProducts = products.filter { SubscriptionProducts.tier(for: $0.id) == tier }
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(tier.title)
                        .font(.title2.weight(.semibold))
                    if tier == featuredTier, offeredTiers.count > 1 {
                        StatusBadge(String(localized: "Recommandé"), systemImage: "star.fill", tint: .accentColor)
                    }
                }
                Text(tier.summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            ForEach(tierProducts) { product in
                PlanOption(
                    product: product,
                    isSelected: product.id == selectedID,
                    isCurrent: product.id == entitlements.subscription?.productID,
                    highlight: SubscriptionProducts.isYearly(product.id) ? savings(in: tierProducts) : nil,
                    offerText: offerText(for: product)
                ) {
                    selectedID = product.id
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var purchaseArea: some View {
        VStack(spacing: 8) {
            Button {
                Task { await buy() }
            } label: {
                Group {
                    if isPurchasing {
                        ProgressView()
                            .accessibilityLabel("Achat en cours")
                    } else {
                        Text(purchaseTitle)
                            .font(.headline)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(selected == nil || isPurchasing || isRestoring
                      || selectedID == entitlements.subscription?.productID)
            .accessibilityHint(purchaseSummary ?? "")
            .accessibilityInputLabels([Text(purchaseTitle), Text("S’abonner")])
            .accessibilityIdentifier(ScreenshotID.subscriptionPurchase)

            if let purchaseSummary {
                Text(purchaseSummary)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    // Déjà lu comme indice du bouton.
                    .accessibilityHidden(true)
            }
        }
    }

    private var legal: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("L’abonnement se renouvelle automatiquement au prix et pour la durée de la formule choisie, sauf s’il est annulé au moins 24\u{00A0}heures avant la fin de la période en cours. Le paiement est porté à votre compte Apple à la confirmation de l’achat, ou à la fin de l’essai gratuit s’il y en a un. Passer de Plus à Pro prend effet tout de suite, au prorata. Gérez ou annulez l’abonnement en tout temps dans les réglages de votre compte Apple. La consultation de l’horaire, les widgets, la montre, l’Apple TV, Siri et la synchronisation iCloud restent gratuits.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { legalLinks }
                VStack(alignment: .leading, spacing: 12) { legalLinks }
            }
            .font(.footnote)
        }
    }

    @ViewBuilder
    private var legalLinks: some View {
        Button {
            Task { await restore() }
        } label: {
            if isRestoring {
                ProgressView()
                    .accessibilityLabel("Restauration en cours")
            } else {
                Text("Restaurer les achats")
            }
        }
        .disabled(isPurchasing || isRestoring)
        .accessibilityHint("Retrouve un abonnement déjà payé avec votre identifiant Apple.")
        Button("Utiliser un code") { redeemsCode = true }
            .disabled(isPurchasing || isRestoring)
            .accessibilityHint("Ouvre la fenêtre de l’App Store pour échanger un code d’offre.")
        Link("Conditions d’utilisation", destination: Legal.termsURL)
            .accessibilityHint("Ouvre le contrat de licence d’Apple dans le navigateur.")
        Link("Confidentialité", destination: Legal.privacyURL)
            .accessibilityHint("Ouvre la politique de confidentialité dans le navigateur.")
    }

    // MARK: Subscribed

    private var subscribed: some View {
        ContentUnavailableView {
            Label("Vous profitez d’\(entitlements.tier.title)", systemImage: "checkmark.seal.fill")
        } description: {
            Text(entitlements.tier.summary)
        } actions: {
            Button("Continuer") { dismiss() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        }
    }

    // MARK: Wording

    private var purchaseTitle: String {
        guard let selected else { return String(localized: "S’abonner") }
        if winBackOffer(for: selected) != nil { return String(localized: "Profiter de l’offre") }
        if trialOffer(for: selected) != nil { return String(localized: "Commencer l’essai gratuit") }
        let tier = SubscriptionProducts.tier(for: selected.id)
        if entitlements.tier >= .plus, tier > entitlements.tier { return String(localized: "Passer à \(tier.title)") }
        if entitlements.isSubscribed { return String(localized: "Changer de formule") }
        return String(localized: "S’abonner à \(tier.title)")
    }

    /// « Essai gratuit de 2 semaines, puis 12,99 $ par année. » Toutes les
    /// durées et tous les prix viennent de StoreKit.
    private var purchaseSummary: String? {
        guard let selected, let period = selected.subscription?.subscriptionPeriod else { return nil }
        let price = "\(selected.displayPrice) \(PlusWording.per(period))"
        let tail = String(localized: "Renouvellement automatique, annulable en tout temps.")
        if let offer = offerText(for: selected) {
            return String(localized: "\(offer), puis \(price).") + " " + tail
        }
        return "\(price). \(tail)"
    }

    private func trialOffer(for product: Product) -> Product.SubscriptionOffer? {
        guard isEligibleForTrial, let offer = product.subscription?.introductoryOffer else { return nil }
        return offer
    }

    private func winBackOffer(for product: Product) -> Product.SubscriptionOffer? {
        product.subscription?.winBackOffers.first { offer in
            offer.id.map { winBackIDs.contains($0) } ?? false
        }
    }

    /// L’offre qui s’applique, en mots : reconquête d’abord, puis essai ou
    /// offre de lancement. nil quand aucune ne s’applique.
    private func offerText(for product: Product) -> String? {
        if let offer = winBackOffer(for: product) {
            return String(localized: "Offre de retour\u{00A0}: \(PlusWording.offer(offer))")
        }
        if let offer = trialOffer(for: product) {
            return PlusWording.offer(offer).capitalizedFirst
        }
        return nil
    }

    /// « Meilleure valeur · Économisez 45 % », calculé sur les prix StoreKit
    /// des deux formules du niveau.
    private func savings(in tierProducts: [Product]) -> String {
        guard let yearly = tierProducts.first(where: { SubscriptionProducts.isYearly($0.id) }),
              let monthly = tierProducts.first(where: { !SubscriptionProducts.isYearly($0.id) }),
              monthly.price > 0
        else { return String(localized: "Meilleure valeur") }
        let ratio = NSDecimalNumber(decimal: yearly.price / (monthly.price * 12)).doubleValue
        let saving = 1 - ratio
        guard saving >= 0.05 else { return String(localized: "Meilleure valeur") }
        let percent = saving.formatted(.percent.precision(.fractionLength(0)))
        return String(localized: "Meilleure valeur · Économisez \(percent)")
    }

    // MARK: StoreKit

    private func load() async {
        loading = .loading
        do {
            let found = try await Product.products(for: SubscriptionProducts.all)
            products = found.sorted {
                (SubscriptionProducts.all.firstIndex(of: $0.id) ?? .max) < (SubscriptionProducts.all.firstIndex(of: $1.id) ?? .max)
            }
            guard let first = products.first else {
                loading = .failed
                return
            }
            // Admissibilité et reconquête valent pour tout le groupe.
            isEligibleForTrial = await first.subscription?.isEligibleForIntroOffer ?? false
            var eligible: Set<String> = []
            if let statuses = try? await first.subscription?.status {
                for status in statuses {
                    if case .verified(let renewal) = status.renewalInfo {
                        eligible.formUnion(renewal.eligibleWinBackOfferIDs)
                    }
                }
            }
            winBackIDs = eligible
            if selectedID == nil || !products.contains(where: { $0.id == selectedID }) {
                let preferred = SubscriptionProducts.ids(for: featuredTier).first
                selectedID = products.first { $0.id == preferred }?.id
                    ?? products.first { offeredTiers.contains(SubscriptionProducts.tier(for: $0.id)) }?.id
            }
            loading = .loaded
        } catch {
            loading = .failed
        }
    }

    private func buy() async {
        guard let product = selected else { return }
        isPurchasing = true
        defer { isPurchasing = false }
        var options: Set<Product.PurchaseOption> = []
        if let offer = winBackOffer(for: product) {
            options.insert(.winBackOffer(offer))
        }
        do {
            switch try await purchase(product, options: options) {
            case .success(let verification):
                guard case .verified(let transaction) = verification else {
                    message = String(localized: "L’achat n’a pas pu être vérifié. Rien n’a été activé\u{00A0}; communiquez avec le soutien Apple si un montant a été porté à votre compte.")
                    return
                }
                await transaction.finish()
                await entitlements.refresh()
                completed += 1
                Spoken.announce(String(localized: "\(entitlements.tier.title) est activé. Merci\u{00A0}!"))
            case .pending:
                message = String(localized: "L’achat attend une approbation, par exemple celle d’un parent avec « Demander avant d’acheter ». L’abonnement s’activera dès qu’il sera approuvé.")
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            message = String(localized: "L’achat n’a pas abouti. Vérifiez la connexion Internet et réessayez\u{00A0}; rien n’a été facturé.")
        }
    }

    private func restore() async {
        isRestoring = true
        defer { isRestoring = false }
        if let problem = await entitlements.restore() {
            message = problem
        } else if entitlements.isSubscribed {
            completed += 1
            Spoken.announce(String(localized: "Abonnement restauré."))
        }
    }
}

/// Durées, périodes et offres en toutes lettres, tirées de StoreKit.
enum PlusWording {
    /// « 14 jours », « 2 semaines », « 1 mois », « 1 an ».
    static func duration(_ unit: Product.SubscriptionPeriod.Unit, _ value: Int) -> String {
        switch unit {
        case .day: return String(localized: "\(value)\u{00A0}jours", comment: "Durée d’une offre ; variations de pluriel")
        case .week: return String(localized: "\(value)\u{00A0}semaines", comment: "Durée d’une offre ; variations de pluriel")
        case .month: return String(localized: "\(value)\u{00A0}mois", comment: "Durée d’une offre ; variations de pluriel")
        case .year: return String(localized: "\(value)\u{00A0}ans", comment: "Durée d’une offre ; variations de pluriel")
        @unknown default: return value.formatted()
        }
    }

    static func duration(_ period: Product.SubscriptionPeriod) -> String {
        duration(period.unit, period.value)
    }

    /// « par mois », « par année », « tous les 3 mois ».
    static func per(_ period: Product.SubscriptionPeriod) -> String {
        guard period.value != 1 else {
            switch period.unit {
            case .day: return String(localized: "par jour")
            case .week: return String(localized: "par semaine")
            case .month: return String(localized: "par mois")
            case .year: return String(localized: "par année")
            @unknown default: return ""
            }
        }
        let length = duration(period)
        return String(localized: "tous les \(length)", comment: "Fréquence de facturation : « tous les 3 mois »")
    }

    /// « Renouvelée chaque mois », pour la durée d’une formule.
    static func renewal(_ period: Product.SubscriptionPeriod) -> String {
        guard period.value != 1 else {
            switch period.unit {
            case .day: return String(localized: "Renouvelée chaque jour")
            case .week: return String(localized: "Renouvelée chaque semaine")
            case .month: return String(localized: "Renouvelée chaque mois")
            case .year: return String(localized: "Renouvelée chaque année")
            @unknown default: return String(localized: "Renouvellement automatique")
            }
        }
        let length = duration(period)
        return String(localized: "Renouvelée tous les \(length)")
    }

    /// « essai gratuit de 2 semaines », « 0,99 $ par mois pendant 3 mois »,
    /// « 9,99 $ pour 1 an ». Rien n’est supposé : tout vient de l’offre.
    static func offer(_ offer: Product.SubscriptionOffer) -> String {
        let total = duration(offer.period.unit, offer.period.value * max(offer.periodCount, 1))
        let price = offer.displayPrice
        switch offer.paymentMode {
        case .freeTrial:
            return String(localized: "essai gratuit de \(total)")
        case .payAsYouGo:
            let frequency = per(offer.period)
            return String(localized: "\(price) \(frequency) pendant \(total)", comment: "Offre : prix, fréquence, durée totale")
        case .payUpFront:
            return String(localized: "\(price) pour \(total)", comment: "Offre payée d’avance : prix, durée")
        default:
            return String(localized: "offre spéciale de \(total)")
        }
    }
}

private extension String {
    /// « Essai gratuit… » en début de phrase.
    var capitalizedFirst: String {
        guard let first else { return self }
        return first.uppercased() + dropFirst()
    }
}

/// Une formule : nom, durée, prix StoreKit, offre. Sélection montrée par la
/// bordure, le symbole coché et le trait « sélectionné », jamais par la
/// seule couleur.
private struct PlanOption: View {
    let product: Product
    let isSelected: Bool
    let isCurrent: Bool
    let highlight: String?
    let offerText: String?
    let select: () -> Void

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 14, style: .continuous) }

    private var period: Product.SubscriptionPeriod? { product.subscription?.subscriptionPeriod }

    var body: some View {
        Button(action: select) {
            VStack(alignment: .leading, spacing: 8) {
                if isCurrent {
                    StatusBadge(String(localized: "Formule actuelle"), systemImage: "checkmark.seal", tint: .accentColor)
                } else if let highlight {
                    StatusBadge(highlight, systemImage: "star.fill", tint: .accentColor)
                }
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 6) {
                        names
                        price
                        checkmark
                    }
                } else {
                    HStack(alignment: .top, spacing: 12) {
                        checkmark
                        names
                        Spacer(minLength: 8)
                        price
                    }
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(.background.secondary, in: shape)
            .overlay {
                if isSelected {
                    shape.strokeBorder(.tint, lineWidth: contrast == .increased ? 3 : 2)
                } else if contrast == .increased {
                    shape.strokeBorder(.secondary, lineWidth: 1)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(isCurrent)
        #if os(iOS) || os(visionOS)
        .hoverEffect(.highlight)
        #endif
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: isSelected)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(spokenLabel)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint(isSelected || isCurrent ? "" : String(localized: "Choisit cette formule."))
        .accessibilityInputLabels([Text(product.displayName)])
    }

    private var names: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(product.displayName)
                .font(.headline)
            if let period {
                Text(PlusWording.renewal(period))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let offerText {
                Text(offerText)
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var price: some View {
        VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
            Text(product.displayPrice)
                .font(.headline.monospacedDigit())
            if let period {
                Text(PlusWording.per(period))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let monthly = monthlyEquivalent {
                Text("soit \(monthly) par mois")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var checkmark: some View {
        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
            .font(.title3)
            .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            .accessibilityHidden(true)
    }

    /// Pour l’annuelle : le prix ramené au mois, formaté par StoreKit.
    private var monthlyEquivalent: String? {
        guard let period, period.unit == .year, period.value == 1 else { return nil }
        return (product.price / 12).formatted(product.priceFormatStyle)
    }

    private var spokenLabel: String {
        var parts = [product.displayName]
        if isCurrent { parts.append(String(localized: "formule actuelle")) }
        if let period { parts.append("\(product.displayPrice) \(PlusWording.per(period))") }
        if let monthly = monthlyEquivalent { parts.append(String(localized: "soit \(monthly) par mois")) }
        if let offerText { parts.append(offerText) }
        if let highlight, !isCurrent { parts.append(highlight) }
        if let period { parts.append(PlusWording.renewal(period)) }
        return parts.joined(separator: ", ")
    }
}
