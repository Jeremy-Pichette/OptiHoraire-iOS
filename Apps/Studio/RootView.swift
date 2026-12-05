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
    @SceneStorage("destination") private var destination: Destination = .agenda
    /// Barre étroite : la liste ouverte dans l’onglet « Données ».
    @SceneStorage("donnees") private var dataSection: Destination = .courses
    @AppStorage("tabCustomization") private var customization = TabViewCustomization()

    var body: some View {
        Group {
            if let mode = store.mode {
                tabs(for: mode)
                    .onAppear {
                        // App Store captures open on the tab they ask for.
                        if let requested = ScreenshotSupport.destination { destination = requested }
                        fixDestination(for: mode)
                        fitDataDestination()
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
                Tab(agendaTitle, systemImage: "calendar", value: .agenda) {
                    AgendaScreen()
                }
                .badge(store.agenda.conflicts.count)
                .customizationID("onglet.agenda")
            }
            if mode.includesPlanning {
                Tab(scheduleTitle, systemImage: "square.grid.3x3.topleft.filled", value: .schedule) {
                    ScheduleScreen()
                }
                .customizationID("onglet.horaire")
            }
            // Devoirs et examens (OptiHoraire Plus) : visible dans tous les
            // modes ; sans abonnement, l’écran explique l’offre et garde les
            // travaux déjà saisis.
            Tab(assignmentsTitle, systemImage: "checklist", value: .assignments) {
                AssignmentsScreen()
            }
            .badge(overdueAssignments)
            .customizationID("onglet.devoirs")
            if mode.includesPlanning {
                if usesCompactTabs {
                    // Une barre étroite ne tient pas neuf onglets : les quatre
                    // listes de données n’en font qu’un, et le menu du titre
                    // passe de l’une à l’autre.
                    Tab("Données", systemImage: "books.vertical", value: Destination.courses) {
                        dataScreen
                            .environment(\.dataSectionMenu, $dataSection)
                    }
                    .customizationID("onglet.donnees")
                } else {
                    TabSection("Données") {
                        Tab("Cours", systemImage: "books.vertical", value: Destination.courses) {
                            CoursesScreen()
                        }
                        .customizationID("onglet.cours")
                        Tab("Enseignants", systemImage: "person.2", value: Destination.teachers) {
                            TeachersScreen()
                        }
                        .customizationID("onglet.enseignants")
                        Tab("Locaux", systemImage: "door.left.hand.open", value: Destination.rooms) {
                            RoomsScreen()
                        }
                        .customizationID("onglet.locaux")
                        Tab("Élèves", systemImage: "graduationcap", value: Destination.students) {
                            StudentsScreen()
                        }
                        .customizationID("onglet.eleves")
                    }
                    .customizationID("section.donnees")
                }
            }
            Tab("Réglages", systemImage: "gearshape", value: .settings) {
                SettingsScreen()
            }
            .customizationID("onglet.reglages")
        }
        .tabViewStyle(.sidebarAdaptable)
        .tabViewCustomization($customization)
    }

    /// Barre d’onglets d’iPhone : cinq onglets au plus. Selon l’appareil et
    /// non la classe de taille : l’iPhone Duo déplié se dit « régulier » mais
    /// garde la barre d’iPhone, qui tassait alors les neuf onglets. Même
    /// chose dans l’ornement de Vision Pro, qui montrait la section « Données »
    /// comme un rond vide. iPad et Mac gardent la barre latérale.
    private var usesCompactTabs: Bool {
        #if os(visionOS)
        true
        #elseif os(iOS)
        UIDevice.current.userInterfaceIdiom == .phone
        #else
        false
        #endif
    }

    // Noms courts dans la barre d’iPhone : les noms complets, côte à côte,
    // s’y touchaient (iPhone Duo surtout). La barre latérale garde les longs.
    private var agendaTitle: LocalizedStringKey { usesCompactTabs ? "Agenda" : "Emploi du temps" }
    private var scheduleTitle: LocalizedStringKey { usesCompactTabs ? "Horaire" : "Horaire généré" }
    private var assignmentsTitle: LocalizedStringKey { usesCompactTabs ? "Devoirs" : "Devoirs et examens" }

    /// La liste affichée dans l’onglet « Données » de la barre étroite.
    @ViewBuilder private var dataScreen: some View {
        switch dataSection {
        case .teachers: TeachersScreen()
        case .rooms: RoomsScreen()
        case .students: StudentsScreen()
        default: CoursesScreen()
        }
    }

    /// Passe d’une présentation à l’autre sans perdre la liste ouverte :
    /// barre étroite, un seul onglet « Données » ; sinon, un onglet par liste.
    private func fitDataDestination() {
        if usesCompactTabs {
            switch destination {
            case .courses, .teachers, .rooms, .students:
                dataSection = destination
                destination = .courses
            default:
                break
            }
        } else if destination == .courses, dataSection != .courses {
            destination = dataSection
        }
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

extension EnvironmentValues {
    /// Posé par RootView sur l’onglet « Données » de la barre étroite : la
    /// liste affichée, que le menu du titre de RecordList fait changer.
    @Entry var dataSectionMenu: Binding<RootView.Destination>?
}

/// Le menu du titre des listes de données (barre étroite seulement) :
/// Cours, Enseignants, Locaux, Élèves.
struct DataSectionTitleMenu: ViewModifier {
    @Environment(\.dataSectionMenu) private var selection

    func body(content: Content) -> some View {
        if let selection {
            content
                #if os(iOS) || os(visionOS)
                // Le chevron du menu ne paraît qu’à côté d’un titre en ligne.
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbarTitleMenu {
                    Picker("Données", selection: selection) {
                        Label("Cours", systemImage: "books.vertical").tag(RootView.Destination.courses)
                        Label("Enseignants", systemImage: "person.2").tag(RootView.Destination.teachers)
                        Label("Locaux", systemImage: "door.left.hand.open").tag(RootView.Destination.rooms)
                        Label("Élèves", systemImage: "graduationcap").tag(RootView.Destination.students)
                    }
                }
        } else {
            content
        }
    }
}
