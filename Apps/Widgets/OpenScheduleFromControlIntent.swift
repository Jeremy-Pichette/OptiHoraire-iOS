import AppIntents

/// Run by the Control Center control. An intent that opens the app must be
/// part of both the widget extension and the app: project.yml should list
/// this file in the OptiHoraire target's sources as well.
nonisolated struct OpenScheduleFromControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Ouvrir l’horaire"
    static let description = IntentDescription("Ouvre OptiHoraire sur votre horaire.")
    static let openAppWhenRun = true
    /// Shortcuts already offers « Ouvrir l’horaire » from the app itself.
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        .result()
    }
}
