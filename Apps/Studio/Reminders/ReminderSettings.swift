import SwiftUI
import UserNotifications
import OptiKit
import OptiInterface
#if canImport(UIKit)
import UIKit
#endif

/// La section « Rappels » des Réglages, réutilisable dans tout `Form`.
/// Désactivés par défaut ; la permission n’est demandée qu’au moment où
/// l’utilisateur active les rappels. La planification elle-même suit ces
/// réglages depuis la racine (`lessonReminders()`).
struct ReminderSettingsSection: View {
    @AppStorage(LessonReminders.enabledKey) private var isEnabled = false
    @AppStorage(LessonReminders.leadKey) private var lead = LessonReminders.defaultLead
    @AppStorage(LessonReminders.timeSensitiveKey) private var isTimeSensitive = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var status: UNAuthorizationStatus?
    @State private var isRequesting = false

    var body: some View {
        Section {
            Toggle(isOn: enabledBinding) {
                Label("Rappels avant les cours", systemImage: "bell")
            }
            .disabled(isRequesting)
            .accessibilityHint("Une notification avant chaque cours ou événement à venir.")
            .accessibilityInputLabels([Text("Rappels"), Text("Rappels avant les cours")])
            .task { await refreshStatus() }
            .onChange(of: scenePhase) { _, phase in
                // Les notifications ont pu être autorisées ou coupées dans
                // les réglages du système entre-temps.
                if phase == .active {
                    Task { await refreshStatus() }
                }
            }

            if isDenied {
                deniedRows
            } else if isEnabled {
                Picker(selection: leadBinding) {
                    ForEach(LessonReminders.leads, id: \.self) { minutes in
                        Text("\(minutes)\u{00A0}minutes avant").tag(minutes)
                    }
                } label: {
                    Label("Délai", systemImage: "clock")
                }
                .accessibilityInputLabels([Text("Délai"), Text("Délai des rappels")])

                Toggle(isOn: $isTimeSensitive) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Rappels urgents")
                        Text("Passent même en mode Concentration.")
                            .font(.caption)
                            .foregroundStyle(Palette.secondaryStyle)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityHint("Les rappels s’affichent même quand un mode Concentration est actif.")
                .accessibilityInputLabels([Text("Rappels urgents"), Text("Urgents")])
            }
        } header: {
            Text("Rappels")
        } footer: {
            Text(footer)
        }
    }

    // MARK: Lignes

    @ViewBuilder
    private var deniedRows: some View {
        Label {
            Text("Les notifications d’OptiHoraire sont désactivées. Autorisez-les dans les réglages du système pour recevoir les rappels.")
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "bell.slash")
                .foregroundStyle(Palette.signal)
        }
        .accessibilityElement(children: .combine)

        if let url = settingsURL {
            Button {
                openURL(url)
            } label: {
                Label("Ouvrir les réglages des notifications", systemImage: "gear")
            }
            .accessibilityHint("Ouvre les réglages du système.")
            .accessibilityInputLabels([Text("Ouvrir les réglages"), Text("Réglages des notifications")])
        }
    }

    private var footer: String {
        if isEnabled, !isDenied {
            let minutes = LessonReminders.validLead(lead)
            let days = LessonReminders.windowDays
            return String(localized: "Une notification \(minutes)\u{00A0}minutes avant chaque séance des \(days)\u{00A0}prochains jours\u{00A0}: l’emploi du temps ou l’horaire généré, selon l’utilisation choisie. Tout reste sur l’appareil.")
        }
        return String(localized: "Recevez une notification avant chaque cours, avec l’heure et le local. Gratuit, et tout reste sur l’appareil.")
    }

    // MARK: État

    private var isDenied: Bool { status == .denied }

    private var enabledBinding: Binding<Bool> {
        Binding {
            isEnabled && !isDenied
        } set: { on in
            if on {
                Task { await enable() }
            } else {
                isEnabled = false
            }
        }
    }

    private var leadBinding: Binding<Int> {
        Binding { LessonReminders.validLead(lead) } set: { lead = $0 }
    }

    /// Demande la permission au moment où elle a un sens : quand
    /// l’utilisateur active les rappels.
    private func enable() async {
        isRequesting = true
        let granted = await LessonReminders.requestAuthorization()
        status = await LessonReminders.authorizationStatus()
        isRequesting = false
        isEnabled = granted
        if granted {
            let minutes = LessonReminders.validLead(lead)
            Spoken.announce(String(localized: "Rappels activés, \(minutes) minutes avant chaque séance."))
        } else {
            Spoken.announce(String(localized: "Les notifications sont désactivées pour OptiHoraire."))
        }
    }

    private func refreshStatus() async {
        status = await LessonReminders.authorizationStatus()
    }

    private var settingsURL: URL? {
        #if os(macOS)
        URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")
        #else
        URL(string: UIApplication.openSettingsURLString)
        #endif
    }
}
