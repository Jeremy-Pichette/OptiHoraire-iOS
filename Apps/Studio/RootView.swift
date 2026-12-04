import SwiftUI
import OptiKit
import OptiInterface

/// Tabs on iPhone, a sidebar on iPad and Mac, an ornament on Vision Pro:
/// one navigation structure, adapted by the system. Which tabs appear
/// depends on the mode the user picked. On iPad and Mac the sidebar can be
/// rearranged and trimmed; the arrangement is kept between launches.
struct RootView: View {
    enum Destination: String, Hashable {
        case agenda, schedule, assignments, courses, teachers, rooms, students, settings
    }

    @Environment(Store.self) private var store
    /// Injecté par l’app (OptiHoraireApp, OptiHoraireMacApp) ; relu au
    /// retour au premier plan pour qu’un abonnement pris, échu ou partagé
    /// ailleurs se reflète sans relancer.
    @Environment(Entitlements.self) private var entitlements
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    @SceneStorage("destination") private var destination: Destination = .agenda
    @AppStorage("tabCustomization") private var customization = TabViewCustomization()

    var body: some View {
        Group {
            if let mode = store.mode {
                tabs(for: mode)
                    .onAppear {
                        // App Store captures open on the tab they ask for.
                        if let requested = ScreenshotSupport.destination { destination = requested }
                        fixDestination(for: mode)
                    }
                    .onChange(of: mode) { _, mode in fixDestination(for: mode) }
                    .transition(.opacity)
            } else {
                ModeChooser()
                    .transition(.opacity)
            }
        }
        // A cross-fade between the welcome screen and the app. Nothing
        // moves, so it suits Reduce Motion too, only shorter.
        .animation(reduceMotion ? .linear(duration: 0.15) : .smooth(duration: 0.35), value: store.mode == nil)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await entitlements.refresh() }
            }
        }
        // Achats commencés dans l’App Store (achats intégrés mis en avant).
        .storePromotions()
        // Rappels avant les cours : replanifiés quand la bibliothèque, le
        // mode, la portée ou les réglages changent, et au premier plan.
        .lessonReminders()
        .lessonLiveActivity()
        // Le widget « À remettre » ouvre la liste des devoirs.
        .onOpenURL { url in
            if url.scheme == "optihoraire", url.host == "devoirs", store.mode != nil {
                destination = .assignments
            }
        }
    }

    private func tabs(for mode: AppMode) -> some View {
        TabView(selection: $destination) {
            if mode.includesAgenda {
                Tab("Emploi du temps", systemImage: "calendar", value: .agenda) {
                    AgendaScreen()
                }
                .badge(store.agenda.conflicts.count)
                .customizationID("onglet.agenda")
            }
            if mode.includesPlanning {
                Tab("Horaire généré", systemImage: "square.grid.3x3.topleft.filled", value: .schedule) {
                    ScheduleScreen()
                }
                .customizationID("onglet.horaire")
            }
            // Devoirs et examens (OptiHoraire Plus) : visible dans tous les
            // modes ; sans abonnement, l’écran explique l’offre et garde les
            // travaux déjà saisis.
            Tab("Devoirs et examens", systemImage: "checklist", value: .assignments) {
                AssignmentsScreen()
            }
            .badge(overdueAssignments)
            .customizationID("onglet.devoirs")
            if mode.includesPlanning {
                TabSection("Données") {
                    Tab("Cours", systemImage: "books.vertical", value: Destination.courses) {
                        CoursesScreen()
                    }
                    .customizationID("onglet.cours")
                    Tab("Enseignants", systemImage: "person.2", value: Destination.teachers) {
                        TeachersScreen()
                    }
                    .customizationID("onglet.enseignants")
                    .defaultVisibility(secondaryTabVisibility, for: .tabBar)
                    Tab("Locaux", systemImage: "door.left.hand.open", value: Destination.rooms) {
                        RoomsScreen()
                    }
                    .customizationID("onglet.locaux")
                    .defaultVisibility(secondaryTabVisibility, for: .tabBar)
                    Tab("Élèves", systemImage: "graduationcap", value: Destination.students) {
                        StudentsScreen()
                    }
                    .customizationID("onglet.eleves")
                    .defaultVisibility(secondaryTabVisibility, for: .tabBar)
                }
                .customizationID("section.donnees")
            }
            Tab("Réglages", systemImage: "gearshape", value: .settings) {
                SettingsScreen()
            }
            .customizationID("onglet.reglages")
            .defaultVisibility(secondaryTabVisibility, for: .tabBar)
        }
        .tabViewStyle(.sidebarAdaptable)
        .tabViewCustomization($customization)
    }

    /// Barre d’onglets large (iPad, iPhone Duo déplié) : elle affiche tous
    /// les onglets côte à côte et les tasse. On n’y garde que les principaux ;
    /// les autres restent dans la barre latérale et la personnalisation.
    /// Sur iPhone (largeur compacte), rien ne change.
    private var secondaryTabVisibility: Visibility {
        #if os(iOS)
        horizontalSizeClass == .regular ? .hidden : .automatic
        #else
        .automatic
        #endif
    }

    /// Travaux en retard, pour la pastille de l’onglet.
    private var overdueAssignments: Int {
        let now = Date.now
        return store.assignments.filter { $0.isOverdue(at: now) }.count
    }

    /// Lands on a tab that exists after the mode changes.
    private func fixDestination(for mode: AppMode) {
        switch destination {
        case .agenda where !mode.includesAgenda:
            destination = .schedule
        case .schedule, .courses, .teachers, .rooms, .students:
            if !mode.includesPlanning { destination = .agenda }
        default:
            break
        }
    }
}
