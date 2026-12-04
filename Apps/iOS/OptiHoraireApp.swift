import SwiftUI
import OptiInterface

@main
struct OptiHoraireApp: App {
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
        }
        #if os(visionOS)
        .defaultSize(width: 1180, height: 820)
        #endif
        // With a hardware keyboard on iPad: ⌘N new record, ⌘R generate,
        // ⇧⌘I import, ⇧⌘E export; listed when ⌘ is held and in the menu bar.
        .commands {
            PlanningMenuCommands()
        }
    }
}
