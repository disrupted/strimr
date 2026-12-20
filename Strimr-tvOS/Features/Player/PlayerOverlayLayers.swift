import SwiftUI

/// Drawn on the video, under the controls: subtitles, the Live TV banner, buffering and statistics.
struct PlayerVideoOverlayLayer: View {
    let chrome: PlayerChrome

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var session: PlayerSession {
        chrome.session
    }

    private var playerController: PlayerController {
        chrome.playerController
    }

    var body: some View {
        ZStack {
            SubtitleOverlayView(
                cues: playerController.subtitleCues,
                currentTime: playerController.subtitlePosition,
                maxCueDuration: playerController.subtitleMaxCueDuration,
                appearance: chrome.settings.subtitleAppearance,
                controlsInset: chrome.subtitleControlsInset,
                videoSize: playerController.sourceVideoSize,
                assRenderer: playerController.assRenderer,
                activeSubtitleCodec: playerController.activeSubtitleCodec,
                videoZoomScale: chrome.videoZoomScale,
                samplePreviewText: isShowingSubtitleAppearance
                    ? chrome.subtitleAppearanceAvailability.samplePreviewText
                    : nil,
                textTrailingInset: isShowingSubtitleAppearance ? SubtitleAppearancePanel.coveredWidth : 0,
            )
            .ignoresSafeArea()
            .opacity(chrome.pauseScreen.isPresented ? 0 : 1)

            LiveTVPlayerBackdrop(
                viewModel: session.viewModel,
                hidesBanner: chrome.isShowingLiveChannels || chrome.controlsVisible,
            )

            if session.viewModel.isBuffering || session.isRecoveringServerAccess {
                VStack {
                    Spacer()
                    HStack(spacing: 8) {
                        ProgressView()
                            .progressViewStyle(.circular)
                            .tint(.white)
                        Text("player.status.buffering")
                            .font(.facts.weight(.semibold))
                            .foregroundStyle(.textPrimary)
                            .videoTextShadow()
                    }
                }
                .padding(.bottom, 20)
            }

            if chrome.showsStatistics {
                PlaybackStatisticsOverlay(controller: playerController, viewModel: session.viewModel)
                    .padding(.top, chrome.controlsVisible ? PlayerControlsMetrics.statisticsTopInset : 0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .animation(
                        Motion.animation(Motion.controls, reduceMotion: reduceMotion),
                        value: chrome.controlsVisible,
                    )
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
    }

    private var isShowingSubtitleAppearance: Bool {
        chrome.settingsPanel == .subtitleAppearance
    }
}

/// Drawn over the controls: messages, the pause screen, prompts, panels and adjustment bars.
struct PlayerPromptLayer: View {
    @Bindable var chrome: PlayerChrome

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var session: PlayerSession {
        chrome.session
    }

    private var viewModel: PlayerViewModel {
        session.viewModel
    }

    var body: some View {
        ZStack {
            if chrome.controlsVisible, !chrome.isScrubbing {
                topRow
                    .transition(.opacity)
            }

            if let feedback = chrome.seekFeedback {
                VStack {
                    Spacer()
                    SeekFeedbackView(feedback: feedback)
                    Spacer()
                }
                .padding(.bottom, 120)
            }

            if let feedback = chrome.feedback {
                PlayerFeedbackView(message: feedback.message, systemImage: feedback.systemImage)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, chrome.controlsVisible ? PlayerControlsMetrics.feedbackBottomInset : 48)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    .allowsHitTesting(false)
            }

            if chrome.pauseScreen.isPresented, let media = viewModel.media {
                PauseScreenOverlay(
                    media: media,
                    position: viewModel.position,
                    duration: viewModel.duration,
                    playbackRate: session.playbackRate,
                    showsEndsAtTime: chrome.settings.showEndsAtTime,
                    isLive: viewModel.isLivePlayback,
                )
                .transition(.opacity)
            }

            if session.nextEpisodePresentation.isPresented, let services = viewModel.artworkServices {
                NextEpisodeOverlay(
                    presentation: session.nextEpisodePresentation,
                    services: services,
                    onPlay: { await session.startPlayback(using: $0) },
                    onClose: { session.close() },
                )
            }

            if session.sleepTimer.isPromptPresented {
                SleepTimerPromptOverlay(sleepTimer: session.sleepTimer)
            }

            LiveTVChannelPanelOverlay(
                viewModel: viewModel,
                isPresented: $chrome.isShowingLiveChannels,
                onSelectChannel: { session.switchLiveChannel(to: $0) },
            )
        }
        .animation(Motion.animation(Motion.controls, reduceMotion: reduceMotion), value: chrome.pauseScreen.isPresented)
        .animation(Motion.animation(Motion.controls, reduceMotion: reduceMotion), value: chrome.controlsVisible)
        .liveTVRecordingFlow(
            viewModel: viewModel,
            request: $chrome.liveRecordingRequest,
            optionsProgram: $chrome.liveRecordingOptionsProgram,
        ) { message, systemImage in
            chrome.showFeedback(message, systemImage: systemImage)
        }
        .toast(Bindable(session).automaticSubtitleToast)
    }

    private var topRow: some View {
        HStack(spacing: 12) {
            Spacer()
            SleepTimerBadge(sleepTimer: session.sleepTimer, mediaKind: viewModel.media?.type)
            if chrome.settings.showClock {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    Text(context.date.formatted(date: .omitted, time: .shortened))
                        .font(.facts.monospacedDigit())
                        .foregroundStyle(.textPrimary)
                        .videoTextShadow()
                }
            }
        }
        .padding(.horizontal, PlayerControlsLayout.horizontalMargin)
        .padding(.top, PlayerControlsLayout.topMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
