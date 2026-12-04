import SwiftUI
import OptiKit

// « À remettre » in read-only form, for the screens that only look: the
// Apple Watch and the Apple TV. Assignments are entered on iPhone, iPad or
// Mac and arrive here through iCloud; nothing in this file changes them.

extension Library {
    /// What is still to hand in, grouped by due date, late ones first
    /// (« En retard », « Aujourd’hui », « Demain »…). Done ones are left out.
    nonisolated public func pendingAssignmentSections(at now: Date, calendar: Calendar = .current) -> [AssignmentSection] {
        Assignment.sections(pendingAssignments(), at: now, calendar: calendar)
    }
}

extension AssignmentWording {
    /// « 3 travaux », « un travail ».
    nonisolated public static func count(_ count: Int) -> String {
        count == 1 ? "un travail" : "\(count)\u{00A0}travaux"
    }

    /// The due date in a sentence: « à remettre demain à 23 h 59 », or
    /// « demain à 13 h 15 » for an exam, which is sat rather than handed in.
    nonisolated public static func spokenDue(_ assignment: Assignment, now: Date, calendar: Calendar = .current) -> String {
        let when = "\(day(assignment.due, relativeTo: now, calendar: calendar)) à \(time(assignment.due, calendar: calendar))"
        return assignment.kind == .exam ? when : "à remettre \(when)"
    }
}

/// One assignment on a single compact row, read-only: the kind's shape, the
/// title, the kind and due date, the course, and « En retard » as an icon
/// and a word. VoiceOver reads it as one sentence, with the hours in words.
public struct PendingAssignmentRow: View {
    public var assignment: Assignment
    public var course: AssignmentCourse?
    public var palette: Palette
    public var now: Date

    @Environment(\.dynamicTypeSize) private var typeSize

    public init(assignment: Assignment, course: AssignmentCourse?, palette: Palette, now: Date) {
        self.assignment = assignment
        self.course = course
        self.palette = palette
        self.now = now
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            // The kind as a shape, so the list never relies on color.
            Image(systemName: assignment.kind.systemImage)
                .foregroundStyle(Palette.secondaryStyle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(assignment.title)
                    .font(.headline)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
                    .fixedSize(horizontal: false, vertical: true)
                Text(caption)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Palette.secondaryStyle)
                    .fixedSize(horizontal: false, vertical: true)
                if let course {
                    CourseBadge(name: course.name, color: palette.color(for: course.tint), symbol: palette.symbol(for: course.tint))
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryStyle)
                }
                if assignment.isOverdue(at: now) {
                    StatusBadge("En retard", systemImage: "exclamationmark.circle")
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AssignmentWording.spoken(assignment, course: course?.name, now: now))
    }

    /// « Examen · Demain, 13 h 15 · 25 % ».
    private var caption: String {
        var parts = [assignment.kind.label, AssignmentWording.due(assignment.due, relativeTo: now)]
        if let weight = assignment.weight { parts.append(AssignmentWording.weight(weight)) }
        return parts.joined(separator: " · ")
    }
}

/// Everything about one assignment, read-only: for the watch's detail page
/// and the Apple TV's sheet. Each fact is one VoiceOver element.
public struct AssignmentFacts: View {
    public var assignment: Assignment
    public var course: AssignmentCourse?
    public var palette: Palette
    public var now: Date

    public init(assignment: Assignment, course: AssignmentCourse?, palette: Palette, now: Date) {
        self.assignment = assignment
        self.course = course
        self.palette = palette
        self.now = now
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(assignment.title)
                .font(.title3.bold())
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if assignment.isOverdue(at: now) {
                StatusBadge("En retard", systemImage: "exclamationmark.circle")
            } else if assignment.isDone {
                StatusBadge("Fait", systemImage: "checkmark.circle", tint: Palette.secondaryText)
            }
            fact(assignment.kind.systemImage, assignment.kind.label, spoken: assignment.kind.label)
            if let course {
                CourseBadge(name: course.name, color: palette.color(for: course.tint), symbol: palette.symbol(for: course.tint))
                    .font(.body)
            }
            let due = AssignmentWording.due(assignment.due, relativeTo: now)
            let spokenDue = AssignmentWording.spokenDue(assignment, now: now)
            fact("clock", due, spoken: "\(spokenDue.prefix(1).uppercased())\(spokenDue.dropFirst())")
            if let weight = assignment.weight {
                let text = AssignmentWording.weight(weight)
                fact("percent", "\(text) de la note", spoken: "\(text) de la note")
            }
            if !assignment.notes.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Notes")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Text(assignment.notes)
                        .font(.body)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func fact(_ symbol: String, _ text: String, spoken: String) -> some View {
        Label {
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(Palette.secondaryStyle)
        }
        .font(.body)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }
}
