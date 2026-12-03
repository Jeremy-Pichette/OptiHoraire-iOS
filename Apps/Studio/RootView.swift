import SwiftUI
import OptiKit
import OptiInterface

/// Tabs on iPhone, a sidebar on iPad and Mac, an ornament on Vision Pro:
/// one navigation structure, adapted by the system. Which tabs appear
/// depends on the mode the user picked.
struct RootView: View {
    enum Destination: String, Hashable {
        case agenda, schedule, courses, teachers, rooms, students, settings
    }

    @Environment(Store.self) private var store
    @SceneStorage("destination") private var destination: Destination = .agenda

    var body: some View {
        if let mode = store.mode {
            tabs(for: mode)
                .onAppear { fixDestination(for: mode) }
                .onChange(of: mode) { _, mode in fixDestination(for: mode) }
        } else {
            ModeChooser()
        }
    }

    private func tabs(for mode: AppMode) -> some View {
        TabView(selection: $destination) {
            if mode.includesAgenda {
                Tab("Emploi du temps", systemImage: "calendar", value: .agenda) {
                    AgendaScreen()
                }
                .badge(store.agenda.conflicts.count)
            }
            if mode.includesPlanning {
                Tab("Horaire généré", systemImage: "square.grid.3x3.topleft.filled", value: .schedule) {
                    ScheduleScreen()
                }
                TabSection("Données") {
                    Tab("Cours", systemImage: "books.vertical", value: Destination.courses) {
                        CoursesScreen()
                    }
                    Tab("Enseignants", systemImage: "person.2", value: Destination.teachers) {
                        TeachersScreen()
                    }
                    Tab("Locaux", systemImage: "door.left.hand.open", value: Destination.rooms) {
                        RoomsScreen()
                    }
                    Tab("Élèves", systemImage: "graduationcap", value: Destination.students) {
                        StudentsScreen()
                    }
                }
            }
            Tab("Réglages", systemImage: "gearshape", value: .settings) {
                SettingsScreen()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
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
