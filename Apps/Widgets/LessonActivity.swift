#if os(iOS) && canImport(ActivityKit)
import ActivityKit
import SwiftUI
import WidgetKit
import OptiInterface

/// The Live Activity drawn by the widget extension: Lock Screen (also
/// StandBy, which scales it up), Dynamic Island (compact, minimal,
/// expanded) and the Apple Watch Smart Stack (`.small`). The app starts and
/// updates it (Apps/Studio/LiveActivity); see LessonActivityAttributes.
struct LessonActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LessonActivityAttributes.self) { context in
            LessonActivityView(phase: LessonActivityPhase(context: context))
        } dynamicIsland: { context in
            let phase = LessonActivityPhase(context: context)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    LessonIslandLeading(phase: phase)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    LessonIslandTrailing(phase: phase)
                }
                DynamicIslandExpandedRegion(.center) {
                    LessonIslandCenter(phase: phase)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    LessonIslandBottom(phase: phase)
                }
            } compactLeading: {
                LessonCompactLeading(phase: phase)
            } compactTrailing: {
                LessonCompactTrailing(phase: phase)
            } minimal: {
                LessonMinimal(phase: phase)
            }
            .widgetURL(phase.url)
            .keylineTint(phase.item.map { Palette.color(slot: $0.colorSlot) })
        }
        // Apple Watch Smart Stack (watchOS 11) and CarPlay: the small layout.
        .supplementalActivityFamilies([.small])
    }
}

// MARK: - What to show

/// What the activity shows at this moment. Without a server, the state is
/// only rewritten when the app is in the foreground; `isStale` (reached at
/// `staleDate`) moves the views on to the next item in between.
struct LessonActivityPhase {
    typealias Item = LessonActivityAttributes.Item

    enum Kind {
        /// On now: count down to its end.
        case now
        /// Starts soon: count down to its start.
        case upcoming
        /// After an item that is over; it may have started (the bar fills
        /// once it has), so only its times are shown.
        case next
    }

    let item: Item?
    let kind: Kind
    /// What follows `item`, while it is on.
    let following: Item?
    let updatedAt: Date

    init(context: ActivityViewContext<LessonActivityAttributes>) {
        self.init(state: context.state, isStale: context.isStale)
    }

    init(state: LessonActivityAttributes.ContentState, isStale: Bool) {
        updatedAt = state.updatedAt
        if let current = state.current {
            if isStale {
                // The current item is over (staleDate is its end).
                item = state.next
                kind = .next
                following = nil
            } else {
                item = current
                kind = .now
                following = state.next
            }
        } else {
            item = state.next
            // Stale here means the next item has started (staleDate is its start).
            kind = isStale ? .now : .upcoming
            following = nil
        }
    }

    var url: URL {
        NextLessonEntry.url(for: item?.start ?? updatedAt)
    }

    var statusWord: String {
        switch kind {
        case .now: String(localized: "En cours", comment: "État : se déroule maintenant")
        case .upcoming: String(localized: "À venir", comment: "État : commence bientôt")
        case .next: String(localized: "Ensuite", comment: "État : ce qui suit")
        }
    }

    var statusSymbol: String {
        switch kind {
        case .now: "circle.fill"
        case .upcoming: "clock"
        case .next: "arrow.forward"
        }
    }

    /// « Fin à 10 h 30 », « Début à 8 h 30 ».
    func timeCaption(_ item: Item) -> String {
        switch kind {
        case .now: String(localized: "Fin à \(Self.time(item.end))", comment: "Activité en direct : heure de fin")
        case .upcoming: String(localized: "Début à \(Self.time(item.start))", comment: "Activité en direct : heure de début")
        case .next: "\(Self.time(item.start))–\(Self.time(item.end))"
        }
    }

    /// « Ensuite · 10 h 45 · Littérature · A-110 ».
    func followingLine(_ item: Item) -> String {
        let start = Self.time(item.start)
        if item.place.isEmpty {
            return String(localized: "Ensuite · \(start) · \(item.title)",
                          comment: "Activité en direct : ce qui suit (heure, titre)")
        }
        return String(localized: "Ensuite · \(start) · \(item.title) · \(item.place)",
                      comment: "Activité en direct : ce qui suit (heure, titre, lieu)")
    }

    /// « Ensuite : Littérature, local A-110, à 10 h 45 », for VoiceOver.
    static func spokenFollowing(_ item: Item) -> String {
        String(localized: "Ensuite\u{00A0}: \(item.title)\(spokenPlace(item)), à \(time(item.start))",
               comment: "VoiceOver : ce qui suit (titre, lieu précédé d’une virgule ou rien, heure)")
    }

    /// What VoiceOver reads, hours in full: « En cours : Chimie, local
    /// C-305, se termine à 10 h 30. Ensuite : … »
    var spokenSummary: String {
        guard let item else {
            return String(localized: "Journée terminée\u{00A0}: rien d’autre aujourd’hui.",
                          comment: "VoiceOver, Activité en direct : plus rien aujourd’hui")
        }
        let place = Self.spokenPlace(item)
        let start = Self.time(item.start)
        let end = Self.time(item.end)
        var text: String
        switch kind {
        case .now:
            text = String(localized: "En cours\u{00A0}: \(item.title)\(place), se termine à \(end)",
                          comment: "VoiceOver : en cours (titre, lieu précédé d’une virgule ou rien, heure de fin)")
        case .upcoming:
            text = String(localized: "À venir\u{00A0}: \(item.title)\(place), de \(start) à \(end)",
                          comment: "VoiceOver : à venir (titre, lieu précédé d’une virgule ou rien, début, fin)")
        case .next:
            text = String(localized: "Ensuite\u{00A0}: \(item.title)\(place), de \(start) à \(end)",
                          comment: "VoiceOver : ce qui suit (titre, lieu précédé d’une virgule ou rien, début, fin)")
        }
        if let following {
            text += ". " + Self.spokenFollowing(following)
        }
        return text + "."
    }

    var spokenTime: String {
        guard let item else { return "" }
        switch kind {
        case .now:
            return String(localized: "Se termine à \(Self.time(item.end))", comment: "VoiceOver : heure de fin")
        case .upcoming:
            return String(localized: "Commence à \(Self.time(item.start))", comment: "VoiceOver : heure de début")
        case .next:
            return String(localized: "De \(Self.time(item.start)) à \(Self.time(item.end))",
                          comment: "VoiceOver : plage horaire (début, fin)")
        }
    }

    static func spokenPlace(_ item: Item) -> String {
        guard !item.place.isEmpty else { return "" }
        return item.isCourse
            ? String(localized: ", local \(item.place)", comment: "VoiceOver : le local d’un cours, ajouté après son titre")
            : ", \(item.place)"
    }

    static var dayOverWord: String {
        String(localized: "Journée terminée", comment: "Activité en direct : plus rien aujourd’hui")
    }

    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }
}

// MARK: - Pieces

/// The course's shape in its colour: colour and shape together, so the
/// course reads without colour too (Differentiate Without Color).
private struct LessonMark: View {
    let item: LessonActivityPhase.Item
    var font: Font = .body
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        Image(systemName: Palette.symbol(slot: item.colorSlot))
            .font(font)
            .foregroundStyle(lessonFill(item, renderingMode))
            .accessibilityHidden(true)
    }
}

/// Course colours in full colour; a plain shape the system tints in tinted
/// or accented rendering.
private func lessonFill(_ item: LessonActivityPhase.Item, _ mode: WidgetRenderingMode) -> AnyShapeStyle {
    mode == .fullColor ? AnyShapeStyle(Palette.color(slot: item.colorSlot)) : AnyShapeStyle(.primary)
}

/// « ● EN COURS »: a word and a shape carry the state.
private struct LessonStatus: View {
    let phase: LessonActivityPhase
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: phase.statusSymbol)
                .font(.system(size: phase.kind == .now ? 7 : 10, weight: .bold))
                .foregroundStyle(phase.kind == .now && renderingMode == .fullColor
                    ? AnyShapeStyle(Palette.signal) : AnyShapeStyle(.secondary))
            Text(phase.statusWord)
                .font(.caption2.weight(.bold))
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(phase.statusWord)
    }
}

/// The system timer: to the end of what is on, to the start of what is
/// coming; the start time for an item after one that is over.
private struct LessonTimer: View {
    let phase: LessonActivityPhase
    let item: LessonActivityPhase.Item

    var body: some View {
        switch phase.kind {
        case .now:
            Text(timerInterval: item.start...max(item.start, item.end), countsDown: true)
        case .upcoming:
            Text(timerInterval: min(phase.updatedAt, item.start)...item.start, countsDown: true)
        case .next:
            Text(LessonActivityPhase.time(item.start))
        }
    }
}

/// Fills as the item goes by; empty until it starts. The system keeps it live.
private struct LessonProgress: View {
    let item: LessonActivityPhase.Item
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        ProgressView(timerInterval: item.start...max(item.start, item.end), countsDown: false) {
            EmptyView()
        } currentValueLabel: {
            EmptyView()
        }
        .progressViewStyle(.linear)
        .tint(renderingMode == .fullColor ? Palette.color(slot: item.colorSlot) : Color.primary)
        .accessibilityHidden(true)
    }
}

// MARK: - Lock Screen, StandBy, Smart Stack

struct LessonActivityView: View {
    let phase: LessonActivityPhase
    @Environment(\.activityFamily) private var family

    var body: some View {
        Group {
            if let item = phase.item {
                switch family {
                case .small:
                    small(item)
                default:
                    medium(item)
                }
            } else {
                finished
            }
        }
        .widgetURL(phase.url)
        // One element, read in full sentences.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(phase.spokenSummary)
    }

    private func medium(_ item: LessonActivityPhase.Item) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                LessonMark(item: item, font: .title2)
                VStack(alignment: .leading, spacing: 2) {
                    LessonStatus(phase: phase)
                    Text(item.title)
                        .font(.headline)
                        .lineLimit(2)
                        .privacySensitive(!item.isCourse)
                    if !item.place.isEmpty {
                        Text(item.place)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .privacySensitive(!item.isCourse)
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    LessonTimer(phase: phase, item: item)
                        .font(.title2.weight(.semibold).monospacedDigit())
                        .multilineTextAlignment(.trailing)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: 110, alignment: .trailing)
                    Text(phase.timeCaption(item))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            if phase.kind != .upcoming {
                LessonProgress(item: item)
            }
            if let following = phase.following {
                Text(phase.followingLine(following))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .privacySensitive(!following.isCourse)
            }
        }
        .padding(16)
    }

    /// Apple Watch Smart Stack, CarPlay: the essentials, on four lines.
    private func small(_ item: LessonActivityPhase.Item) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                LessonMark(item: item, font: .caption)
                LessonStatus(phase: phase)
            }
            Text(item.title)
                .font(.headline)
                .lineLimit(1)
                .privacySensitive(!item.isCourse)
            HStack(spacing: 6) {
                LessonTimer(phase: phase, item: item)
                    .font(.body.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                    .frame(maxWidth: 80, alignment: .leading)
                Spacer(minLength: 0)
                if !item.place.isEmpty {
                    Text(item.place)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .privacySensitive(!item.isCourse)
                }
            }
            if phase.kind != .upcoming {
                LessonProgress(item: item)
            }
        }
        .padding(8)
    }

    private var finished: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle")
                .font(.title3)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("Journée terminée")
                    .font(.headline)
                Text("Rien d’autre aujourd’hui.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }
}

// MARK: - Dynamic Island (always on black)

private struct LessonIslandLeading: View {
    let phase: LessonActivityPhase

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let item = phase.item {
                LessonMark(item: item, font: .title3)
            }
            LessonStatus(phase: phase)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 4)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(phase.item == nil ? LessonActivityPhase.dayOverWord : phase.statusWord)
    }
}

private struct LessonIslandTrailing: View {
    let phase: LessonActivityPhase

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            if let item = phase.item {
                LessonTimer(phase: phase, item: item)
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Palette.color(slot: item.colorSlot))
                    .multilineTextAlignment(.trailing)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: 90, alignment: .trailing)
                Text(phase.timeCaption(item))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.trailing, 4)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(phase.spokenTime)
    }
}

private struct LessonIslandCenter: View {
    let phase: LessonActivityPhase

    var body: some View {
        VStack(spacing: 2) {
            if let item = phase.item {
                Text(item.title)
                    .font(.headline)
                    .lineLimit(1)
                    .privacySensitive(!item.isCourse)
                if !item.place.isEmpty {
                    Text(item.place)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .privacySensitive(!item.isCourse)
                }
            } else {
                Text("Journée terminée")
                    .font(.headline)
            }
        }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(phase.item.map { "\($0.title)\(LessonActivityPhase.spokenPlace($0))" } ?? LessonActivityPhase.dayOverWord)
    }
}

private struct LessonIslandBottom: View {
    let phase: LessonActivityPhase

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let item = phase.item, phase.kind != .upcoming {
                LessonProgress(item: item)
            }
            if let following = phase.following {
                Text(phase.followingLine(following))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .privacySensitive(!following.isCourse)
                    .accessibilityLabel(LessonActivityPhase.spokenFollowing(following))
            }
        }
        .padding(.horizontal, 4)
        .environment(\.colorScheme, .dark)
    }
}

private struct LessonCompactLeading: View {
    let phase: LessonActivityPhase

    var body: some View {
        Group {
            if let item = phase.item {
                LessonMark(item: item)
            } else {
                Image(systemName: "checkmark.circle")
            }
        }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(phase.item.map {
            String(localized: "\(phase.statusWord)\u{00A0}: \($0.title)", comment: "VoiceOver : état, puis titre")
        } ?? LessonActivityPhase.dayOverWord)
    }
}

private struct LessonCompactTrailing: View {
    let phase: LessonActivityPhase

    var body: some View {
        Group {
            if let item = phase.item {
                LessonTimer(phase: phase, item: item)
                    .font(.body.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Palette.color(slot: item.colorSlot))
                    .multilineTextAlignment(.trailing)
                    .lineLimit(1)
                    .frame(maxWidth: 56, alignment: .trailing)
            }
        }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(phase.spokenTime)
    }
}

private struct LessonMinimal: View {
    let phase: LessonActivityPhase

    var body: some View {
        Group {
            if let item = phase.item, phase.kind == .now {
                ProgressView(timerInterval: item.start...max(item.start, item.end), countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    LessonMark(item: item, font: .caption2)
                }
                .progressViewStyle(.circular)
                .tint(Palette.color(slot: item.colorSlot))
            } else if let item = phase.item {
                LessonMark(item: item)
            } else {
                Image(systemName: "checkmark.circle")
            }
        }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(phase.item.map { "\($0.title), \(phase.spokenTime)" } ?? LessonActivityPhase.dayOverWord)
    }
}
#endif
