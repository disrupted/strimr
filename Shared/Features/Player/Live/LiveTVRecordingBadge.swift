import SwiftUI

/// "● REC" beside the live badge while the program on screen is being recorded.
struct LiveTVRecordingBadge: View {
    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(.recordingIndicator)
                .frame(width: 8, height: 8)
            Text("livetv.player.rec")
                .textCase(.uppercase)
        }
        .playerBadgeStyle()
        .accessibilityLabel(Text("livetv.recording.status.recording"))
    }
}
