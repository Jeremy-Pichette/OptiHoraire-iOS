import AppKit
import SwiftUI
import OptiInterface

@main
struct OptiHoraireMacApp: App {
    @State private var store = ScreenshotSupport.makeStore()

    init() {
        ReminderPresenter.install()
    }
    /// OptiHoraire Plus : créé une seule fois, il écoute les transactions
    /// StoreKit dès le lancement et vit aussi longtemps que l’app.
    @State private var entitlements = Entitlements()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(entitlements)
                .screenshotSupport()
                .frame(minWidth: 820, minHeight: 560)
                .onAppear(perform: ScreenshotWindow.fit)
        }
        .defaultSize(width: 1240, height: 820)
        .windowToolbarStyle(.unified)
        .commands {
            SidebarCommands()
            ToolbarCommands()
            PlanningMenuCommands()
            HelpCommands()
        }

        // OptiHoraire › Réglages… (⌘,), as every Mac app.
        Settings {
            SettingsScreen()
                .environment(store)
                .environment(entitlements)
                .frame(minWidth: 460, minHeight: 380)
        }

        Window("Aide d’OptiHoraire", id: HelpCommands.windowID) {
            HelpView()
                .frame(minWidth: 420, idealWidth: 520, minHeight: 420, idealHeight: 620)
        }
        .windowResizability(.contentMinSize)
    }
}

/// Aide › Aide d’OptiHoraire (⌘?) opens a short guide instead of the
/// system’s « help isn’t available » alert.
private struct HelpCommands: Commands {
    static let windowID = "aide"

    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button("Aide d’OptiHoraire") {
                openWindow(id: Self.windowID)
            }
            .keyboardShortcut("?", modifiers: .command)
        }
    }
}

private struct HelpView: View {
    var body: some View {
        Form {
            Section("Planification") {
                topic("1. Les données",
                      "Ajoutez des enseignants (avec leurs disponibilités), des locaux, puis des cours et leurs séances. Inscrire les élèves évite qu’un élève ait deux cours en même temps. ⌘N ajoute un élément à la liste affichée.")
                topic("2. La génération",
                      "Dans « Horaire généré », choisissez Horaire › Générer l’horaire (⌘R). Plusieurs horaires valides sont comparés et le meilleur, selon la priorité choisie, est conservé.")
                topic("3. Le partage",
                      "Fichier › Exporter en PDF… produit une page par élève ou par groupe. Fichier › Exporter pour la version de bureau… (⇧⌘E) et Importer donnees.json… (⇧⌘I) échangent les données avec la version de bureau.")
            }
            Section("Disponibilités") {
                topic("À la souris ou au doigt",
                      "Glissez sur la grille : la première case touchée décide si le trait ajoute ou retire des créneaux de 30 minutes.")
                topic("Au clavier",
                      "Cliquez sur la grille ou atteignez-la avec Tab, puis déplacez-vous avec les flèches ; la barre d’espace bascule le créneau, Maj + flèche recopie son état.")
                topic("Avec VoiceOver",
                      "Chaque demi-heure est un interrupteur, regroupé par jour ; les actions permettent de rendre une journée entière disponible ou non.")
            }
            Section("Emploi du temps") {
                topic("Agenda personnel",
                      "Importez un fichier .ics ou ajoutez les calendriers de l’appareil. Les chevauchements sont signalés et se règlent selon la préférence choisie dans Réglages (⌘,).")
            }
        }
        .formStyle(.grouped)
    }

    /// Keys, not strings: each title and paragraph is looked up in the
    /// string catalog.
    private func topic(_ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text(text)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
    }
}

/// Captures App Store : avec `-screenshots`, la fenêtre prend la plus grande
/// taille Mac acceptée par App Store Connect (16:10) qui tient à l’écran,
/// pour que la capture n’ait ni bandes ni déformation.
private enum ScreenshotWindow {
    /// Tailles acceptées, en pixels, de la plus grande à la plus petite.
    private static let accepted: [CGSize] = [
        CGSize(width: 2880, height: 1800), CGSize(width: 2560, height: 1600),
        CGSize(width: 1440, height: 900), CGSize(width: 1280, height: 800),
    ]

    static func fit() {
        guard ScreenshotSupport.isActive else { return }
        Task { @MainActor in
            // Laisse à la fenêtre le temps de s’afficher.
            try? await Task.sleep(for: .milliseconds(300))
            guard let window = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }),
                  let visible = (window.screen ?? NSScreen.main)?.visibleFrame
            else { return }
            let scale = window.backingScaleFactor
            let size = accepted
                .map { CGSize(width: $0.width / scale, height: $0.height / scale) }
                .first { $0.width <= visible.width && $0.height <= visible.height }
                ?? {
                    // Écran trop petit : le plus grand 16:10 qui tient.
                    let width = min(visible.width, visible.height * 1.6).rounded(.down)
                    return CGSize(width: width, height: (width / 1.6).rounded(.down))
                }()
            let origin = CGPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2)
            window.setFrame(NSRect(origin: origin, size: size), display: true)
        }
    }
}
