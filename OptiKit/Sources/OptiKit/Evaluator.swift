import Foundation

/// Scores a schedule; lower is better.
///
/// Gaps are idle slots between two classes on the same day, counted for every
/// teacher, every group and every student. Imbalance measures how far each
/// day's load is from the weekly average, per group and overall.
public enum Evaluator {
    public static func evaluate(_ placements: [Placement], in dataset: Dataset, priority: Priority) -> Evaluation {
        let courseIndex = Dictionary(uniqueKeysWithValues: dataset.courses.enumerated().map { ($1.id, $0) })
        var teachers: [String: WeekMask] = [:]
        var groups: [String: WeekMask] = [:]
        var courses = Array(repeating: WeekMask.empty, count: dataset.courses.count)

        for placement in placements {
            guard let c = courseIndex[placement.courseID] else { continue }
            let course = dataset.courses[c]
            guard course.sessions.indices.contains(placement.session - 1) else { continue }
            let length = course.sessions[placement.session - 1].slots
            guard length > 0, placement.start + length <= Week.slotsPerDay else { continue }
            let span = WeekMask.span(day: placement.day, start: placement.start, length: length)
            teachers[course.teacherID, default: .empty].formUnion(span)
            for group in Set(course.groups) {
                groups[group, default: .empty].formUnion(span)
            }
            courses[c].formUnion(span)
        }

        var profileCounts: [[Int]: Int] = [:]
        for student in dataset.students {
            let taken = Set(student.enrollments.compactMap { courseIndex[$0.courseID] }).sorted()
            if !taken.isEmpty { profileCounts[taken, default: 0] += 1 }
        }

        return evaluate(
            teachers: Array(teachers.values),
            groups: Array(groups.values),
            courses: courses,
            profiles: profileCounts.map { (courses: $0.key, students: $0.value) },
            priority: priority)
    }

    static func evaluate(
        teachers: [WeekMask],
        groups: [WeekMask],
        courses: [WeekMask],
        profiles: [(courses: [Int], students: Int)],
        priority: Priority
    ) -> Evaluation {
        var gaps = teachers.reduce(0) { $0 + $1.gaps } + groups.reduce(0) { $0 + $1.gaps }
        for profile in profiles {
            let week = profile.courses.reduce(WeekMask.empty) { $0.union(courses[$1]) }
            gaps += profile.students * week.gaps
        }

        let weeklyImbalance = groups.filter { !$0.isEmpty }.reduce(0) { $0 + imbalance(of: $1.load) }

        var dailyLoad = Array(repeating: 0, count: Week.dayCount)
        for course in courses {
            for (day, load) in course.load.enumerated() {
                dailyLoad[day] += load
            }
        }
        let dailyImbalance = imbalance(of: dailyLoad)

        let weights = priority.weights
        return Evaluation(
            gaps: gaps,
            weeklyImbalance: weeklyImbalance,
            dailyImbalance: dailyImbalance,
            score: gaps * weights.gaps + (weeklyImbalance + dailyImbalance) * weights.spread,
            priority: priority)
    }

    /// Distance of each day from the mean, scaled by the number of days so it
    /// stays an integer.
    private static func imbalance(of load: [Int]) -> Int {
        let total = load.reduce(0, +)
        return load.reduce(0) { $0 + abs($1 * load.count - total) }
    }
}
