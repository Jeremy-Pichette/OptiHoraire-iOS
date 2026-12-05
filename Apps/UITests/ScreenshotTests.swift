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
///
/// Langue : celle du lanceur de tests (`-testLanguage` / `-testRegion` de
/// xcodebuild), transmise à l’app. Les requêtes passent par les
/// identifiants de `ScreenshotID`, jamais par des libellés traduits ; seule
/// la barre d’onglets de l’Apple TV (sans identifiants) est lue par libellé,
/// dans les deux langues, avec un repli par position.
final class ScreenshotTests: XCTestCase {

    #if os(tvOS)

    // MARK: Apple TV — navigation à la télécommande

    @MainActor func test01Semaine() {
        let app = launch()
        focusTab(.week, in: app)
        capture("01-semaine", app: app)
    }

    @MainActor func test02EmploiDuTemps() {
        let app = launch()
        focusTab(.timetable, in: app)
        capture("02-emploi-du-temps", app: app)
    }

    @MainActor func test03ParJour() {
        let app = launch()
        focusTab(.byDay, in: app)
        capture("03-par-jour", app: app)
    }

    @MainActor func test04Generer() {
        let app = launch()
        focusTab(.generate, in: app)
        capture("04-generer", app: app)
    }

    /// Les onglets de TVRootView (Apps/tvOS/OptiHoraireTVApp.swift).
    /// `Tab` n’y porte pas d’identifiant : on les reconnaît à leur libellé
    /// français ou anglais (Resources/Localizable.xcstrings).
    private enum TVTab {
        case timetable, week, byDay, generate

        var labels: [String] {
            switch self {
            case .timetable: ["Emploi du temps", "Timetable"]
            case .week: ["Semaine", "Week"]
            case .byDay: ["Par jour", "By Day"]
            case .generate: ["Générer", "Generate"]
            }
        }

        /// Repli : la position avec les données d’exemple (Emploi du temps,
        /// Semaine, Par jour, Générer ; pas d’onglet « À remettre »).
        var position: Int {
            switch self {
            case .timetable: 0
            case .week: 1
            case .byDay: 2
            case .generate: 3
            }
        }
    }

    /// Monte jusqu’à la barre d’onglets, puis avance jusqu’à l’onglet voulu ;
    /// sur tvOS, l’onglet qui a le focus est affiché.
    @MainActor private func focusTab(_ wanted: TVTab, in app: XCUIApplication) {
        let remote = XCUIRemote.shared
        for _ in 0..<4 { remote.press(.up) }
        let buttons = app.tabBars.buttons
        guard buttons.firstMatch.waitForExistence(timeout: 10) else { return }
        var tab = buttons.matching(NSPredicate(format: "label IN %@", wanted.labels as NSArray)).firstMatch
        if !tab.exists {
            let count = buttons.count
            guard count > 0 else { return }
            tab = buttons.element(boundBy: min(wanted.position, count - 1))
        }
        for _ in 0..<4 where !tab.hasFocus { remote.press(.left) }
        for _ in 0..<6 where !tab.hasFocus { remote.press(.right) }
        pause(2)
    }

    #else

    // MARK: iPhone, iPad, Apple Vision Pro et Mac

    @MainActor func test01Accueil() {
        let app = launch(extra: [ScreenshotArgument.welcome])
        _ = element(ScreenshotID.modeContinue, in: app).waitForExistence(timeout: 20)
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
        _ = element(ScreenshotID.conflictBanner, in: app).waitForExistence(timeout: 20)
        pause(1)
        capture("03-agenda-chevauchement", app: app)
    }

    @MainActor func test04Cours() {
        let app = launch(tab: "courses")
        _ = element(ScreenshotID.courseRow, in: app).waitForExistence(timeout: 20)
        pause(1)
        capture("04-cours", app: app)
    }

    #if os(iOS)
    /// L’offre d’abonnement, prix compris (fichier StoreKit du schéma) : la
    /// capture que demande la revue de chaque abonnement.
    @MainActor func test07Abonnement() {
        let app = launch(tab: "settings", extra: [ScreenshotArgument.subscription])
        let buy = element(ScreenshotID.subscriptionPurchase, in: app)
        _ = buy.waitForExistence(timeout: 30)
        let deadline = Date().addingTimeInterval(30)
        while !buy.isEnabled, Date() < deadline { pause(0.5) }
        pause(1)
        capture("07-abonnement", app: app)
    }
    #endif

    @MainActor func test05Generation() {
        // Plus d’horaires à comparer : la progression reste visible un moment.
        let app = launch(tab: "schedule", extra: ["-schedulesToCompare", "600", "-searchLimit", "400000"])
        waitForSchedule(in: app)
        pause(1)

        let open = element(ScreenshotID.generateToolbar, in: app)
        if open.waitForExistence(timeout: 20) {
            open.tap()
        } else {
            #if os(macOS)
            // Sur Mac, le bouton de la barre d’outils n’est pas toujours
            // exposé à l’automatisation : ⌘R (menu Horaire) fait la même chose.
            app.typeKey("r", modifierFlags: .command)
            #else
            XCTFail("Bouton Générer introuvable")
            return
            #endif
        }

        let start = element(ScreenshotID.generateStart, in: app)
        guard start.waitForExistence(timeout: 10) else {
            XCTFail("Bouton de lancement introuvable")
            return
        }
        start.tap()

        let running = element(ScreenshotID.generationRunning, in: app)
        if running.waitForExistence(timeout: 3) {
            pause(1.5)
            capture("05-generation-en-cours", app: app)
        }

        let done = element(ScreenshotID.showSchedule, in: app)
        if done.waitForExistence(timeout: 240) {
            pause(1)
            capture("06-generation-terminee", app: app)
            done.tap()
            pause(2)
        } else {
            capture("06-generation", app: app)
        }
    }

    /// La grille de la semaine (ou la liste par jour sur iPhone), posée
    /// une fois l’horaire généré.
    @MainActor private func waitForSchedule(in app: XCUIApplication) {
        _ = element(ScreenshotID.weekGrid, in: app).waitForExistence(timeout: 60)
    }

    #endif

    // MARK: Outils communs

    /// La langue et la région du lanceur de tests, que xcodebuild règle avec
    /// `-testLanguage` et `-testRegion` : « fr-CA » / « fr_CA » par défaut,
    /// « en-US » / « en_US » pour la fiche anglaise.
    private static var language: (tag: String, locale: String) {
        let preferred = Locale.preferredLanguages.first?.lowercased()
            ?? Locale.current.language.languageCode?.identifier
            ?? "fr"
        if preferred.hasPrefix("en") {
            let region = Locale.current.region?.identifier ?? "US"
            return ("en-\(region)", "en_\(region)")
        }
        return ("fr-CA", "fr_CA")
    }

    @MainActor private func launch(tab: String? = nil, extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = true
        let app = XCUIApplication()
        let language = Self.language
        var arguments = [
            ScreenshotArgument.enable,
            "-AppleLanguages", "(\(language.tag))",
            "-AppleLocale", language.locale,
        ]
        #if !os(visionOS)
        // Vision Pro garde l’apparence de son verre (voir screenshotSupport).
        arguments += ["-AppleInterfaceStyle", "Light"]
        #endif
        if let tab {
            arguments += [ScreenshotArgument.destination, tab]
        }
        #if os(macOS)
        // Sans cela, macOS restaure la dernière fenêtre et son onglet, qui
        // remplacent l’onglet demandé.
        arguments += ["-ApplePersistenceIgnoreState", "YES"]
        #endif
        arguments += extra
        app.launchArguments = arguments
        app.launchEnvironment["TZ"] = "America/Toronto"
        app.launch()
        #if os(iOS)
        // iPhone Duo, écran intérieur : deuxième passage en paysage
        // (ORIENTATION=paysage, TEST_RUNNER_ORIENTATION côté xcodebuild).
        if ProcessInfo.processInfo.environment["ORIENTATION"] == "paysage" {
            XCUIDevice.shared.orientation = .landscapeLeft
        }
        #endif
        #if os(macOS)
        // Sur Mac, l’app peut démarrer sans fenêtre (état restauré, lancement
        // en arrière-plan) : on la met au premier plan, puis ⌘N au besoin.
        if !app.windows.firstMatch.waitForExistence(timeout: 8) {
            app.activate()
            if !app.windows.firstMatch.waitForExistence(timeout: 4) {
                app.typeKey("n", modifierFlags: .command)
                _ = app.windows.firstMatch.waitForExistence(timeout: 8)
            }
        }
        #endif
        pause(3)
        return app
    }

    /// Le premier élément, de n’importe quel type, qui porte cet identifiant.
    @MainActor private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @MainActor private func pause(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    @MainActor private func capture(_ name: String, app: XCUIApplication) {
        let folder: URL? = ProcessInfo.processInfo.environment["CAPTURES_DIR"]
            .flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
        if let folder {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }

        #if os(visionOS)
        // Sur Apple Vision Pro, XCUIScreen rend une image de 1 × 1 pixel. On
        // demande la capture au workflow, qui la prend avec `simctl io
        // screenshot` ; sans réponse, on se rabat sur la fenêtre.
        if let folder, let png = requestSimulatorScreenshot(name, in: folder) {
            let attachment = XCTAttachment(contentsOfFile: png)
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
            return
        }
        let window = app.windows.firstMatch
        let screenshot = window.exists ? window.screenshot() : XCUIScreen.main.screenshot()
        #elseif os(macOS)
        let window = app.windows.firstMatch
        let screenshot = window.exists ? window.screenshot() : XCUIScreen.main.screenshot()
        #else
        let screenshot = XCUIScreen.main.screenshot()
        #endif

        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)

        if let folder {
            try? screenshot.pngRepresentation.write(to: folder.appendingPathComponent("\(name).png"))
        }
    }

    #if os(visionOS)
    /// Dépose `<nom>.demande` dans le dossier des captures et attend que le
    /// workflow y écrive `<nom>.png` (60 s au plus).
    @MainActor private func requestSimulatorScreenshot(_ name: String, in folder: URL) -> URL? {
        let request = folder.appendingPathComponent("\(name).demande")
        let png = folder.appendingPathComponent("\(name).png")
        try? FileManager.default.removeItem(at: png)
        guard (try? Data().write(to: request)) != nil else { return nil }
        let deadline = Date().addingTimeInterval(60)
        while Date() < deadline {
            if FileManager.default.fileExists(atPath: png.path) { return png }
            pause(0.25)
        }
        try? FileManager.default.removeItem(at: request)
        return nil
    }
    #endif
}
