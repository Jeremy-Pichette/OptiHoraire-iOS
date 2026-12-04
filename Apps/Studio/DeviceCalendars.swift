import Foundation
import OptiKit
#if canImport(EventKit)
import EventKit
#endif

/// Reads the calendars already on the device (iCloud, Google, Exchange,
/// school subscriptions…). Everything EventKit touches stays inside these
/// functions; only plain values come out.
nonisolated enum DeviceCalendars {
    struct Source: Identifiable, Hashable, Sendable {
        var id: String
        var title: String
        var account: String
    }

    enum AccessError: LocalizedError {
        case denied
        case unavailable

        var errorDescription: String? {
            switch self {
            case .denied: String(localized: "OptiHoraire n’a pas accès à Calendrier. Autorisez-le dans les Réglages de l’appareil.")
            case .unavailable: String(localized: "Calendrier n’est pas offert sur cet appareil.")
            }
        }
    }

    /// How far ahead to look. Long enough to spot a weekly class, short
    /// enough to skip next term.
    static let weeksAhead = 10

    static var isAvailable: Bool {
        #if canImport(EventKit)
        true
        #else
        false
        #endif
    }

    @concurrent
    static func sources() async throws -> [Source] {
        #if canImport(EventKit)
        let store = EKEventStore()
        guard try await store.requestFullAccessToEvents() else { throw AccessError.denied }
        return store.calendars(for: .event)
            .map { Source(id: $0.calendarIdentifier, title: $0.title, account: $0.source.title) }
            .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
        #else
        throw AccessError.unavailable
        #endif
    }

    /// The chosen calendars' events over the coming weeks, with classes that
    /// repeat every week folded into weekly events.
    @concurrent
    static func events(in ids: Set<String>, calendarName: String, colorIndex: Int) async throws -> [AgendaEvent] {
        #if canImport(EventKit)
        let store = EKEventStore()
        guard try await store.requestFullAccessToEvents() else { throw AccessError.denied }
        let calendar = Calendar.current
        let chosen = store.calendars(for: .event).filter { ids.contains($0.calendarIdentifier) }
        guard !chosen.isEmpty else { return [] }
        let start = Agenda.monday(of: .now, calendar: calendar)
        let end = calendar.date(byAdding: .weekOfYear, value: weeksAhead, to: start) ?? start
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: chosen)

        let events = store.events(matching: predicate).compactMap { item -> AgendaEvent? in
            guard !item.isAllDay, let begin = item.startDate, let finish = item.endDate, finish > begin else { return nil }
            let startMinute = Agenda.minuteOfDay(begin, calendar: calendar)
            let endMinute = calendar.isDate(begin, inSameDayAs: finish) ? Agenda.minuteOfDay(finish, calendar: calendar) : 24 * 60
            guard endMinute > startMinute else { return nil }
            let title = item.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return AgendaEvent(
                title: title.isEmpty ? String(localized: "Sans titre") : title,
                location: item.location ?? "",
                notes: item.notes ?? "",
                day: Agenda.dayIndex(of: begin, calendar: calendar),
                startMinute: startMinute,
                endMinute: endMinute,
                date: calendar.startOfDay(for: begin),
                calendar: calendarName,
                colorIndex: colorIndex,
                allowsOverlap: item.availability == .free)
        }
        return ICalendar.collapseRepeats(events.sorted { ($0.date ?? .distantPast, $0.startMinute) < ($1.date ?? .distantPast, $1.startMinute) })
        #else
        throw AccessError.unavailable
        #endif
    }
}
