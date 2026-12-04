#if os(iOS) && canImport(ActivityKit)
import ActivityKit
import Foundation

/// The Live Activity shown while classes are on: what is on now, then what
/// follows. Shared by the app, which starts and updates it, and the widget
/// extension, which draws it (Lock Screen, Dynamic Island, StandBy, the
/// Apple Watch Smart Stack).
///
/// There is no server: the app updates the activity whenever it is in the
/// foreground. The views stay right in between on their own: the timers are
/// system timers (`Text(timerInterval:)`, `ProgressView(timerInterval:)`),
/// and `staleDate` tells the views when the current item is over.
///
/// Values only (strings, dates, a palette slot), well under the 4 KB limit.
nonisolated struct LessonActivityAttributes: ActivityAttributes, Sendable {
    nonisolated struct ContentState: Codable, Hashable, Sendable {
        /// What is on now, if anything.
        var current: Item?
        /// What follows today, if anything.
        var next: Item?
        /// When the app last wrote this state: the start of the countdown
        /// to an item that has not begun.
        var updatedAt: Date

        /// Same items, whenever it was written: no need to update.
        func showsSameItems(as other: ContentState) -> Bool {
            current == other.current && next == other.next
        }
    }

    /// One class or agenda event.
    nonisolated struct Item: Codable, Hashable, Sendable {
        var title: String
        var place: String
        var start: Date
        var end: Date
        /// The `Palette` slot: picks both the colour and the shape.
        var colorSlot: Int
        /// A generated class (its place is a room) rather than a personal
        /// agenda event (hidden on a locked device when the user asks).
        var isCourse: Bool
    }
}
#endif
