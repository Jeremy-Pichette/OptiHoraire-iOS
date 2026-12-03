import SwiftUI

/// Haptic feedback where the platform has it. visionOS gained
/// `sensoryFeedback` only in visionOS 26, after this app's minimum.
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
}
