import SwiftUI
import OptiKit

// Pieces shared by the « Devoirs et examens » list and the « À remettre »
// widget.

/// Due dates as they are shown and read: « Demain, 23 h 59 », « à remettre
/// demain à 23 h 59 ». The hours use the French form with non-breaking
/// spaces, which VoiceOver reads as words.
public nonisolated enum AssignmentWording {
    /// « aujourd’hui », « demain », « hier » or « jeudi 12 décembre ».
    public static func day(_ date: Date, relativeTo now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "aujourd’hui" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(date, inSameDayAs: tomorrow) {
            return "demain"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "hier"
        }
        return date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    /// « 23 h 59 ».
    public static func time(_ date: Date, calendar: Calendar = .current) -> String {
        SpokenTime.clock(Agenda.minuteOfDay(date, calendar: calendar))
    }

    /// « Demain, 23 h 59 ».
    public static func due(_ date: Date, relativeTo now: Date, calendar: Calendar = .current) -> String {
        let word = day(date, relativeTo: now, calendar: calendar)
        return "\(word.prefix(1).uppercased())\(word.dropFirst()), \(time(date, calendar: calendar))"
    }

    /// « 15 % », « 7,5 % ».
    public static func weight(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(0...1))))\u{00A0}%"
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
        var parts = [assignment.title, assignment.kind.label.lowercased()]
        if let course, !course.isEmpty { parts.append(course) }
        let when = "\(day(assignment.due, relativeTo: now, calendar: calendar)) à \(time(assignment.due, calendar: calendar))"
        parts.append(assignment.kind == .exam ? when : "à remettre \(when)")
        if assignment.isDone {
            parts.append("fait")
        } else if assignment.isOverdue(at: now) {
            parts.append("en retard")
        }
        if let weight = assignment.weight {
            parts.append("\(Self.weight(weight)) de la note")
        }
        return parts.joined(separator: ", ")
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
            Text(name)
                .lineLimit(2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
    }
}
