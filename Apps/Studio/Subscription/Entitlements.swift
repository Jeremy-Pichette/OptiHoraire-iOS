import Foundation
import Observation
import StoreKit

// Abonnements OptiHoraire (StoreKit 2) : un seul groupe, « OptiHoraire »,
// à deux niveaux. Pro (niveau 1, le plus élevé) contient tout Plus
// (niveau 2) ; passer de l’un à l’autre se fait dans le même groupe, sans
// double facturation (StoreKit et l’App Store s’en chargent).
//
// Gratuit pour tous : consulter un horaire (semaine, widgets, montre,
// Apple TV, Siri), la synchronisation iCloud, l’agenda de base (événements
// saisis à la main, un calendrier .ics importé, chevauchements) et une
// planification limitée à `PlanLimits.freeCourses` cours.
// Plus : l’agenda complet (calendriers de l’appareil, plusieurs calendriers
// importés, horaire généré ajouté à l’emploi du temps).
// Pro : tout Plus, et la planification illimitée.
// Si l’abonnement prend fin, tout reste visible et modifiable ; seuls les
// nouveaux ajouts au-delà des limites attendent.
//
// Ce fichier n’importe pas SwiftUI : `Transaction` y désigne sans ambiguïté
// celle de StoreKit.

/// Le niveau d’accès. Comparable : le plus haut l’emporte.
nonisolated enum Tier: Int, Comparable, CaseIterable, Sendable {
    case free = 0
    case plus = 1
    case pro = 2

    static func < (lhs: Tier, rhs: Tier) -> Bool { lhs.rawValue < rhs.rawValue }

    /// « OptiHoraire Plus », « OptiHoraire Pro ».
    var title: String {
        switch self {
        case .free: String(localized: "Version gratuite")
        case .plus: "OptiHoraire Plus"
        case .pro: "OptiHoraire Pro"
        }
    }

    /// Cours permis dans les données de planification ; nil : sans limite.
    var courseLimit: Int? {
        switch self {
        case .free: PlanLimits.freeCourses
        case .plus: PlanLimits.plusCourses
        case .pro: nil
        }
    }

    func allowsCourses(_ count: Int) -> Bool {
        courseLimit.map { count <= $0 } ?? true
    }

    /// Le premier niveau qui suffit pour `count` cours : gratuit, puis Plus,
    /// puis Pro.
    static func needed(forCourses count: Int) -> Tier {
        allCases.first { $0.allowsCourses(count) } ?? .pro
    }

    /// « jusqu’à 40 cours », « sans limite de cours ».
    var planningSummary: String {
        courseLimit.map { String(localized: "jusqu’à \($0)\u{00A0}cours") } ?? String(localized: "sans limite de cours")
    }

    /// Ce que le niveau offre, en une phrase.
    var summary: String {
        switch self {
        case .free:
            String(localized: "Consultation partout, emploi du temps avec un calendrier importé, planification \(planningSummary).")
        case .plus:
            String(localized: "L’emploi du temps complet (calendriers de l’appareil, plusieurs calendriers importés, horaire généré ajouté), les devoirs et examens, et la planification \(planningSummary). Partage familial compris.")
        case .pro:
            String(localized: "Tout OptiHoraire Plus, et la planification \(planningSummary).")
        }
    }
}

/// Ce qu’un verrou demande. Les écrans demandent une capacité, jamais un
/// niveau : la table `minimumTier` est le seul endroit à changer.
///
/// Le nombre de cours n’est pas une capacité mais une limite par niveau
/// (`Tier.courseLimit`) : gratuit 10, Plus 40, Pro sans limite.
nonisolated enum Capability: CaseIterable, Sendable {
    /// Importer depuis les calendriers de l’appareil (EventKit).
    case deviceCalendars
    /// Plus de `PlanLimits.freeImportedCalendars` calendrier importé à la fois.
    case multipleCalendars
    /// Ajouter l’horaire généré à l’emploi du temps.
    case agendaFromSchedule
    /// À venir : activité en direct.
    case liveActivity
    /// Devoirs et examens : la liste, leurs rappels et le widget
    /// « À remettre ». Sans abonnement, les travaux déjà saisis restent
    /// visibles et modifiables ; seul l’ajout attend.
    case assignments
    /// À venir : scénarios de planification.
    case scenarios

    var minimumTier: Tier {
        switch self {
        case .deviceCalendars, .multipleCalendars, .agendaFromSchedule, .liveActivity, .assignments: .plus
        case .scenarios: .pro
        }
    }
}

/// La vente des abonnements. Désactivée pour l’instant : sans inscription
/// aux fichiers de la TPS/TVH et de la TVQ, l’accord « Apps payantes »
/// d’App Store Connect ne peut pas être activé. Tant que c’est `false`, tout
/// est ouvert à tous (niveau Pro), aucun écran d’offre ni lien d’achat
/// n’apparaît et StoreKit n’est jamais interrogé. Remettre à `true` dans la
/// version qui vendra Plus et Pro.
nonisolated enum SubscriptionSales {
    static let isEnabled = false
}

/// Les quatre produits du groupe « OptiHoraire ».
nonisolated enum SubscriptionProducts {
    static let plusMonthly = "ca.jeremypichette.optihoraire.plus.monthly"
    static let plusYearly = "ca.jeremypichette.optihoraire.plus.yearly"
    static let proMonthly = "ca.jeremypichette.optihoraire.pro.monthly"
    static let proYearly = "ca.jeremypichette.optihoraire.pro.yearly"

    /// L’ordre d’affichage : pour chaque niveau, l’annuelle (mise en avant)
    /// puis la mensuelle.
    static let all = [plusYearly, plusMonthly, proYearly, proMonthly]

    static func ids(for tier: Tier) -> [String] {
        switch tier {
        case .free: []
        case .plus: [plusYearly, plusMonthly]
        case .pro: [proYearly, proMonthly]
        }
    }

    static func tier(for productID: String) -> Tier {
        switch productID {
        case plusMonthly, plusYearly: .plus
        case proMonthly, proYearly: .pro
        default: .free
        }
    }

    static func isYearly(_ productID: String) -> Bool {
        productID == plusYearly || productID == proYearly
    }

    /// « Formule annuelle » ou « Formule mensuelle ».
    static func planName(for productID: String) -> String {
        isYearly(productID)
            ? String(localized: "Formule annuelle", comment: "Abonnement facturé une fois par année")
            : String(localized: "Formule mensuelle", comment: "Abonnement facturé chaque mois")
    }
}

/// Ce que la version gratuite permet. Une constante par limite.
nonisolated enum PlanLimits {
    /// Cours au plus dans les données de planification, sans abonnement
    /// puis avec Plus (Pro : sans limite). Au-delà (par exemple après
    /// l’import d’un fichier de la version de bureau), tout reste visible et
    /// modifiable ; seuls l’ajout de cours et la génération attendent.
    static let freeCourses = 10
    static let plusCourses = 40

    /// Calendriers importés gardés à la fois sans Plus. Le calendrier des
    /// événements saisis à la main ne compte pas.
    static let freeImportedCalendars = 1

    /// Le calendrier des événements saisis à la main.
    static let personalCalendarName = "Personnel"

    /// Calendriers importés présents, sans le calendrier personnel.
    static func importedCalendars(in calendars: [String]) -> Set<String> {
        Set(calendars.filter { $0 != personalCalendarName })
    }
}

/// Liens exigés par l’App Review (3.1.2) dans l’offre et les Réglages.
nonisolated enum Legal {
    /// Le contrat de licence standard d’Apple (EULA).
    static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

    /// docs/confidentialite.html or docs/privacy.html on GitHub Pages, in the
    /// app's language (same values as AppStore/metadata/*/privacy_url.txt).
    static var privacyURL: URL {
        let french = Bundle.main.preferredLocalizations.first?.hasPrefix("fr") ?? true
        return URL(string: french
            ? "https://jeremy-pichette.github.io/OptiHoraire-iOS/confidentialite.html"
            : "https://jeremy-pichette.github.io/OptiHoraire-iOS/privacy.html")!
    }

    /// Gérer ses abonnements sur Mac, où la feuille système n’existe pas
    /// dans le SDK macOS 26.
    static let manageSubscriptionsURL = URL(string: "https://apps.apple.com/account/subscriptions")!
}

/// L’accès en cours, observé par toute l’interface. Un seul objet, créé par
/// l’app (iPhone, iPad, Vision Pro, Mac) et passé par l’environnement ; il
/// vit aussi longtemps qu’elle.
///
/// Sources : `Transaction.currentEntitlements` au lancement, au retour au
/// premier plan et après un achat ou une restauration ;
/// `Transaction.updates` pour tout ce qui arrive ailleurs (renouvellement,
/// changement de niveau, Partage familial, remboursement, achat approuvé
/// par un parent, autre appareil) ; une vérification à l’échéance connue.
@Observable
final class Entitlements {
    struct Subscription: Equatable {
        var productID: String
        /// Reçu par le Partage familial plutôt qu’acheté.
        var isFamilyShared: Bool
        var expirationDate: Date?
        var isFreeTrial: Bool
        /// nil quand le renseignement de renouvellement est indisponible.
        var willAutoRenew: Bool?

        var tier: Tier { SubscriptionProducts.tier(for: productID) }
        var planName: String { SubscriptionProducts.planName(for: productID) }
    }

    enum Status: Equatable {
        /// Lecture locale en cours, au lancement (une fraction de seconde).
        case checking
        case free
        case subscribed(Subscription)
    }

    private(set) var status: Status = .checking

    /// Le niveau confirmé (gratuit pendant la lecture du lancement).
    var tier: Tier {
        if case .subscribed(let subscription) = status { subscription.tier } else { .free }
    }

    var isSubscribed: Bool { subscription != nil }

    var subscription: Subscription? {
        if case .subscribed(let subscription) = status { subscription } else { nil }
    }

    /// La capacité est-elle ouverte ? Les verrous ne se ferment qu’une fois
    /// le niveau confirmé : un abonné ne voit jamais l’offre surgir pendant
    /// la lecture du lancement.
    func allows(_ capability: Capability) -> Bool {
        status == .checking || tier >= capability.minimumTier
    }

    /// La limite de cours en vigueur ; nil : sans limite (Pro, ou lecture
    /// du lancement en cours).
    var courseLimit: Int? {
        status == .checking ? nil : tier.courseLimit
    }

    /// Un cours de plus est-il permis, avec `count` cours déjà saisis ?
    func canAddCourse(toExisting count: Int) -> Bool {
        courseLimit.map { count < $0 } ?? true
    }

    /// La génération est-elle permise pour `count` cours ?
    func canGenerate(courseCount count: Int) -> Bool {
        courseLimit.map { count <= $0 } ?? true
    }

    /// Un import dans le calendrier `name` est-il permis, vu les calendriers
    /// déjà présents ? Importer dans un calendrier existant l’est toujours.
    func canImport(into name: String, existing calendars: [String]) -> Bool {
        guard !allows(.multipleCalendars),
              name != PlanLimits.personalCalendarName,
              !calendars.contains(name)
        else { return true }
        var imported = PlanLimits.importedCalendars(in: calendars)
        imported.insert(name)
        return imported.count <= PlanLimits.freeImportedCalendars
    }

    @ObservationIgnored private var updatesTask: Task<Void, Never>?
    @ObservationIgnored private var expiryTask: Task<Void, Never>?

    init() {
        // Captures d’écran App Store : tout est ouvert, aucun verrou visible.
        // Sauf pour la capture de l’offre, qui montre l’app sans abonnement.
        if ScreenshotSupport.showsSubscription {
            status = .free
            return
        }
        // Vente désactivée : tout est ouvert, sans rien demander à StoreKit.
        if ScreenshotSupport.isActive || !SubscriptionSales.isEnabled {
            status = .subscribed(Subscription(
                productID: SubscriptionProducts.proYearly, isFamilyShared: false,
                expirationDate: nil, isFreeTrial: false, willAutoRenew: true))
            return
        }
        // Écoute dès le lancement, comme le demande Apple, pour ne manquer
        // aucune transaction conclue hors de l’app.
        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result {
                    await transaction.finish()
                }
                await self?.refresh()
            }
        }
        Task { await refresh() }
    }

    /// Relit les droits en cours. Fonctionne hors ligne (copie locale signée).
    func refresh() async {
        guard !ScreenshotSupport.isActive, SubscriptionSales.isEnabled else { return }
        var best: Subscription?
        for await result in Transaction.currentEntitlements {
            // Une transaction non vérifiée n’ouvre rien.
            guard case .verified(let transaction) = result,
                  SubscriptionProducts.all.contains(transaction.productID),
                  transaction.revocationDate == nil
            else { continue }
            let candidate = Subscription(
                productID: transaction.productID,
                isFamilyShared: transaction.ownershipType == .familyShared,
                expirationDate: transaction.expirationDate,
                isFreeTrial: transaction.offer?.paymentMode == Transaction.Offer.PaymentMode.freeTrial,
                willAutoRenew: await Self.willAutoRenew(transaction))
            // Plus partagé par la famille et Pro acheté peuvent coexister :
            // le plus haut niveau gagne, puis la plus longue échéance.
            if let current = best {
                if current.tier > candidate.tier { continue }
                if current.tier == candidate.tier,
                   (current.expirationDate ?? .distantFuture) >= (candidate.expirationDate ?? .distantFuture) {
                    continue
                }
            }
            best = candidate
        }
        if let best {
            status = .subscribed(best)
        } else {
            status = .free
        }
        scheduleExpiryCheck()
    }

    /// Restaure les achats (Réglages, écran d’offre). Rend un message à
    /// afficher, ou nil si tout s’est bien passé ou si l’utilisateur a annulé.
    func restore() async -> String? {
        do {
            try await AppStore.sync()
        } catch StoreKitError.userCancelled {
            return nil
        } catch {
            return String(localized: "La restauration n’a pas abouti. Vérifiez la connexion Internet et l’identifiant Apple, puis réessayez.")
        }
        await refresh()
        return isSubscribed
            ? nil
            : String(localized: "Aucun abonnement OptiHoraire actif n’a été trouvé pour cet identifiant Apple.")
    }

    private static func willAutoRenew(_ transaction: Transaction) async -> Bool? {
        guard let status = await transaction.subscriptionStatus,
              case .verified(let renewal) = status.renewalInfo
        else { return nil }
        return renewal.willAutoRenew
    }

    /// À l’échéance, relit les droits : l’accès se ferme sans relancer l’app
    /// (ou reste ouvert si le renouvellement est passé entre-temps).
    private func scheduleExpiryCheck() {
        expiryTask?.cancel()
        expiryTask = nil
        guard let expiration = subscription?.expirationDate, expiration > .now else { return }
        let delay = expiration.timeIntervalSinceNow + 5
        expiryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            await self?.refresh()
        }
    }
}
