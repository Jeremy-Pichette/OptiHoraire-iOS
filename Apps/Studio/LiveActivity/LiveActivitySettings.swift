import SwiftUI
import OptiKit
import OptiInterface
#if os(iOS) && canImport(ActivityKit)
import ActivityKit
import UIKit
#endif

/// La section « Activité en direct » des Réglages, réutilisable dans tout
/// `Form`. iPhone seulement : ailleurs (iPad, Mac, Vision Pro), elle ne
/// montre rien. Réservée à OptiHoraire Plus : sans abonnement,
/// l’interrupteur ouvre l’offre par `offer` (l’écran hôte porte
/// `.upgradeOffer($offer)`).
struct LiveActivitySettingsSection: View {
    @Binding var offer: UpgradeReason?

    var body: some View {
        #if os(iOS) && canImport(ActivityKit)
        if LessonActivityController.isSupportedDevice {
            LiveActivitySettingsContent(offer: $offer)
        }
        #else
        EmptyView()
        #endif
    }
}

#if os(iOS) && canImport(ActivityKit)
private struct LiveActivitySettingsContent: View {
    @Binding var offer: UpgradeReason?
    @Environment(Entitlements.self) private var entitlements
    @Environment(\.openURL) private var openURL
    @AppStorage(LessonActivityPreference.enabledKey) private var isEnabled = false
    @State private var systemAllows = ActivityAuthorizationInfo().areActivitiesEnabled

    var body: some View {
        Section {
            Toggle(isOn: enabledBinding) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Activité en direct pendant les cours", systemImage: "timer")
                    if !isAllowed {
                        Text(Capability.liveActivity.minimumTier.title)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .accessibilityHint(isAllowed
                ? String(localized: "Montre la séance en cours et la suivante sur l’écran verrouillé, dans la Dynamic Island et sur l’Apple Watch.")
                : String(localized: "Demande \(Capability.liveActivity.minimumTier.title). Ouvre l’offre."))
            .accessibilityInputLabels([Text("Activité en direct"), Text("Activité en direct pendant les cours")])

            if isEnabled, isAllowed, !systemAllows, let url = URL(string: UIApplication.openSettingsURLString) {
                Button {
                    openURL(url)
                } label: {
                    Label("Ouvrir les réglages d’OptiHoraire", systemImage: "gear")
                }
                .accessibilityHint("Ouvre les réglages du système, où les activités en direct peuvent être autorisées.")
                .accessibilityInputLabels([Text("Ouvrir les réglages"), Text("Réglages d’OptiHoraire")])
            }
        } header: {
            Text("Activité en direct")
        } footer: {
            Text(footer)
        }
        .task {
            // Les activités en direct peuvent être coupées ou rétablies dans
            // les réglages du système pendant que l’écran est ouvert.
            for await enabled in ActivityAuthorizationInfo().activityEnablementUpdates {
                systemAllows = enabled
            }
        }
    }

    /// Les verrous ne se ferment qu’une fois le niveau confirmé.
    private var isAllowed: Bool {
        entitlements.allows(.liveActivity)
    }

    private var enabledBinding: Binding<Bool> {
        Binding {
            isEnabled && isAllowed
        } set: { on in
            if on, !isAllowed {
                offer = .capability(.liveActivity)
            } else {
                isEnabled = on
            }
        }
    }

    private var footer: String {
        let base = String(localized: "Quand OptiHoraire est ouvert peu avant ou pendant une séance, la séance en cours et la suivante s’affichent sur l’écran verrouillé, dans la Dynamic Island, en mode En veille et sur l’Apple Watch. L’activité s’actualise à chaque ouverture de l’app et prend fin avec la journée.")
        if isEnabled, isAllowed, !systemAllows {
            return String(localized: "Les activités en direct sont désactivées pour OptiHoraire dans les réglages du système.") + " " + base
        }
        return base
    }
}
#endif
