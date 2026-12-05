import Foundation
#if !OPTI_UITESTS
import SwiftUI
import OptiKit
import OptiInterface
#endif

// Captures d’écran App Store produites sur la CI (.github/workflows/screenshots.yml).
//
// Ce fichier est compilé à deux endroits :
// - dans les apps iPhone/iPad/Vision Pro et Mac (Apps/Studio) : la partie
//   « crochet » ci-dessous prépare des données d’exemple quand l’app est lancée
//   avec l’argument `-screenshots` ;
// - dans les cibles de tests UI (condition OPTI_UITESTS) : seules les constantes
//   partagées sont visibles, pour que tests et vues utilisent les mêmes
//   identifiants.

/// Identifiants d’accessibilité posés sur les vues et lus par les tests UI.
/// Jamais traduits : les tests tournent en français et en anglais.
nonisolated enum ScreenshotID {
    /// ModeChooser : la vue racine (ScrollView).
    static let modeChooser = "choixMode"
    /// ModeChooser : le bouton « Continuer ».
    static let modeContinue = "choixMode.continuer"
    /// ScheduleScreen : la grille de la semaine (WeekGrid).
    static let weekGrid = "horaire.grille"
    /// ScheduleScreen : le bouton « Générer » de la barre d’outils.
    static let generateToolbar = "horaire.generer"
    /// GenerateView : le grand bouton « Générer » au bas des réglages.
    static let generateStart = "generation.lancer"
    /// GenerateView : RunningView (génération en cours).
    static let generationRunning = "generation.enCours"
    /// GenerateView : OutcomeView, cas `.scheduled` (horaire prêt).
    static let generationDone = "generation.terminee"
    /// GenerateView : le bouton « Voir l’horaire ».
    static let showSchedule = "generation.voirHoraire"
    /// AgendaScreen : la ScrollView du contenu (semaine affichée).
    static let agendaContent = "agenda.contenu"
    /// AgendaScreen : ConflictBanner (chevauchements signalés).
    static let conflictBanner = "agenda.chevauchements"
    /// CoursesScreen : la liste des cours (RecordList).
    static let courseList = "donnees.cours"
    /// CoursesScreen : chaque ligne de cours.
    static let courseRow = "donnees.cours.ligne"
    /// PlusPaywall : le bouton d’achat (actif une fois les formules chargées).
    static let subscriptionPurchase = "abonnement.acheter"
}

/// Arguments de lancement reconnus par le crochet.
nonisolated enum ScreenshotArgument {
    /// Charge les données d’exemple, choisit « Les deux », passe en clair.
    static let enable = "-screenshots"
    /// Avec `-screenshots` : garde l’écran de choix du mode (première ouverture).
    static let welcome = "-screenshots-accueil"
    /// Avec `-screenshots` : suivi d’une valeur de `RootView.Destination`
    /// (agenda, schedule, courses…), l’onglet ouvert au lancement.
    static let destination = "-screenshots-onglet"
    /// Avec `-screenshots` et l’onglet Réglages : ouvre l’offre d’abonnement
    /// (capture demandée par la revue de chaque abonnement).
    static let subscription = "-screenshots-abonnement"
}

#if !OPTI_UITESTS
/// Le crochet de l’app. Sans `-screenshots`, il ne fait rien :
/// `makeStore()` rend un `Store()` ordinaire et le modificateur est neutre.
///
/// La date (mercredi 9 décembre 2026, 10 h, heure de l’Est) n’est pas figée
/// ici : l’app lit `Date.now` à de nombreux endroits. Le workflow règle donc
/// l’horloge de la machine (que les simulateurs partagent) et le fuseau
/// (`TZ=America/Toronto`) avant de lancer les tests.
enum ScreenshotSupport {
    private static let arguments = ProcessInfo.processInfo.arguments

    static var isActive: Bool { arguments.contains(ScreenshotArgument.enable) }

    private static var showsWelcome: Bool { isActive && arguments.contains(ScreenshotArgument.welcome) }

    /// `-screenshots-abonnement` : Réglages ouvre l’offre au lancement.
    static var showsSubscription: Bool { isActive && arguments.contains(ScreenshotArgument.subscription) }

    /// L’onglet demandé par `-screenshots-onglet`, s’il y en a un.
    static var destination: RootView.Destination? {
        guard isActive,
              let index = arguments.firstIndex(of: ScreenshotArgument.destination),
              arguments.indices.contains(index + 1)
        else { return nil }
        return RootView.Destination(rawValue: arguments[index + 1])
    }

    /// Le magasin de l’app ; prérempli en mode captures.
    static func makeStore() -> Store {
        guard isActive else { return Store() }
        #if targetEnvironment(simulator)
        // Simulateur : les données d’exemple sont enregistrées, pour que le
        // workflow les reprenne sur l’Apple TV et l’Apple Watch.
        let store = Store()
        #else
        // Vrai appareil ou Mac : rien sur le disque ni dans iCloud, pour ne
        // jamais remplacer les données de l’utilisateur.
        let store = Store(previewing: Library(modifiedAt: .distantPast))
        #endif

        store.loadSample()
        store.updateAgenda { $0 = sampleAgenda }
        store.mode = showsWelcome ? nil : .both
        // Une étudiante plutôt que tout l’établissement : une semaine lisible.
        let student = Scope.student("2412345")
        if student.exists(in: store.dataset) {
            store.scope = student
        }
        if !showsWelcome {
            // Graine fixe : le même horaire à chaque capture.
            store.generate(with: GenerationOptions(seed: 2026))
            Task {
                while store.generation.isRunning {
                    try? await Task.sleep(for: .milliseconds(100))
                }
                // Laisse GenerateView s’ouvrir sur ses réglages, pas sur ce résultat.
                store.acknowledgeGeneration()
            }
        }
        return store
    }

    /// Les données d’exemple sont-elles en anglais ? Même règle que
    /// `Dataset.localizedSample()` : la langue préférée de l’app.
    private static var usesEnglish: Bool {
        Bundle.main.preferredLocalizations.first?.lowercased().hasPrefix("en") ?? false
    }

    /// Un emploi du temps personnel crédible : cours au cégep (ou au college
    /// en anglais), quarts de travail et entraînements, avec un chevauchement
    /// le mercredi. Les cours sont ceux de l’étudiante 2412345.
    static var sampleAgenda: AgendaBook {
        usesEnglish ? englishAgenda : frenchAgenda
    }

    private static func event(_ title: String, _ location: String, day: Int, _ start: (Int, Int), _ end: (Int, Int),
                              _ calendar: String, color: Int) -> AgendaEvent {
        AgendaEvent(
            title: title, location: location,
            day: day, startMinute: start.0 * 60 + start.1, endMinute: end.0 * 60 + end.1,
            calendar: calendar, colorIndex: color)
    }

    private static var frenchAgenda: AgendaBook {
        let cegep = "Cégep — Automne 2026"
        let work = "Travail"
        let sport = "Sport"
        return AgendaBook(
            events: [
                event("Écriture et littérature", "Salle A-201", day: 0, (8, 30), (10, 0), cegep, color: 0),
                event("Programmation", "Salle C-305", day: 0, (13, 0), (15, 0), cegep, color: 0),
                event("English for College", "Salle A-202", day: 1, (10, 0), (12, 0), cegep, color: 0),
                event("Español I", "Salle A-201", day: 1, (13, 30), (15, 0), cegep, color: 0),
                event("Écriture et littérature", "Salle A-201", day: 2, (8, 30), (10, 0), cegep, color: 0),
                event("Programmation (labo)", "Laboratoire B-110", day: 2, (13, 0), (16, 0), cegep, color: 0),
                event("Quart au café", "Café du Quartier", day: 2, (15, 0), (19, 0), work, color: 1),
                event("Español I", "Salle A-201", day: 3, (9, 0), (10, 0), cegep, color: 0),
                event("Entraînement de volleyball", "Gymnase", day: 3, (18, 0), (20, 0), sport, color: 2),
                event("Quart au café", "Café du Quartier", day: 5, (9, 0), (15, 0), work, color: 1),
            ],
            policy: .ask)
    }

    private static var englishAgenda: AgendaBook {
        let college = "College — Fall 2026"
        let work = "Work"
        let sport = "Sports"
        return AgendaBook(
            events: [
                event("College Writing", "Room A-201", day: 0, (8, 30), (10, 0), college, color: 0),
                event("Intro to Programming", "Room C-305", day: 0, (13, 0), (15, 0), college, color: 0),
                event("Public Speaking", "Room A-202", day: 1, (10, 0), (12, 0), college, color: 0),
                event("Spanish I", "Room A-201", day: 1, (13, 30), (15, 0), college, color: 0),
                event("College Writing", "Room A-201", day: 2, (8, 30), (10, 0), college, color: 0),
                event("Intro to Programming (Lab)", "Lab B-110", day: 2, (13, 0), (16, 0), college, color: 0),
                event("Shift at the Coffee Shop", "Corner Coffee Co.", day: 2, (15, 0), (19, 0), work, color: 1),
                event("Spanish I", "Room A-201", day: 3, (9, 0), (10, 0), college, color: 0),
                event("Volleyball Practice", "Gym", day: 3, (18, 0), (20, 0), sport, color: 2),
                event("Shift at the Coffee Shop", "Corner Coffee Co.", day: 5, (9, 0), (15, 0), work, color: 1),
            ],
            policy: .ask)
    }
}

extension View {
    /// À poser sur la vue racine de chaque scène : en mode captures, force
    /// l’apparence claire. Neutre sinon, et toujours sur Apple Vision Pro :
    /// le verre des fenêtres attend un texte clair, et l’apparence claire y
    /// rendait accent, textes et fonds sombres sur verre, illisibles.
    func screenshotSupport() -> some View {
        #if os(visionOS)
        self
        #else
        preferredColorScheme(ScreenshotSupport.isActive ? .light : nil)
        #endif
    }
}
#endif
