import SwiftUI

/// Seeks back to the start without leaving the player, as the info tab of the tvOS system player does.
struct PlayerRestartButton: View {
    /// Close to the start, the timeline already gets there in one move.
    static let minimumPosition: Double = 30

    static func isAvailable(at position: Double) -> Bool {
        position >= minimumPosition
    }

    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("common.actions.playFromStart", systemImage: "arrow.counterclockwise")
        }
        .actionButtonStyle(.secondary)
    }
}
