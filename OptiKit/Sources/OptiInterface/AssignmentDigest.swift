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
    /// « 3 travaux », « 1 travail » (plural variations in the catalog).
    nonisolated public static func count(_ count: Int) -> String {
        String(localized: "\(count)\u{00A0}travaux", bundle: OptiKitResources.bundle,
               comment: "Nombre de travaux (devoirs, examens…)")
    }

    /// The due date in a sentence: « à remettre demain à 23 h 59 », or
    /// « demain à 13 h 15 » for an exam, which is sat rather than handed in.
    nonisolated public static func spokenDue(_ assignment: Assignment, now: Date, calendar: Calendar = .current) -> String {
        let when = dayAndTime(assignment.due, relativeTo: now, calendar: calendar)
        return assignment.kind == .exam ? when : handIn(when, locale: calendar.locale ?? .current)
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
                Text(verbatim: assignment.title)
                    .font(.headline)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: caption)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Palette.secondaryStyle)
                    .fixedSize(horizontal: false, vertical: true)
                if let course {
                    CourseBadge(name: course.name, color: palette.color(for: course.tint), symbol: palette.symbol(for: course.tint))
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryStyle)
                }
                if assignment.isOverdue(at: now) {
                    StatusBadge("En retard", bundle: .module, systemImage: "exclamationmark.circle")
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
            Text(verbatim: assignment.title)
                .font(.title3.bold())
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if assignment.isOverdue(at: now) {
                StatusBadge("En retard", bundle: .module, systemImage: "exclamationmark.circle")
            } else if assignment.isDone {
                StatusBadge("Fait", bundle: .module, systemImage: "checkmark.circle", tint: Palette.secondaryText)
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
                let ofGrade = AssignmentWording.ofGrade(text)
                fact("percent", ofGrade, spoken: ofGrade)
            }
            if !assignment.notes.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Notes", bundle: .module, comment: "En-tête : notes libres d’un travail")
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
            Text(verbatim: text)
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
