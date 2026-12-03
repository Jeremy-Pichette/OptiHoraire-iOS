import SwiftUI
import OptiInterface

/// Tabs on iPhone, a sidebar on iPad and Mac, an ornament on Vision Pro:
/// one navigation structure, adapted by the system.
struct RootView: View {
    enum Destination: String, Hashable {
        case schedule, courses, teachers, rooms, students
    }

    @SceneStorage("destination") private var destination: Destination = .schedule

    var body: some View {
        TabView(selection: $destination) {
            Tab("Horaire", systemImage: "calendar", value: .schedule) {
                ScheduleScreen()
            }
            TabSection("Données") {
                Tab("Cours", systemImage: "books.vertical", value: .courses) {
                    CoursesScreen()
                }
                Tab("Enseignants", systemImage: "person.2", value: .teachers) {
                    TeachersScreen()
                }
                Tab("Locaux", systemImage: "door.left.hand.open", value: .rooms) {
                    RoomsScreen()
                }
                Tab("Élèves", systemImage: "graduationcap", value: .students) {
                    StudentsScreen()
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
    }
}
