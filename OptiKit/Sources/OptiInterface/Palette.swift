import SwiftUI
import OptiKit

/// Each subject keeps the same color everywhere: sections of the same course
/// (FRA-0001, FRA-0002) share it, so a week reads at a glance.
public struct Palette {
    private static let hues: [Color] = [
        .blue, .orange, .green, .pink, .purple, .teal, .indigo, .red, .mint, .brown, .cyan, .yellow,
    ]

    private let indexByName: [String: Int]

    public init(_ dataset: Dataset) {
        var map: [String: Int] = [:]
        for course in dataset.courses where map[course.name] == nil {
            map[course.name] = map.count
        }
        indexByName = map
    }

    public func color(for courseName: String) -> Color {
        Self.hues[(indexByName[courseName] ?? 0) % Self.hues.count]
    }
}
