import SwiftUI

/// What Live TV draws over the video, under the controls: the tuning screen and the zap banner.
struct LiveTVPlayerBackdrop: View {
    let viewModel: PlayerViewModel
    var hidesBanner = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// A channel arrived and its banner has not had its time on screen yet.
    @State private var showsZapBanner = false

    var body: some View {
        if viewModel.isLivePlayback, let services = viewModel.artworkServices, let channel = viewModel.liveChannel {
            let store = viewModel.liveStore
            let current = viewModel.liveProgram.flatMap { $0.isCurrentlyAiring ? $0 : nil }
                ?? store?.currentProgram(on: channel.identity)
            ZStack {
                if viewModel.isJoiningLive {
                    LiveTVJoinBackdropView(channel: channel, program: current)
                        .transition(.opacity)
                }
                if isBannerVisible {
                    LiveTVZapBannerView(
                        channel: channel,
                        current: current,
                        next: store?.nextProgram(on: channel.identity, after: current?.endDate ?? Date()),
                    )
                    .padding(32)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .allowsHitTesting(false)
            .environment(services)
            .animation(Motion.animation(Motion.controls, reduceMotion: reduceMotion), value: isBannerVisible)
            .animation(Motion.animation(Motion.crossfade, reduceMotion: reduceMotion), value: viewModel.isJoiningLive)
            .onChange(of: viewModel.liveChannelArrivals) { _, _ in
                showsZapBanner = true
            }
            .task(id: isBannerVisible) {
                // The banner waits for the controls to hide, then stays four seconds.
                guard isBannerVisible else { return }
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled else { return }
                showsZapBanner = false
            }
        }
    }

    private var isBannerVisible: Bool {
        showsZapBanner && !hidesBanner && !viewModel.isJoiningLive
    }
}
