import SwiftUI
import OptiKit
import OptiInterface

/// Pourquoi l’offre s’ouvre : l’écran commence par là et met en avant le
/// premier niveau qui suffit, pour que la raison et la solution soient
/// claires.
enum UpgradeReason: Identifiable, Hashable {
    /// Ajouter un cours, `existing` cours étant déjà saisis.
    case addCourse(existing: Int)
    /// Générer un horaire de `courses` cours.
    case generate(courses: Int)
    /// Une capacité réservée à un niveau.
    case capability(Capability)
    /// Ouvert depuis Réglages, sans action en cours.
    case discover

    var id: String { String(describing: self) }

    /// Le premier niveau qui débloque ce qui était demandé.
    var requiredTier: Tier {
        switch self {
        case .addCourse(let existing): Tier.needed(forCourses: existing + 1)
        case .generate(let courses): Tier.needed(forCourses: courses)
        case .capability(let capability): capability.minimumTier
        case .discover: .plus
        }
    }

    var title: String {
        switch self {
        case .addCourse, .generate: String(localized: "Plus de cours à planifier")
        case .capability(.deviceCalendars): String(localized: "Calendriers de l’appareil")
        case .capability(.multipleCalendars): String(localized: "Plusieurs calendriers")
        case .capability(.agendaFromSchedule): String(localized: "Horaire dans l’emploi du temps")
        case .capability(.liveActivity): String(localized: "Activité en direct")
        case .capability(.assignments): String(localized: "Devoirs et examens")
        case .capability(.scenarios): String(localized: "Scénarios")
        case .discover: String(localized: "Abonnements OptiHoraire")
        }
    }

    var reason: String {
        let tier = requiredTier.title
        let summary = requiredTier.planningSummary
        switch self {
        case .addCourse(let existing):
            let courses = String(localized: "\(existing) cours")
            return String(localized: "Vos données comptent \(courses), la limite de votre version. Avec \(tier), planifiez \(summary).")
        case .generate(let count):
            let courses = String(localized: "\(count) cours")
            return String(localized: "Vos données comptent \(courses). Tout reste visible et modifiable\u{00A0}; la génération demande \(tier), qui planifie \(summary).")
        case .capability(.deviceCalendars):
            return String(localized: "Importer directement les calendriers de cet appareil fait partie d’\(tier). L’import d’un fichier .ics reste gratuit.")
        case .capability(.multipleCalendars):
            let calendars = String(localized: "\(PlanLimits.freeImportedCalendars) calendrier importé")
            let personal = PlanLimits.personalCalendarName
            return String(localized: "La version gratuite garde \(calendars) à la fois, en plus de vos événements « \(personal) ». Retirez l’ancien dans Réglages, importez dans le même calendrier, ou passez à \(tier) pour les garder tous.")
        case .capability(.agendaFromSchedule):
            return String(localized: "Ajouter l’horaire généré à votre emploi du temps fait partie d’\(tier).")
        case .capability(.assignments):
            return String(localized: "Suivre devoirs, examens, lectures et projets, avec rappels et widget «\u{00A0}À remettre\u{00A0}», fait partie d’\(tier). Les travaux déjà saisis restent visibles et modifiables.")
        case .capability(.liveActivity):
            return String(localized: "Voir la séance en cours et la suivante sur l’écran verrouillé, dans la Dynamic Island et sur l’Apple Watch fait partie d’\(tier).")
        case .capability(.scenarios):
            return String(localized: "Garder plusieurs scénarios d’horaire, les comparer et verrouiller des séances fait partie d’\(tier). Le scénario en cours reste visible et modifiable.")
        case .capability:
            return String(localized: "Cette fonction fait partie d’\(tier).")
        case .discover:
            return String(localized: "Tout votre emploi du temps au même endroit avec OptiHoraire Plus, ou tout un établissement à planifier avec OptiHoraire Pro.")
        }
    }

    var systemImage: String {
        switch self {
        case .addCourse, .generate: "square.grid.3x3.topleft.filled"
        case .capability(.deviceCalendars): "calendar"
        case .capability(.multipleCalendars): "calendar.badge.plus"
        case .capability(.agendaFromSchedule): "calendar.badge.clock"
        case .capability(.assignments): "checklist"
        case .capability(.liveActivity): "timer"
        case .capability(.scenarios): "square.on.square"
        case .capability, .discover: "sparkles"
        }
    }
}

/// Erreur rendue par un formulaire quand une limite est atteinte (par
/// exemple si l’abonnement prend fin pendant la saisie).
nonisolated struct UpgradeRequiredError: LocalizedError {
    let reason: UpgradeReason
    /// Worked out on the main actor, where the reason's text lives.
    let message: String

    @MainActor
    init(reason: UpgradeReason) {
        self.reason = reason
        message = reason.reason
    }

    var errorDescription: String? { message }
}

extension View {
    /// Présente l’offre quand `reason` reçoit une valeur. À poser sur l’écran
    /// qui contient l’action verrouillée, y compris dans une feuille : chaque
    /// écran garde sa propre présentation.
    func upgradeOffer(_ reason: Binding<UpgradeReason?>) -> some View {
        sheet(item: reason) { reason in
            PlusPaywall(reason: reason)
        }
    }
}

/// Explique une limite à l’endroit où elle se fait sentir, avec une seule
/// action : voir l’offre. Pas d’urgence, pas de compte à rebours.
struct PlusNotice: View {
    let reason: UpgradeReason
    let open: () -> Void

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title3) private var iconSize: CGFloat = 32

    private var actionTitle: String { String(localized: "Voir \(reason.requiredTier.title)") }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 8) { icon; text }
                } else {
                    HStack(alignment: .top, spacing: 12) { icon; text }
                }
            }
            // Titre et explication lus d’un trait, puis le bouton.
            .accessibilityElement(children: .combine)

            Button(action: open) {
                Text(actionTitle)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            #if !os(macOS)
            .controlSize(.large)
            #endif
            .accessibilityHint("Ouvre l’offre\u{00A0}: formules, prix et essai gratuit.")
            .accessibilityInputLabels([Text(actionTitle), Text("Abonnements")])
        }
        .padding(.vertical, 4)
    }

    private var icon: some View {
        Image(systemName: reason.systemImage)
            .font(.title3)
            .foregroundStyle(.tint)
            .frame(width: iconSize, height: iconSize)
            .background(.tint.opacity(contrast == .increased ? 0.2 : 0.12), in: .rect(cornerRadius: 8, style: .continuous))
            .accessibilityHidden(true)
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(reason.title)
                .font(.headline)
            Text(reason.reason)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Une limite sur une liste de données (RecordList). Seuls les cours en ont.
enum RecordLimit {
    case courses

    func isReached(count: Int, in entitlements: Entitlements) -> Bool {
        switch self {
        case .courses: !entitlements.canAddCourse(toExisting: count)
        }
    }

    func reason(count: Int) -> UpgradeReason {
        switch self {
        case .courses: .addCourse(existing: count)
        }
    }

    /// Indice lu sur le bouton d’ajout une fois la limite atteinte.
    func addHint(count: Int) -> String {
        let tier = reason(count: count).requiredTier.title
        return String(localized: "Demande \(tier)\u{00A0}: la limite de cours de votre version est atteinte.")
    }
}

extension AppMode {
    /// Ce que le mode offre gratuitement et ce qu’ajoutent Plus et Pro,
    /// montré sous son résumé dans ModeChooser. Le choix reste libre.
    var plusNote: String {
        let free = PlanLimits.freeCourses
        let plus = PlanLimits.plusCourses
        return switch self {
        case .planning:
            String(localized: "Gratuit jusqu’à \(free)\u{00A0}cours\u{00A0}; \(plus)\u{00A0}cours avec OptiHoraire Plus, sans limite avec OptiHoraire Pro.")
        case .agenda:
            String(localized: "Gratuit avec un calendrier importé\u{00A0}; calendriers de l’appareil et calendriers multiples avec OptiHoraire Plus.")
        case .both:
            String(localized: "Gratuit jusqu’à \(free)\u{00A0}cours et un calendrier importé\u{00A0}; Plus complète l’emploi du temps et va jusqu’à \(plus)\u{00A0}cours, Pro planifie sans limite.")
        }
    }
}
