#if os(iOS)
import AppIntents
import SwiftUI
import WidgetKit

/// A Control Center, Lock Screen and Action button control (iOS 18): one
/// press opens the timetable.
struct OpenScheduleControl: ControlWidget {
    static let kind = "OuvrirHoraire"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: OpenScheduleFromControlIntent()) {
                Label("Mon horaire", systemImage: "calendar.day.timeline.left")
            }
        }
        .displayName("Ouvrir l’horaire")
        .description("Ouvre OptiHoraire sur votre horaire.")
    }
}
#endif
