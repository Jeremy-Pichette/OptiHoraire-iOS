import SwiftUI
import WidgetKit
import OptiKit
import OptiInterface

/// « À remettre » : les prochains devoirs, examens, lectures et projets non
/// faits, les travaux en retard d’abord. Lit la bibliothèque partagée comme
/// « À venir » (App Group) ; les travaux se saisissent dans l’app, avec
/// OptiHoraire Plus. Sans abonnement, ceux déjà saisis restent affichés.
struct AssignmentsWidget: Widget {
    static let kind = "ARemettre"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: AssignmentsProvider()) { entry in
            AssignmentsWidgetView(entry: entry)
        }
        .configurationDisplayName("À remettre")
        .description("Les prochains devoirs et examens, avec leur échéance.")
        .supportedFamilies(Self.families)
    }

    private static var families: [WidgetFamily] {
        #if os(watchOS)
        return [.accessoryRectangular]
        #else
        return [.systemSmall, .systemMedium, .accessoryRectangular]
        #endif
    }
}

// MARK: - Timeline

nonisolated struct AssignmentsEntry: TimelineEntry {
    var date: Date
    var library: Library
    /// Non faits, les plus proches d’abord (en retard compris).
    var pending: [Assignment]

    var overdueCount: Int { pending.filter { $0.isOverdue(at: date) }.count }

    static let url = URL(string: "optihoraire://devoirs")!

    /// Smart Stack : en haut quand quelque chose est en retard ou dû
    /// aujourd’hui.
    var relevance: TimelineEntryRelevance? {
        guard let first = pending.first else { return TimelineEntryRelevance(score: 0, duration: 0) }
        if first.due < date || Calendar.current.isDate(first.due, inSameDayAs: date) {
            return TimelineEntryRelevance(score: 60, duration: 0)
        }
        return TimelineEntryRelevance(score: 5, duration: 0)
    }

    /// Une semaine plausible pour la galerie et les aperçus.
    static func sample(at date: Date = .now) -> AssignmentsEntry {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: date)
        func due(_ days: Int, _ minute: Int) -> Date {
            let day = calendar.date(byAdding: .day, value: days, to: today) ?? today
            return calendar.date(byAdding: .minute, value: minute, to: day) ?? day
        }
        // Sample names follow the device language (gallery only).
        let chemistry = String(localized: "Chimie générale", comment: "Exemple de cours (galerie de widgets)")
        let literature = String(localized: "Littérature québécoise", comment: "Exemple de cours (galerie de widgets)")
        let calculus = String(localized: "Calcul différentiel", comment: "Exemple de cours (galerie de widgets)")
        let college = String(localized: "Cégep", comment: "Exemple de nom de calendrier (galerie de widgets)")
        let events = [
            AgendaEvent(title: chemistry, day: 0, startMinute: 510, endMinute: 630, calendar: college, colorIndex: 0),
            AgendaEvent(title: literature, day: 1, startMinute: 645, endMinute: 735, calendar: college, colorIndex: 1),
            AgendaEvent(title: calculus, day: 2, startMinute: 795, endMinute: 915, calendar: college, colorIndex: 2),
        ]
        let prefix = AssignmentCourse.agendaPrefix
        let assignments = [
            Assignment(title: String(localized: "Rapport de laboratoire", comment: "Exemple de travail (galerie de widgets)"),
                       courseID: prefix + chemistry, kind: .project, due: due(1, 23 * 60 + 59), weight: 15),
            Assignment(title: String(localized: "Examen 2", comment: "Exemple de travail (galerie de widgets)"),
                       courseID: prefix + calculus, kind: .exam, due: due(3, 13 * 60 + 15), weight: 25),
            Assignment(title: String(localized: "Lire « Kamouraska »", comment: "Exemple de travail (galerie de widgets)"),
                       courseID: prefix + literature, kind: .reading, due: due(5, 10 * 60 + 45)),
            Assignment(title: String(localized: "Exercices 4.1 à 4.3", comment: "Exemple de travail (galerie de widgets)"),
                       courseID: prefix + calculus, kind: .homework, due: due(6, 8 * 60)),
        ]
        let library = Library(agenda: AgendaBook(events: events), assignments: assignments)
        return AssignmentsEntry(date: date, library: library, pending: library.pendingAssignments())
    }
}

nonisolated struct AssignmentsProvider: TimelineProvider {
    func placeholder(in context: Context) -> AssignmentsEntry {
        .sample()
    }

    func getSnapshot(in context: Context, completion: @escaping (AssignmentsEntry) -> Void) {
        let current = entry(at: .now)
        completion(context.isPreview && current.pending.isEmpty ? .sample() : current)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<AssignmentsEntry>) -> Void) {
        let now = Date.now
        let first = entry(at: now)
        let calendar = Calendar.current
        // À minuit, « Demain » devient « Aujourd’hui » ; à chaque échéance, le
        // travail passe « en retard ». L’app recharge le widget à chaque
        // modification.
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
            ?? now.addingTimeInterval(24 * 3600)
        let dues = first.pending.map(\.due).filter { $0 > now && $0 < midnight }
        let dates = Set(dues + [midnight]).sorted()
        let entries = [first] + dates.map {
            AssignmentsEntry(date: $0, library: first.library, pending: first.pending)
        }
        completion(Timeline(entries: entries, policy: .after(midnight)))
    }

    private func entry(at date: Date) -> AssignmentsEntry {
        let library = LibraryStore.load() ?? Library()
        return AssignmentsEntry(date: date, library: library, pending: library.pendingAssignments())
    }
}

// MARK: - Vues

struct AssignmentsWidgetView: View {
    let entry: AssignmentsEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let palette = Palette(entry.library.dataset)
        content(palette: palette)
            .widgetURL(AssignmentsEntry.url)
            .containerBackground(.fill.tertiary, for: .widget)
    }

    @ViewBuilder
    private func content(palette: Palette) -> some View {
        if let first = entry.pending.first {
            switch family {
            case .accessoryRectangular:
                rectangular(first)
            #if !os(watchOS)
            case .systemMedium:
                medium(palette: palette)
            #endif
            default:
                small(first, palette: palette)
            }
        } else {
            empty
        }
    }

    // MARK: Écran verrouillé

    private func rectangular(_ assignment: Assignment) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Image(systemName: "checklist")
                Text(countLine)
            }
            .font(.caption.weight(.semibold))
            .widgetAccentable()
            Text(assignment.title)
                .font(.headline)
                .lineLimit(1)
                .privacySensitive()
            Text(dueLine(assignment))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
    }

    // MARK: Écran d’accueil, En veille

    private func small(_ assignment: Assignment, palette: Palette) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            header
            Spacer(minLength: 0)
            Label(assignment.kind.label, systemImage: assignment.kind.systemImage)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(assignment.title)
                .font(.headline)
                .lineLimit(3)
                .minimumScaleFactor(0.8)
                .privacySensitive()
            if let course = entry.library.assignmentCourse(assignment.courseID) {
                courseLine(course, palette: palette)
                    .font(.caption)
            }
            dueText(assignment)
                .font(.caption.weight(.semibold))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
    }

    #if !os(watchOS)
    private func medium(palette: Palette) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            ForEach(entry.pending.prefix(3)) { assignment in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: assignment.kind.systemImage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 16)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(assignment.title)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .privacySensitive()
                        HStack(spacing: 6) {
                            dueText(assignment)
                            if let course = entry.library.assignmentCourse(assignment.courseID) {
                                courseLine(course, palette: palette)
                            }
                        }
                        .font(.caption2)
                        .lineLimit(1)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(AssignmentWording.spoken(
                    assignment,
                    course: entry.library.assignmentCourse(assignment.courseID)?.name,
                    now: entry.date))
            }
            if entry.pending.count > 3 {
                Text("Et \(entry.pending.count - 3) autres")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    #endif

    // MARK: Pièces

    private var header: some View {
        HStack(spacing: 5) {
            Image(systemName: "checklist")
                .widgetAccentable()
            Text("À remettre")
                .textCase(.uppercase)
            Spacer(minLength: 0)
            if entry.overdueCount > 0 {
                // Une icône et un nombre : le retard ne repose pas sur le rouge.
                Label {
                    Text(entry.overdueCount, format: .number)
                } icon: {
                    Image(systemName: "exclamationmark.circle.fill")
                }
                    .foregroundStyle(renderingMode == .fullColor ? AnyShapeStyle(Palette.signal) : AnyShapeStyle(.primary))
                    .widgetAccentable()
            }
        }
        .font(.caption2.weight(.bold))
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(countLine)
        .accessibilityAddTraits(.isHeader)
    }

    /// Le cours : un point de sa couleur en couleurs complètes, sa forme
    /// en rendu teinté ou avec Différencier sans couleur, et son nom.
    private func courseLine(_ course: AssignmentCourse, palette: Palette) -> some View {
        CourseBadge(name: course.name, color: courseColor(course, palette: palette), symbol: palette.symbol(for: course.tint))
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }

    private func courseColor(_ course: AssignmentCourse, palette: Palette) -> Color {
        renderingMode == .fullColor ? palette.color(for: course.tint) : .primary
    }

    @ViewBuilder
    private func dueText(_ assignment: Assignment) -> some View {
        if assignment.isOverdue(at: entry.date) {
            Label("En retard", systemImage: "exclamationmark.circle")
                .foregroundStyle(renderingMode == .fullColor ? AnyShapeStyle(Palette.signal) : AnyShapeStyle(.primary))
        } else {
            Text(dueLine(assignment))
                .foregroundStyle(.secondary)
        }
    }

    private func dueLine(_ assignment: Assignment) -> String {
        if assignment.isOverdue(at: entry.date) {
            return String(localized: "En retard", comment: "État d’un travail dont l’échéance est passée")
        }
        return AssignmentWording.due(assignment.due, relativeTo: entry.date)
    }

    /// « 3 à remettre, 1 en retard ».
    private var countLine: String {
        let count = entry.pending.count
        let overdue = entry.overdueCount
        if overdue > 0 {
            return String(localized: "\(count) à remettre, \(overdue) en retard",
                          comment: "Widget : nombre de travaux à remettre, puis nombre en retard")
        }
        return String(localized: "\(count) à remettre", comment: "Widget : nombre de travaux à remettre")
    }

    /// Ce que VoiceOver lit : le nombre, puis le prochain travail, heures en
    /// toutes lettres.
    private var summary: String {
        guard let first = entry.pending.first else {
            return String(localized: "Rien à remettre", comment: "Aucun travail à remettre")
        }
        let course = entry.library.assignmentCourse(first.courseID)?.name
        let spoken = AssignmentWording.spoken(first, course: course, now: entry.date)
        return String(localized: "\(countLine). Prochain\u{00A0}: \(spoken)",
                      comment: "VoiceOver, widget : le décompte, puis le prochain travail")
    }

    @ViewBuilder
    private var empty: some View {
        switch family {
        case .accessoryRectangular:
            VStack(alignment: .leading) {
                Text("Rien à remettre")
                    .font(.headline)
                    .widgetAccentable()
                Text("Ajoutez vos travaux dans OptiHoraire.")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        default:
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "checkmark.circle")
                    .foregroundStyle(.tint)
                    .widgetAccentable()
                    .accessibilityHidden(true)
                Text("Rien à remettre")
                    .font(.headline)
                Text("Ajoutez devoirs et examens dans OptiHoraire.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: - Aperçus

#if os(iOS)
#Preview(as: .systemSmall) {
    AssignmentsWidget()
} timeline: {
    AssignmentsEntry.sample()
}

#Preview(as: .systemMedium) {
    AssignmentsWidget()
} timeline: {
    AssignmentsEntry.sample()
}

#Preview(as: .accessoryRectangular) {
    AssignmentsWidget()
} timeline: {
    AssignmentsEntry.sample()
}
#endif
