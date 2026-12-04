import XCTest

/// Captures d’écran App Store, lancées seulement par
/// .github/workflows/screenshots.yml (schémas « …Captures »).
///
/// Chaque test relance l’app avec `-screenshots` (données d’exemple, mode
/// « Les deux », apparence claire) et l’onglet voulu, puis enregistre une
/// capture. Les images sont jointes au résultat (.xcresult) et, si la
/// variable `CAPTURES_DIR` est fournie (TEST_RUNNER_CAPTURES_DIR côté
/// xcodebuild), écrites directement dans ce dossier.
///
/// Les tests s’exécutent dans l’ordre alphabétique : le dernier laisse un
/// horaire généré sur le disque, que le workflow réutilise pour Apple TV et
/// Apple Watch.
final class ScreenshotTests: XCTestCase {

    #if os(tvOS)

    // MARK: Apple TV — navigation à la télécommande

    @MainActor func test01Semaine() {
        let app = launch()
        focusTab("Semaine", in: app)
        capture("01-semaine", app: app)
    }

    @MainActor func test02EmploiDuTemps() {
        let app = launch()
        focusTab("Emploi du temps", in: app)
        capture("02-emploi-du-temps", app: app)
    }

    @MainActor func test03ParJour() {
        let app = launch()
        focusTab("Par jour", in: app)
        capture("03-par-jour", app: app)
    }

    @MainActor func test04Generer() {
        let app = launch()
        focusTab("Générer", in: app)
        capture("04-generer", app: app)
    }

    /// Monte jusqu’à la barre d’onglets, puis avance jusqu’à l’onglet voulu ;
    /// sur tvOS, l’onglet qui a le focus est affiché.
    @MainActor private func focusTab(_ label: String, in app: XCUIApplication) {
        let remote = XCUIRemote.shared
        for _ in 0..<4 { remote.press(.up) }
        let tab = app.tabBars.buttons[label]
        guard tab.waitForExistence(timeout: 10) else { return }
        for _ in 0..<4 where !tab.hasFocus { remote.press(.left) }
        for _ in 0..<6 where !tab.hasFocus { remote.press(.right) }
        pause(2)
    }

    #else

    // MARK: iPhone, iPad, Apple Vision Pro et Mac

    @MainActor func test01Accueil() {
        let app = launch(extra: [ScreenshotArgument.welcome])
        _ = element(ScreenshotID.modeContinue, label: "Continuer", in: app).waitForExistence(timeout: 20)
        capture("01-accueil", app: app)
    }

    @MainActor func test02Horaire() {
        let app = launch(tab: "schedule")
        // L’horaire est généré au lancement (graine fixe) : on attend la grille.
        waitForSchedule(in: app)
        pause(1)
        capture("02-horaire-semaine", app: app)
    }

    @MainActor func test03Agenda() {
        let app = launch(tab: "agenda")
        _ = element(ScreenshotID.conflictBanner, label: nil, in: app).waitForExistence(timeout: 20)
        pause(1)
        capture("03-agenda-chevauchement", app: app)
    }

    @MainActor func test04Cours() {
        let app = launch(tab: "courses")
        _ = app.staticTexts["Programmation"].firstMatch.waitForExistence(timeout: 20)
        pause(1)
        capture("04-cours", app: app)
    }

    @MainActor func test05Generation() {
        // Plus d’horaires à comparer : la progression reste visible un moment.
        let app = launch(tab: "schedule", extra: ["-schedulesToCompare", "600", "-searchLimit", "400000"])
        waitForSchedule(in: app)
        pause(1)

        let open = element(ScreenshotID.generateToolbar, label: "Générer", in: app)
        guard open.waitForExistence(timeout: 20) else {
            XCTFail("Bouton Générer introuvable")
            return
        }
        open.tap()

        let start = startButton(in: app)
        guard start.waitForExistence(timeout: 10) else {
            XCTFail("Bouton de lancement introuvable")
            return
        }
        start.tap()

        let running = element(ScreenshotID.generationRunning, label: "Arrêter", in: app)
        if running.waitForExistence(timeout: 3) {
            pause(1.5)
            capture("05-generation-en-cours", app: app)
        }

        let done = element(ScreenshotID.showSchedule, label: "Voir l’horaire", in: app)
        if done.waitForExistence(timeout: 240) {
            pause(1)
            capture("06-generation-terminee", app: app)
            done.tap()
            pause(2)
        } else {
            capture("06-generation", app: app)
        }
    }

    /// La grille par identifiant, ou à défaut une séance de l’étudiante.
    @MainActor private func waitForSchedule(in app: XCUIApplication) {
        let grid = app.descendants(matching: .any)[ScreenshotID.weekGrid]
        let lesson = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Programmation")).firstMatch
        let deadline = Date().addingTimeInterval(60)
        while Date() < deadline, !grid.exists, !lesson.exists {
            pause(0.5)
        }
    }

    /// Le bouton « Générer » de la feuille : l’identifiant s’il est posé,
    /// sinon le dernier bouton de ce nom (celui de la feuille, au-dessus de
    /// la barre d’outils).
    @MainActor private func startButton(in app: XCUIApplication) -> XCUIElement {
        let byID = app.buttons[ScreenshotID.generateStart]
        if byID.waitForExistence(timeout: 3) { return byID }
        let named = app.buttons.matching(NSPredicate(format: "label == %@", "Générer"))
        let count = named.count
        return count > 0 ? named.element(boundBy: count - 1) : byID
    }

    #endif

    // MARK: Outils communs

    @MainActor private func launch(tab: String? = nil, extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = true
        let app = XCUIApplication()
        var arguments = [
            ScreenshotArgument.enable,
            "-AppleLanguages", "(fr-CA)",
            "-AppleLocale", "fr_CA",
            "-AppleInterfaceStyle", "Light",
        ]
        if let tab {
            arguments += [ScreenshotArgument.destination, tab]
        }
        arguments += extra
        app.launchArguments = arguments
        app.launchEnvironment["TZ"] = "America/Toronto"
        app.launch()
        pause(3)
        return app
    }

    /// Par identifiant d’abord ; à défaut, par libellé (pour fonctionner
    /// avant que les identifiants soient posés partout).
    @MainActor private func element(_ id: String, label: String?, in app: XCUIApplication) -> XCUIElement {
        let byID = app.descendants(matching: .any)[id]
        if byID.exists || label == nil { return byID }
        let byLabel = app.buttons[label!].firstMatch
        return byLabel.exists ? byLabel : byID
    }

    @MainActor private func pause(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    @MainActor private func capture(_ name: String, app: XCUIApplication) {
        #if os(macOS)
        let window = app.windows.firstMatch
        let screenshot = window.exists ? window.screenshot() : XCUIScreen.main.screenshot()
        #else
        let screenshot = XCUIScreen.main.screenshot()
        #endif

        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)

        if let directory = ProcessInfo.processInfo.environment["CAPTURES_DIR"], !directory.isEmpty {
            let folder = URL(fileURLWithPath: directory, isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: folder.appendingPathComponent("\(name).png"))
        }
    }
}
