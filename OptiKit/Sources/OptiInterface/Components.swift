import SwiftUI
import OptiKit

// MARK: - Shared metrics and wording

/// Sizes every platform agrees on.
public nonisolated enum Metrics {
    /// The smallest comfortable target: 44 pt on iPhone, iPad and Mac, 60 pt
    /// on Apple Vision Pro, where the eyes point.
    public static var minimumHitTarget: CGFloat {
        #if os(visionOS)
        60
        #else
        44
        #endif
    }
}

/// Times as VoiceOver should say them, in the user's language and time
/// format: "de 8 h 30 à 10 h 30" in French, "from 8:30 AM to 10:30 AM" in
/// English. The system's own time format is what voices read best.
public nonisolated enum SpokenTime {
    /// "8 h 30", "14 h 30", "2:30 PM", as the locale writes a time.
    public static func clock(_ minute: Int, locale: Locale = .current) -> String {
        Week.clock(minute: minute, locale: locale)
    }

    /// "de 8 h 30 à 10 h 30", "from 8:30 AM to 10:30 AM".
    public static func range(_ start: Int, _ end: Int, locale: Locale = .current) -> String {
        let from = clock(start, locale: locale)
        let to = clock(end, locale: locale)
        // Looked up in OptiKit's catalog, which any thread can read.
        return String(
            localized: "de \(from) à \(to)",
            bundle: OptiKitResources.bundle,
            locale: locale,
            comment: "Plage horaire lue par VoiceOver : de 8 h 30 à 10 h 30")
    }

    /// The day's name in the middle of a sentence: "lundi", "Monday".
    public static func day(_ index: Int, locale: Locale = .current) -> String {
        Week.sentenceDayName(index, locale: locale)
    }

    /// An hour on a time grid's edge: "8 h", "8 AM".
    public static func hourLabel(_ minute: Int, locale: Locale = .current) -> String {
        Week.hourLabel(minute: minute, locale: locale)
    }
}

extension Palette {
    /// The style for secondary text in OptiHoraire's components: the
    /// AA-contrast gray, or the system's vibrant secondary on visionOS glass.
    public static var secondaryStyle: AnyShapeStyle {
        #if os(visionOS)
        AnyShapeStyle(.secondary)
        #else
        AnyShapeStyle(secondaryText)
        #endif
    }

    /// Le texte ou le pictogramme posé sur un fond de la teinte (pastille du
    /// jour, icône choisie). Ailleurs, la couleur du fond de l’écran ; sur le
    /// verre de visionOS, `.background` est presque blanc comme la teinte :
    /// on y prend le noir.
    public static var onTintStyle: AnyShapeStyle {
        #if os(visionOS)
        AnyShapeStyle(Color.black)
        #else
        AnyShapeStyle(.background)
        #endif
    }
}

extension Lesson {
    /// Everything VoiceOver needs about a lesson, in reading order:
    /// "Français, lundi, de 8 h 30 à 10 h 30, Salle A-201, Mme Tremblay".
    public func spokenDescription(includesDay: Bool = true) -> String {
        var parts = [courseName]
        if includesDay { parts.append(SpokenTime.day(day)) }
        parts.append(SpokenTime.range(startMinute, endMinute))
        if !roomName.isEmpty { parts.append(roomName) }
        if !teacherName.isEmpty { parts.append(teacherName) }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Actions

/// Something the user can do to an item on a grid or in a list. The same
/// actions appear in the context menu (long press, secondary click) and in
/// VoiceOver's Actions rotor, so no gesture is the only way in.
public struct ScheduleAction: Identifiable {
    public var title: String
    public var systemImage: String
    public var role: ButtonRole?
    public var perform: () -> Void

    public var id: String { title }

    public init(_ title: String, systemImage: String, role: ButtonRole? = nil, perform: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.role = role
        self.perform = perform
    }
}

extension View {
    /// Offers `actions` as a context menu and as VoiceOver custom actions.
    @ViewBuilder
    public func scheduleActions(_ actions: [ScheduleAction]) -> some View {
        if actions.isEmpty {
            self
        } else {
            self
                #if !os(watchOS)
                .contextMenu {
                    ForEach(actions) { action in
                        Button(role: action.role, action: action.perform) {
                            Label(action.title, systemImage: action.systemImage)
                        }
                    }
                }
                #endif
                .accessibilityActions {
                    ForEach(actions) { action in
                        Button(action.title, action: action.perform)
                    }
                }
        }
    }
}

/// A rounded rectangle that reaches at least `minHeight`, centred on the
/// view: short blocks on a time grid keep their true height on screen but
/// still take a full-size touch.
nonisolated struct MinimumHitShape: Shape {
    var minHeight: CGFloat
    var cornerRadius: CGFloat = 6

    func path(in rect: CGRect) -> Path {
        let extra = max(0, minHeight - rect.height) / 2
        return Path(roundedRect: rect.insetBy(dx: 0, dy: -extra), cornerRadius: cornerRadius, style: .continuous)
    }
}

// MARK: - Small pieces

/// The shape that stands for a course or calendar when Differentiate Without
/// Color is on. Draws nothing otherwise.
public struct ColorGlyph: View {
    public var color: Color
    public var symbol: String?

    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate

    public init(color: Color, symbol: String?) {
        self.color = color
        self.symbol = symbol
    }

    public var body: some View {
        if differentiate, let symbol {
            Image(systemName: symbol)
                .imageScale(.small)
                .foregroundStyle(color)
                .accessibilityHidden(true)
        }
    }
}

/// A short status next to an item: "Conflit", "Chevauchement permis"…
/// Always an icon and a word, never a color alone.
public struct StatusBadge: View {
    public var title: Text
    public var systemImage: String
    public var tint: Color

    @Environment(\.colorSchemeContrast) private var contrast

    /// A title already in the user's language, shown as is.
    public init(_ title: String, systemImage: String, tint: Color = Palette.signal) {
        self.title = Text(verbatim: title)
        self.systemImage = systemImage
        self.tint = tint
    }

    /// A title looked up in `bundle`'s string catalog (the app's by default).
    public init(_ titleKey: LocalizedStringKey, bundle: Bundle?, systemImage: String, tint: Color = Palette.signal) {
        self.title = Text(titleKey, bundle: bundle)
        self.systemImage = systemImage
        self.tint = tint
    }

    public var body: some View {
        Label {
            title
        } icon: {
            Image(systemName: systemImage)
        }
            .font(.caption.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(tint.opacity(contrast == .increased ? 0.06 : 0.12), in: .capsule)
            .overlay {
                if contrast == .increased {
                    Capsule().strokeBorder(tint, lineWidth: 1)
                }
            }
    }
}

/// A lesson in a list: time on the left, details on the right.
public struct LessonRow: View {
    public var lesson: Lesson
    public var color: Color
    public var showsDay: Bool
    /// The course's shape (`Palette.symbol(for:)`), shown with
    /// Differentiate Without Color.
    public var symbol: String?

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .headline) private var barWidth: CGFloat = 4

    public init(lesson: Lesson, color: Color, showsDay: Bool = false, symbol: String? = nil) {
        self.lesson = lesson
        self.color = color
        self.showsDay = showsDay
        self.symbol = symbol
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Capsule()
                .fill(color)
                .frame(width: contrast == .increased ? barWidth * 1.5 : barWidth)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    ColorGlyph(color: color, symbol: symbol)
                    Text(lesson.courseName)
                        .font(.headline)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                }
                Text(verbatim: showsDay ? "\(Week.dayNames[lesson.day]) · \(lesson.timeRange)" : lesson.timeRange)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Palette.secondaryStyle)
                Text(verbatim: "\(lesson.roomName) · \(lesson.teacherName)")
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryStyle)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lesson.spokenDescription(includesDay: showsDay))
    }
}

/// Everything about one lesson, shown when it is selected on the grid.
public struct LessonDetail: View {
    public var lesson: Lesson
    public var color: Color
    public var symbol: String?

    public init(lesson: Lesson, color: Color, symbol: String? = nil) {
        self.lesson = lesson
        self.color = color
        self.symbol = symbol
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                // The code is text: it wears a text color. The course color
                // sits beside it as a mark, with its shape when asked.
                HStack(spacing: 6) {
                    Image(systemName: symbol ?? "circle.fill")
                        .imageScale(.small)
                        .foregroundStyle(color)
                        .accessibilityHidden(true)
                    Text(lesson.placement.courseID)
                        .font(.subheadline.weight(.semibold).monospaced())
                        .foregroundStyle(Palette.secondaryStyle)
                }
                Text(lesson.courseName)
                    .font(.title2.weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text("Séance \(lesson.placement.session) sur \(lesson.sessionCount)", bundle: .module)
                    .font(.subheadline)
                    .foregroundStyle(Palette.secondaryStyle)
            }

            VStack(alignment: .leading, spacing: 10) {
                fact("clock", "\(Week.dayNames[lesson.day]), \(lesson.timeRange)",
                     spoken: "\(Week.dayNames[lesson.day]), \(SpokenTime.range(lesson.startMinute, lesson.endMinute))")
                fact("hourglass", Week.duration(minutes: lesson.length * Week.minutesPerSlot))
                fact("mappin.and.ellipse", lesson.roomName)
                fact("person", lesson.teacherName)
                fact("person.3", groupsText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var groupsText: String {
        if lesson.groups.count > 1 {
            let list = lesson.groups.joined(separator: ", ")
            return String(localized: "Groupes \(list)", bundle: .module)
        }
        let group = lesson.groups.first ?? "—"
        return String(localized: "Groupe \(group)", bundle: .module)
    }

    private func fact(_ symbol: String, _ text: String, spoken: String? = nil) -> some View {
        Label {
            Text(verbatim: text)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(color)
        }
        .font(.body)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken ?? text)
    }
}

#if !os(watchOS)
/// Chooses whose week is shown: everyone, a student, a group, a teacher or a room.
public struct ScopePicker: View {
    @Bindable var store: Store

    public init(store: Store) {
        self.store = store
    }

    public var body: some View {
        let dataset = store.dataset
        Picker(selection: $store.scope) {
            Text("Tout l’établissement", bundle: .module).tag(Scope.everyone)
            if !dataset.students.isEmpty {
                Section {
                    ForEach(dataset.students) { Text(verbatim: $0.name).tag(Scope.student($0.id)) }
                } header: {
                    Text("Élèves", bundle: .module)
                }
            }
            if !dataset.groups.isEmpty {
                Section {
                    ForEach(dataset.groups, id: \.self) { Text("Groupe \($0)", bundle: .module).tag(Scope.group($0)) }
                } header: {
                    Text("Groupes", bundle: .module)
                }
            }
            if !dataset.teachers.isEmpty {
                Section {
                    ForEach(dataset.teachers) { Text(verbatim: $0.name).tag(Scope.teacher($0.id)) }
                } header: {
                    Text("Enseignants", bundle: .module)
                }
            }
            if !dataset.rooms.isEmpty {
                Section {
                    ForEach(dataset.rooms) { Text(verbatim: $0.name).tag(Scope.room($0.id)) }
                } header: {
                    Text("Locaux", bundle: .module)
                }
            }
        } label: {
            Label(store.scope.title(in: dataset), systemImage: "line.3.horizontal.decrease.circle")
        }
    }
}
#endif

/// Shown in place of a schedule when there is nothing to draw yet.
public struct EmptySchedule: View {
    public var hasData: Bool
    public var action: (() -> Void)?

    public init(hasData: Bool, action: (() -> Void)? = nil) {
        self.hasData = hasData
        self.action = action
    }

    public var body: some View {
        ContentUnavailableView {
            Label {
                Text("Aucun horaire", bundle: .module)
            } icon: {
                Image(systemName: "calendar.badge.clock")
            }
        } description: {
            if hasData {
                Text("Lancez la génération pour placer chaque séance de la semaine.", bundle: .module)
            } else {
                Text("Ajoutez des cours, des enseignants et des locaux, ou partez des données d’exemple.", bundle: .module)
            }
        } actions: {
            if let action {
                Button(action: action) {
                    if hasData {
                        Text("Générer l’horaire", bundle: .module)
                    } else {
                        Text("Utiliser les données d’exemple", bundle: .module)
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }
}
