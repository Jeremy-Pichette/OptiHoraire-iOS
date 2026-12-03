import SwiftUI
import OptiInterface

@main
struct OptiHoraireApp: App {
    @State private var store = Store()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
        }
        #if os(visionOS)
        .defaultSize(width: 1180, height: 820)
        #endif
    }
}
