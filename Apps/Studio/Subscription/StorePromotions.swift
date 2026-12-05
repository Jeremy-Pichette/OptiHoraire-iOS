import SwiftUI
import StoreKit

// Promotions sans serveur.
//
// - Achats intégrés mis en avant sur la fiche App Store : l’App Store
//   envoie un `PurchaseIntent` que l’app doit conclure (iOS, iPadOS, macOS ;
//   l’API n’existe pas sur visionOS).
// - Offres de reconquête (win-back) : StoreKit présente lui-même sa feuille
//   quand l’App Store envoie le message `winBackOffer` (comportement par
//   défaut, rien à faire) ; l’achat arrive par `Transaction.updates`, que
//   `Entitlements` écoute dès le lancement. L’écran d’offre affiche aussi
//   l’offre de reconquête à laquelle l’utilisateur est admissible.
// - Codes d’offre : `.offerCodeRedemption` dans l’écran d’offre et Réglages.
// - Offres promotionnelles signées : volontairement absentes (elles exigent
//   une signature calculée par un serveur).

extension View {
    /// À poser une fois, sur la vue racine de la scène principale.
    func storePromotions() -> some View {
        modifier(StorePromotions())
    }
}

private struct StorePromotions: ViewModifier {
    #if !os(visionOS)
    @Environment(Entitlements.self) private var entitlements
    @Environment(\.purchase) private var purchase
    @State private var message: String?
    #endif

    func body(content: Content) -> some View {
        #if os(visionOS)
        content
        #else
        content
            .task {
                guard SubscriptionSales.isEnabled else { return }
                // Un achat commencé sur la fiche App Store : la feuille de
                // paiement du système montre le prix et demande confirmation.
                for await intent in PurchaseIntent.intents {
                    await complete(intent)
                }
            }
            .alert("Abonnements OptiHoraire", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(message ?? "")
            }
        #endif
    }

    #if !os(visionOS)
    private func complete(_ intent: PurchaseIntent) async {
        var options: Set<Product.PurchaseOption> = []
        if let offer = intent.offer, offer.type == .winBack {
            options.insert(.winBackOffer(offer))
        }
        do {
            switch try await purchase(intent.product, options: options) {
            case .success(let verification):
                if case .verified(let transaction) = verification {
                    await transaction.finish()
                }
                await entitlements.refresh()
                if entitlements.isSubscribed {
                    Spoken.announce(String(localized: "\(entitlements.tier.title) est activé."))
                }
            case .pending:
                message = String(localized: "L’achat attend une approbation. L’abonnement s’activera dès qu’il sera approuvé.")
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            message = String(localized: "L’achat commencé dans l’App Store n’a pas abouti\u{00A0}; rien n’a été facturé. Vous pouvez réessayer depuis Réglages.")
        }
    }
    #endif
}
