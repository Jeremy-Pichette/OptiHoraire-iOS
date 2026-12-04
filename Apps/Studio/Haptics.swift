import SwiftUI
import OptiKit

/// Haptic feedback where the platform has it. visionOS gained
/// `sensoryFeedback` only in visionOS 26, after this app's minimum.
/// Kept for moments that matter (a choice, a save that failed, the last
/// conflict settled), never on every tap.
enum Haptic {
    case success, warning, error, selection

    #if !os(visionOS)
    var feedback: SensoryFeedback {
        switch self {
        case .success: .success
        case .warning: .warning
        case .error: .error
        case .selection: .selection
        }
    }
    #endif
}

extension View {
    func haptic(_ haptic: Haptic, trigger: some Equatable) -> some View {
        #if os(visionOS)
        self
        #else
        sensoryFeedback(haptic.feedback, trigger: trigger)
        #endif
    }

    /// Plays only when `condition` holds for the change, e.g. when a count
    /// reaches zero rather than every time it moves.
    func haptic<T: Equatable>(_ haptic: Haptic, trigger: T, when condition: @escaping (T, T) -> Bool) -> some View {
        #if os(visionOS)
        self
        #else
        sensoryFeedback(haptic.feedback, trigger: trigger, condition: condition)
        #endif
    }
}

/// Spoken forms for VoiceOver: « de 8 h 30 à 10 h 30 » (« from 8:30 AM to
/// 10:30 AM ») rather than the digits and dash shown on screen.
enum Spoken {
    /// The time of day in the user's locale: « 8 h 30 », « 8:30 AM ».
    static func time(_ minute: Int) -> String {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: .now)
        let date = calendar.date(byAdding: .minute, value: minute, to: day) ?? day
        return date.formatted(date: .omitted, time: .shortened)
    }

    static func range(_ start: Int, _ end: Int) -> String {
        String(localized: "de \(time(start)) à \(time(end))")
    }

    static func day(of event: AgendaEvent) -> String {
        if let date = event.date {
            return date.formatted(.dateTime.weekday(.wide).day().month(.wide))
        }
        // Agenda days start on Monday (0); weekdaySymbols on Sunday.
        let symbols = Calendar.current.weekdaySymbols
        let name = symbols[(event.day + 1) % symbols.count]
        return String(localized: "chaque \(name)")
    }

    /// One sentence for a whole event: title, when, where, and its state.
    static func event(_ event: AgendaEvent, showsDay: Bool = false, isConflicting: Bool = false) -> String {
        var parts = [event.title]
        if showsDay { parts.append(day(of: event)) }
        parts.append(range(event.startMinute, event.endMinute))
        if !event.location.isEmpty { parts.append(event.location) }
        if event.allowsOverlap { parts.append(String(localized: "peut en chevaucher d’autres")) }
        if isConflicting { parts.append(String(localized: "en conflit")) }
        return parts.joined(separator: ", ")
    }

    /// Reads a message aloud with VoiceOver: errors, results of an action.
    static func announce(_ message: String) {
        AccessibilityNotification.Announcement(message).post()
    }
}
