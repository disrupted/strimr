import SwiftUI

struct SleepTimerBadge: View {
    let sleepTimer: SleepTimer
    var mediaKind: MediaKind?

    var body: some View {
        if let mode = sleepTimer.mode {
            HStack(spacing: 6) {
                Image(systemName: "moon.zzz.fill")
                if let deadline = sleepTimer.deadline, deadline > .now {
                    Text(timerInterval: Date.now ... deadline, countsDown: true)
                        .monospacedDigit()
                } else {
                    Text(mode.title(for: mediaKind))
                }
            }
            .playerBadgeStyle()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("player.sleepTimer.title"))
            .accessibilityValue(Text(mode.title(for: mediaKind)))
        }
    }
}
