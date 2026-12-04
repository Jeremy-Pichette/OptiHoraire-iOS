import SwiftUI
import OptiKit

// Pieces shared by the « Devoirs et examens » list and the « À remettre »
// widget.

/// Due dates as they are shown and read: « Demain, 23 h 59 », « à remettre
/// demain à 23 h 59 » in French; « Tomorrow, 11:59 PM », « due tomorrow at
/// 11:59 PM » in English. The calendar's locale picks the time format.
///
/// The sentences live in OptiKit's catalog (`OptiKitResources.bundle`):
/// these helpers run in widgets' timeline providers, off the main actor.
public nonisolated enum AssignmentWording {
    /// « aujourd’hui », « demain », « hier » or « jeudi 12 décembre ».
    public static func day(_ date: Date, relativeTo now: Date, calendar: Calendar = .current) -> String {
        let locale = calendar.locale ?? .current
        if calendar.isDate(date, inSameDayAs: now) {
            return String(localized: "aujourd’hui", bundle: OptiKitResources.bundle, locale: locale,
                          comment: "Échéance d’un travail, en milieu de phrase")
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(date, inSameDayAs: tomorrow) {
            return String(localized: "demain", bundle: OptiKitResources.bundle, locale: locale,
                          comment: "Échéance d’un travail, en milieu de phrase")
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return String(localized: "hier", bundle: OptiKitResources.bundle, locale: locale,
                          comment: "Échéance d’un travail, en milieu de phrase")
        }
        var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .weekday(.wide).day().month(.wide)
        style.capitalizationContext = .middleOfSentence
        return date.formatted(style)
    }

    /// « 23 h 59 », « 11:59 PM ».
    public static func time(_ date: Date, calendar: Calendar = .current) -> String {
        SpokenTime.clock(Agenda.minuteOfDay(date, calendar: calendar), locale: calendar.locale ?? .current)
    }

    /// « Demain, 23 h 59 ».
    public static func due(_ date: Date, relativeTo now: Date, calendar: Calendar = .current) -> String {
        let word = day(date, relativeTo: now, calendar: calendar)
        let locale = calendar.locale ?? .current
        return "\(word.prefix(1).uppercased(with: locale))\(word.dropFirst()), \(time(date, calendar: calendar))"
    }

    /// « 15 % », « 7,5 % » in French; « 15% » in English.
    public static func weight(_ value: Double, locale: Locale = .current) -> String {
        (value / 100).formatted(.percent.precision(.fractionLength(0...1)).locale(locale))
    }

    /// « demain à 23 h 59 »: the day, then the time.
    static func dayAndTime(_ date: Date, relativeTo now: Date, calendar: Calendar) -> String {
        let day = day(date, relativeTo: now, calendar: calendar)
        let time = time(date, calendar: calendar)
        return String(localized: "\(day) à \(time)", bundle: OptiKitResources.bundle, locale: calendar.locale ?? .current,
                      comment: "Échéance : jour (aujourd’hui, demain, jeudi 12 décembre…) à une heure")
    }

    /// « à remettre demain à 23 h 59 ».
    static func handIn(_ when: String, locale: Locale) -> String {
        String(localized: "à remettre \(when)", bundle: OptiKitResources.bundle, locale: locale,
               comment: "Échéance d’un devoir, en milieu de phrase; %@ est « demain à 23 h 59 »")
    }

    /// Everything VoiceOver needs about an assignment, in reading order:
    /// « Rapport de labo, projet, Chimie, à remettre demain à 23 h 59, en
    /// retard, 15 % de la note ».
    public static func spoken(
        _ assignment: Assignment,
        course: String?,
        now: Date,
        calendar: Calendar = .current
    ) -> String {
        let locale = calendar.locale ?? .current
        var parts = [assignment.title, assignment.kind.label.lowercased(with: locale)]
        if let course, !course.isEmpty { parts.append(course) }
        let when = dayAndTime(assignment.due, relativeTo: now, calendar: calendar)
        parts.append(assignment.kind == .exam ? when : handIn(when, locale: locale))
        if assignment.isDone {
            parts.append(String(localized: "fait", bundle: OptiKitResources.bundle, locale: locale,
                                comment: "État d’un travail lu par VoiceOver"))
        } else if assignment.isOverdue(at: now) {
            parts.append(String(localized: "en retard", bundle: OptiKitResources.bundle, locale: locale,
                                comment: "État d’un travail lu par VoiceOver"))
        }
        if let weight = assignment.weight {
            parts.append(ofGrade(Self.weight(weight, locale: locale), locale: locale))
        }
        return parts.joined(separator: ", ")
    }

    /// « 15 % de la note ».
    public static func ofGrade(_ weight: String, locale: Locale = .current) -> String {
        String(localized: "\(weight) de la note", bundle: OptiKitResources.bundle, locale: locale,
               comment: "Pondération d’un travail; %@ est un pourcentage")
    }
}

/// The course an assignment belongs to: its color as a dot, or its shape
/// when Differentiate Without Color is on, then its name. The name is
/// always there, so color is never the only cue.
public struct CourseBadge: View {
    public var name: String
    public var color: Color
    public var symbol: String

    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate
    @ScaledMetric(relativeTo: .caption) private var dotSize: CGFloat = 8

    public init(name: String, color: Color, symbol: String) {
        self.name = name
        self.color = color
        self.symbol = symbol
    }

    public var body: some View {
        HStack(spacing: 5) {
            if differentiate {
                Image(systemName: symbol)
                    .imageScale(.small)
                    .foregroundStyle(color)
            } else {
                Circle()
                    .fill(color)
                    .frame(width: dotSize, height: dotSize)
            }
            Text(verbatim: name)
                .lineLimit(2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
    }
}
