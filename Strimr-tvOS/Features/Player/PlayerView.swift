import SwiftUI

struct PlayerView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(SettingsManager.self) private var settingsManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverEnabled
    @State private var session: PlayerSession
    @State private var controlsVisible = true
    @State private var hideControlsWorkItem: DispatchWorkItem?
    @State private var feedbackWorkItem: DispatchWorkItem?
    @State private var feedbackMessage: String?
    @State private var feedbackSystemImage: String?
    @State private var timelinePosition = 0.0
    @State private var sheetPresentation = IsolatedSheetPresentation<PlayerSettingsSheet>()
    @State private var isSearchingSubtitles = false
    @State private var videoAreaSize = CGSize.zero
    @State private var settingsFocusGeneration = 0
    @State private var seekFeedback: SeekFeedback?
    @State private var seekFeedbackWorkItem: DispatchWorkItem?
    @State private var isShowingLiveChannels = false
    @State private var liveRecordingRequest: LiveTVRecordingAction?
    @State private var liveRecordingOptionsProgram: LiveTVProgram?
    @State private var pauseScreen = PauseScreenPresentation()
    @State private var activeAdjustmentBar: PlayerAdjustmentBar?
    @State private var showsPlaybackStatistics = false
    @State private var isSystemMenuPresented = false
    @State private var isShowingSystemTabs = false
    @State private var autoScroll: PlayerAutoScroll?
    /// Where playback stood when the last left or right press started, before its move command seeked.
    @State private var arrowPressOrigin: Double?
    /// Where the playhead stood when that press started: the previewed position while a swipe scrub runs.
    @State private var arrowPressStart: Double?
    @FocusState private var focusedPlayerSurface: PlayerFocusTarget?

    private let controlsHideDelay: TimeInterval = 3.0
    private let seekFeedbackDelay: TimeInterval = 1.2

    private var seekBackwardInterval: Double {
        Double(settingsManager.playback.seekBackwardSeconds)
    }

    private var timelineSkipSegments: [SkipSegment] {
        settingsManager.playback.showSkipSegmentsOnTimeline ? viewModel.markers : []
    }

    private var seekForwardInterval: Double {
        Double(settingsManager.playback.seekForwardSeconds)
    }

    init(session: PlayerSession) {
        _session = State(initialValue: session)
    }

    private var viewModel: PlayerViewModel {
        session.viewModel
    }

    private var playerController: PlayerController {
        session.playerController
    }

    private var sleepTimer: SleepTimer {
        session.sleepTimer
    }

    private var nextEpisodePresentation: NextEpisodePresentation {
        session.nextEpisodePresentation
    }

    private var playbackRate: Float {
        session.playbackRate
    }

    private var isScrubbing: Bool {
        get { session.isScrubbing }
        nonmutating set { session.isScrubbing = newValue }
    }

    var body: some View {
        configuredPlayerView
    }

    private var configuredPlayerView: some View {
        let base = AnyView(
            playerScene
                .overlay {
                    playerOverlay
                        .disabled(sheetPresentation.item != nil || activeAdjustmentBar != nil)
                        .accessibilityHidden(sheetPresentation.item != nil)
                        .opacity(sheetPresentation.item != nil ? 0 : 1)
                },
        )

        let lifecycle = AnyView(
            base
                .onAppear {
                    session.onEvent = handleSessionEvent(_:)
                    showControls(temporarily: true)
                    session.start()
                }
                .onDisappear {
                    // A full-screen cover over the player makes it disappear without ending playback.
                    guard !isSearchingSubtitles, liveRecordingOptionsProgram == nil else { return }
                    pauseScreen.cancel()
                    hideControlsWorkItem?.cancel()
                    feedbackWorkItem?.cancel()
                    seekFeedbackWorkItem?.cancel()
                    session.stop()
                }
                .onPlayPauseCommand {
                    togglePlayPause()
                }
                .onExitCommand {
                    handleExitCommand()
                }
                .task(id: autoScroll != nil) {
                    await runAutoScroll()
                }
                .toast($session.automaticSubtitleToast),
        )

        let playbackStateObservers = AnyView(
            lifecycle
                .onChange(of: playerController.isPaused) { _, isPaused in
                    handlePauseChangeForControls(isPaused: isPaused)
                },
        )

        let playbackObservers = AnyView(
            playbackStateObservers
                .onChange(of: controlsVisible) { _, isVisible in
                    if nextEpisodePresentation.isPresented || sleepTimer.isPromptPresented {
                        focusedPlayerSurface = nil
                        return
                    }

                    if isVisible {
                        focusedPlayerSurface = nil
                        return
                    }
                    isShowingSystemTabs = false
                    finishAutoScroll(commit: false)

                    focusHiddenControlsTarget(hasSkipOverlay: viewModel.activeSkipMarker != nil)
                }
                .onChange(of: viewModel.activeSkipMarker != nil) { _, hasSkipOverlay in
                    guard !controlsVisible else { return }
                    focusHiddenControlsTarget(hasSkipOverlay: hasSkipOverlay)
                }
                .onChange(of: nextEpisodePresentation.isPresented) { _, isPresented in
                    guard isPresented else { return }

                    hideTabs()
                    hideControlsWorkItem?.cancel()
                    focusedPlayerSurface = nil
                    withAnimation(Motion.animation(Motion.controls, reduceMotion: reduceMotion)) {
                        controlsVisible = false
                    }
                }
                .onChange(of: sleepTimer.isPromptPresented) { _, isPresented in
                    if isPresented {
                        if activeAdjustmentBar != nil {
                            closeAdjustmentBar()
                        }
                        sheetPresentation.item = nil
                        hideTabs()
                        hideControlsWorkItem?.cancel()
                        focusedPlayerSurface = nil
                        withAnimation(Motion.animation(Motion.controls, reduceMotion: reduceMotion)) {
                            controlsVisible = false
                        }
                    } else {
                        showControls(temporarily: true)
                    }
                }
                .onChange(of: isPauseScreenEligible, initial: true) { _, isEligible in
                    pauseScreen.update(isEligible: isEligible)
                }
                .onChange(of: pauseScreen.isPresented) { _, isPresented in
                    guard isPresented else { return }
                    hideControlsWorkItem?.cancel()
                    withAnimation(Motion.animation(Motion.controls, reduceMotion: reduceMotion)) {
                        controlsVisible = false
                    }
                }
                .onChange(of: viewModel.position) { _, newValue in
                    guard !isScrubbing else { return }
                    timelinePosition = newValue
                }
                .onChange(of: timelinePosition) { _, newValue in
                    guard isScrubbing else { return }
                    playerController.updateScrubPreview(to: newValue)
                }
                .onChange(of: scenePhase) { _, newValue in
                    session.handleScenePhase(newValue)
                },
        )

        let panels = playbackObservers
            .overlay {
                ZStack {
                    if let sheet = sheetPresentation.item {
                        TVContextPanelView {
                            playbackSettingsSheet(sheet)
                        }
                        .transition(.move(edge: .trailing))
                        .onExitCommand { closeSettingsPanel() }
                        .onPlayPauseCommand { togglePlayPause() }
                    }
                }
                .animation(Motion.animation(Motion.panel, reduceMotion: reduceMotion), value: sheetPresentation.item)
            }
            .overlay {
                switch activeAdjustmentBar {
                case let .offset(kind):
                    offsetBar(kind)
                case .zoom:
                    zoomBar
                case nil:
                    EmptyView()
                }
            }
            .uiKitPresentation(item: Binding {
                guard isSearchingSubtitles, let services = viewModel.subtitleSearchServices else { return nil }
                return SubtitleSearchRequest(itemID: viewModel.currentRatingKey, services: services)
            } set: {
                isSearchingSubtitles = $0 != nil
            }, onDismiss: { _ in
                session.refreshTracks()
                // The search opens straight from the subtitles menu: the focus goes back to its button.
                settingsFocusGeneration += 1
            }) { request, environment in
                SubtitleSearchPanel.make(
                    request: request,
                    titlePlaceholder: viewModel.subtitleSearchTitlePlaceholder,
                    settings: environment[SettingsManager.self],
                    onAttached: session.handleAttachedSubtitle(_:),
                )
            }
            .liveTVRecordingFlow(
                viewModel: viewModel,
                request: $liveRecordingRequest,
                optionsProgram: $liveRecordingOptionsProgram,
            ) { message, systemImage in
                showFeedbackMessage(message, systemImage: systemImage)
            }

        return withAlerts(AnyView(panels))
    }

    private func withAlerts(_ content: AnyView) -> some View {
        content
            .alert(
                "player.termination.title",
                isPresented: alertBinding(.termination),
                presenting: session.alert,
            ) { _ in
                Button("player.termination.dismiss") {
                    session.close()
                }
            } message: { alert in
                if case let .termination(message) = alert {
                    Text(message)
                }
            }
            .alert(
                "subtitles.search.activation.error",
                isPresented: alertBinding(.subtitleSearchFailed),
                presenting: session.alert,
            ) { _ in
                Button("common.actions.done", role: .cancel) {}
            } message: { alert in
                if case let .subtitleSearchFailed(message) = alert {
                    Text(message)
                }
            }
            .alert(
                "player.serverRecovery.title",
                isPresented: alertBinding(.serverRecovery),
                presenting: session.alert,
            ) { alert in
                Button("common.actions.retry") {
                    Task { await session.retryServerAccessRecovery() }
                }
                Button("player.serverRecovery.exitPlayer") {
                    if case let .serverRecovery(error) = alert {
                        session.exitAfterServerAccessFailure(error)
                    }
                }
            } message: { alert in
                if case let .serverRecovery(error) = alert {
                    Text(error.playerRecoveryMessage)
                }
            }
            .alert(
                "player.settings.quality",
                isPresented: alertBinding(.qualityNotice),
                presenting: session.alert,
            ) { _ in
                Button("common.actions.done") { session.alert = nil }
            } message: { alert in
                if case let .qualityNotice(message) = alert {
                    Text(message)
                }
            }
            .alert(Text(viewModel.launchNotice ?? ""), isPresented: launchNoticeBinding) {
                Button("common.actions.done") { viewModel.launchNotice = nil }
            }
    }

    private var launchNoticeBinding: Binding<Bool> {
        Binding {
            viewModel.launchNotice != nil
        } set: { isPresented in
            if !isPresented {
                viewModel.launchNotice = nil
            }
        }
    }

    private func alertBinding(_ kind: PlayerSessionAlert.Kind) -> Binding<Bool> {
        Binding {
            session.alert?.kind == kind
        } set: { isPresented in
            if !isPresented, session.alert?.kind == kind {
                session.alert = nil
            }
        }
    }

    private var playerScene: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            PlayerSurfaceView(controller: playerController, zoomScale: videoZoomScale)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onGeometryChange(for: CGSize.self) { $0.size } action: { videoAreaSize = $0 }

            SubtitleOverlayView(
                cues: playerController.subtitleCues,
                currentTime: playerController.subtitlePosition,
                maxCueDuration: playerController.subtitleMaxCueDuration,
                appearance: settingsManager.playback.subtitleAppearance,
                controlsInset: subtitleControlsInset,
                videoSize: playerController.sourceVideoSize,
                assRenderer: playerController.assRenderer,
                activeSubtitleCodec: playerController.activeSubtitleCodec,
                videoZoomScale: videoZoomScale,
                samplePreviewText: isShowingSubtitleAppearance ? subtitleAppearanceAvailability.samplePreviewText : nil,
                textTrailingInset: isShowingSubtitleAppearance ? PlayerSubtitleAppearanceView.coveredWidth : 0,
            )
            .ignoresSafeArea()
            .opacity(pauseScreen.isPresented ? 0 : 1)

            LiveTVPlayerBackdrop(viewModel: viewModel, hidesBanner: isShowingLiveChannels || controlsVisible)
        }
    }

    private var videoFillScale: Double {
        VideoZoom.fillScale(
            video: playerController.displayVideoSize ?? playerController.sourceVideoSize,
            container: videoAreaSize,
        )
    }

    private var videoZoomScale: Double {
        playerController.videoZoom.scale(fillScale: videoFillScale)
    }

    private func selectVideoZoom(_ zoom: VideoZoom) {
        withAnimation(Motion.animation(Motion.focus, reduceMotion: reduceMotion)) {
            playerController.setVideoZoom(zoom)
        }
        if let mode = zoom.persistedMode {
            settingsManager.setVideoScaleMode(mode)
        }
    }

    private var isShowingSubtitleAppearance: Bool {
        sheetPresentation.item == .subtitleAppearance
    }

    private var subtitleAppearanceAvailability: SubtitleAppearanceAvailability {
        playerController.subtitleAppearanceAvailability(burnsSubtitles: viewModel.burnsSubtitles)
    }

    private var subtitleControlsInset: CGFloat {
        // The controls are hidden behind the settings panel, and would misrepresent the subtitle position.
        guard controlsVisible, !isShowingSubtitleAppearance else { return 0 }
        return isShowingSystemTabs
            ? PlayerControlsMetrics.expandedSubtitleInset
            : PlayerControlsMetrics.subtitleInset
    }

    private var controlsState: PlayerControlsState {
        PlayerControlsState(
            media: viewModel.media,
            isPaused: viewModel.isPaused,
            badges: PlayerControlBadge.playback(
                resolution: viewModel.media?.playbackResolutionLabel,
                format: playerController.videoFormatBadge,
            ),
            duration: viewModel.duration,
            bufferedAhead: viewModel.bufferedAhead,
            bufferBasePosition: viewModel.position,
            playbackRate: playbackRate,
            showsEndsAtTime: settingsManager.playback.showEndsAtTime,
            showsClock: settingsManager.playback.showClock,
            isScrubbing: isScrubbing,
            sleepTimer: sleepTimer,
            chapters: viewModel.chapters,
            showsChaptersOnTimeline: settingsManager.playback.showChaptersOnTimeline,
            skipSegments: timelineSkipSegments,
            scrubPreview: playerController.scrubPreview,
            seekBackwardSeconds: settingsManager.playback.seekBackwardSeconds,
            seekForwardSeconds: settingsManager.playback.seekForwardSeconds,
            isSharePlay: session.isSharePlay,
            live: viewModel.isLivePlayback
                ? PlayerLiveState(
                    behindLiveSeconds: playerController.behindLiveSeconds,
                    isAtLiveEdge: playerController.isAtLiveEdge,
                    canSwitchPreviousChannel: viewModel.canSwitchToPreviousLiveChannel,
                    canSwitchNextChannel: viewModel.canSwitchToNextLiveChannel,
                    recording: viewModel.liveRecordingState,
                )
                : nil,
            showsSubtitleOffsetIndicator: playerController.subtitleDelayMilliseconds != 0,
            settingsFocusGeneration: settingsFocusGeneration,
            isShowingPanel: sheetPresentation.item != nil || activeAdjustmentBar != nil,
            menus: systemMenus,
            tabs: canShowTabs
                ? PlayerTabsContent(
                    services: viewModel.artworkServices,
                    queueItems: viewModel.queueItems,
                    queueCurrentIndex: viewModel.queueCurrentIndex ?? 0,
                    showsQueue: showsQueueTab,
                )
                : nil,
            isShowingTabs: isShowingSystemTabs,
            autoScroll: autoScroll,
        )
    }

    private var systemMenus: PlayerSystemMenus {
        PlayerSystemMenus { menu in
            switch menu {
            case .subtitles: systemSubtitlesMenu
            case .audio: systemAudioMenu
            case .record: systemRecordMenu
            case .more: systemMoreMenu
            }
        }
    }

    private var systemSubtitlesMenu: [PlayerMenuSection] {
        PlayerMenus.subtitles(PlayerMenus.Subtitles(
            tracks: session.settingsSubtitleTracks,
            selectedTrackID: session.selectedSubtitleTrackID,
            canSearch: viewModel.canSearchSubtitles,
            canResetTrackSelections: viewModel.canResetRememberedTrackSelections,
            sync: playerController.offsetMenuItem(.subtitles, burnsSubtitles: viewModel.burnsSubtitles),
            appearance: subtitleAppearanceAvailability,
            onSelect: session.selectSubtitleTrack(_:),
            onSearch: { isSearchingSubtitles = true },
            onResetTrackSelections: { viewModel.resetRememberedTrackSelections() },
            onSync: openOffsetBar(_:),
            onAppearance: { sheetPresentation.item = .subtitleAppearance },
        ))
    }

    private var systemAudioMenu: [PlayerMenuSection] {
        let playback = settingsManager.playback
        return PlayerMenus.audio(PlayerMenus.Audio(
            tracks: session.settingsAudioTracks,
            selectedTrackID: session.selectedAudioTrackID,
            nightMode: playback.nightMode,
            dialogueBoost: playback.dialogueBoost,
            isAudioShapingAvailable: playerController.isAudioShapingAvailable,
            sync: playerController.offsetMenuItem(.audio, burnsSubtitles: viewModel.burnsSubtitles),
            onSelect: session.selectAudioTrack(_:),
            onToggleNightMode: { session.setNightMode(!settingsManager.playback.nightMode) },
            onSelectDialogueBoost: session.selectDialogueBoost(_:),
            onSync: openOffsetBar(_:),
        ))
    }

    private var systemRecordMenu: [PlayerMenuSection] {
        let recording = viewModel.liveRecordingState
        return PlayerMenus.record(
            actions: recording?.actions ?? [],
            isSubmitting: recording?.isSubmitting ?? false,
            onAction: { liveRecordingRequest = $0 },
        )
    }

    private var systemMoreMenu: [PlayerMenuSection] {
        PlayerMenus.more(PlayerMenus.More(
            isLive: viewModel.isLivePlayback,
            playbackRate: playbackRate,
            quality: viewModel.selectedQuality,
            versions: viewModel.showsVersionSelection ? viewModel.versionOptions : [],
            zoom: playerController.videoZoom,
            fillScale: videoFillScale,
            sleepTimerMode: sleepTimer.mode,
            sleepTimerDeadline: sleepTimer.deadline,
            sleepTimerModes: SleepTimerMode.available(
                isLive: viewModel.isLivePlayback,
                hasChapters: viewModel.hasNavigableChapters,
            ),
            mediaKind: viewModel.media?.type,
            isSharePlay: session.isSharePlay,
            showsStatistics: showsPlaybackStatistics,
            canSwitchPreviousChannel: viewModel.canSwitchToPreviousLiveChannel,
            canSwitchNextChannel: viewModel.canSwitchToNextLiveChannel,
            onSelectRate: selectPlaybackRate(_:),
            onSelectQuality: { session.selectQuality($0) },
            onSelectVersion: selectVersion(_:),
            onSelectZoom: selectVideoZoom(_:),
            onCustomZoom: openZoomBar,
            onSelectSleepTimer: selectSleepTimer(_:),
            onExtendSleepTimer: { sleepTimer.extend() },
            onToggleStatistics: { showsPlaybackStatistics.toggle() },
            onPreviousChannel: { session.switchLiveChannel(by: -1) },
            onNextChannel: { session.switchLiveChannel(by: 1) },
        ))
    }

    private var controlsActions: PlayerControlsActions {
        PlayerControlsActions(
            playPause: togglePlayPause,
            seekBackward: { jump(by: -seekBackwardInterval) },
            seekForward: { jump(by: seekForwardInterval) },
            scrubbingChanged: handleScrubbing(editing:),
            scrubbingCancelled: cancelScrubbing,
            userInteraction: { showControls(temporarily: true) },
            goLive: playerController.seekToLiveEdge,
            showLiveChannels: {
                controlsVisible = false
                isShowingLiveChannels = true
            },
            menuPresentationChanged: handleSystemMenuPresentation(_:),
            tabsPresentationChanged: handleSystemTabsPresentation(_:),
            selectChapter: selectChapter(_:),
            restartFromBeginning: restartFromBeginning,
            selectQueueItem: selectQueueItem(at:),
            arrowPressed: handleArrowPress(forward:),
            arrowHeld: handleArrowHold(forward:),
        )
    }

    private var controlsLayer: some View {
        SystemPlayerControlsView(state: controlsState, actions: controlsActions, position: timelineBinding)
    }

    private var playerOverlay: some View {
        let activeMarker = viewModel.activeSkipMarker
        let skipTitle = activeMarker?.skipTitle
        let hasSkipOverlay = activeMarker != nil

        return ZStack {
            if !controlsVisible, !isShowingLiveChannels, !hasSkipOverlay,
               !sleepTimer.isPromptPresented
            {
                Color.clear
                    .contentShape(Rectangle())
                    .focusable()
                    .focused($focusedPlayerSurface, equals: .controlsProxy)
                    .onTapGesture(perform: handleHiddenControlsClick)
                    .onMoveCommand { direction in
                        handleMoveCommand(direction)
                    }
                    .playerArrowHold(
                        isEnabled: focusedPlayerSurface == .controlsProxy,
                        onPress: handleArrowPress(forward:),
                        onHold: handleArrowHold(forward:),
                    )
            }

            if viewModel.isBuffering || session.isRecoveringServerAccess {
                bufferingOverlay
            }

            if showsPlaybackStatistics {
                PlaybackStatisticsOverlay(controller: playerController, viewModel: viewModel)
                    .padding(.top, controlsVisible ? PlayerControlsMetrics.statisticsTopInset : 0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .animation(Motion.animation(Motion.controls, reduceMotion: reduceMotion), value: controlsVisible)
                    .transition(.opacity)
            }

            if controlsVisible {
                controlsLayer
                    .transition(.opacity)
            }

            if !controlsVisible, let activeMarker, let skipTitle {
                skipOverlay(marker: activeMarker, title: skipTitle)
                    .onMoveCommand { direction in
                        handleSkipOverlayMoveCommand(direction)
                    }
                    .playerArrowHold(
                        isEnabled: focusedPlayerSurface == .skipOverlay,
                        onPress: handleArrowPress(forward:),
                        onHold: handleArrowHold(forward:),
                    )
            }

            if let seekFeedback {
                seekFeedbackOverlay(seekFeedback)
            }

            if let feedbackMessage {
                PlayerFeedbackView(message: feedbackMessage, systemImage: feedbackSystemImage)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, controlsVisible ? PlayerControlsMetrics.feedbackBottomInset : 48)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    .allowsHitTesting(false)
            }

            if pauseScreen.isPresented, let media = viewModel.media {
                PauseScreenOverlay(
                    media: media,
                    position: viewModel.position,
                    duration: viewModel.duration,
                    playbackRate: playbackRate,
                    showsEndsAtTime: settingsManager.playback.showEndsAtTime,
                    isLive: viewModel.isLivePlayback,
                )
                .transition(.opacity)
            }

            if nextEpisodePresentation.isPresented,
               let services = viewModel.artworkServices
            {
                NextEpisodeOverlay(
                    presentation: nextEpisodePresentation,
                    services: services,
                    onPlay: { nextViewModel in
                        await session.startPlayback(using: nextViewModel)
                    },
                    onClose: { session.close() },
                )
            }

            if sleepTimer.isPromptPresented {
                SleepTimerPromptOverlay(sleepTimer: sleepTimer)
            }

            LiveTVChannelPanelOverlay(
                viewModel: viewModel,
                isPresented: $isShowingLiveChannels,
                onSelectChannel: session.switchLiveChannel(to:),
            )
        }
        .animation(Motion.animation(Motion.controls, reduceMotion: reduceMotion), value: pauseScreen.isPresented)
    }

    private var canShowTabs: Bool {
        viewModel.media != nil && !viewModel.isLivePlayback
    }

    private var showsQueueTab: Bool {
        viewModel.hasNavigableQueue && viewModel.artworkServices != nil
    }

    private var bufferingOverlay: some View {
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

    @ViewBuilder
    private func playbackSettingsSheet(_ sheet: PlayerSettingsSheet) -> some View {
        switch sheet {
        case .subtitleAppearance:
            PlayerSubtitleAppearanceView(availability: subtitleAppearanceAvailability)
        }
    }

    private func offsetBar(_ kind: PlaybackOffsetKind) -> some View {
        let alignment = PlayerOffsetBar.alignment(for: settingsManager.playback.subtitleVerticalPosition)
        let edge: Edge.Set = alignment == .top ? .top : .bottom
        let inset: CGFloat = alignment == .top || !controlsVisible
            ? 40
            : PlayerControlsMetrics.adjustmentBarBottomInset
        return PlayerOffsetBar(
            controller: playerController,
            kind: kind,
            burnsSubtitles: viewModel.burnsSubtitles,
            onDone: closeAdjustmentBar,
        )
        .focusSection()
        .padding(edge, inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        .transition(.opacity)
        .onExitCommand { closeAdjustmentBar() }
        .onPlayPauseCommand { togglePlayPause() }
    }

    private var zoomBar: some View {
        let alignment = PlayerOffsetBar.alignment(for: settingsManager.playback.subtitleVerticalPosition)
        return PlayerZoomBar(
            controller: playerController,
            fillScale: videoFillScale,
            resetZoom: VideoZoom(settingsManager.playback.videoScaleMode),
            onDone: closeAdjustmentBar,
        )
        .focusSection()
        .padding(alignment == .top ? .top : .bottom, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        .transition(.opacity)
        .onExitCommand { closeAdjustmentBar() }
        .onPlayPauseCommand { togglePlayPause() }
    }

    private var timelineBinding: Binding<Double> {
        Binding(
            get: { timelinePosition },
            set: { timelinePosition = $0 },
        )
    }

    private func togglePlayPause() {
        if autoScroll != nil {
            finishAutoScroll(commit: true)
            return
        }
        if sleepTimer.isPromptPresented {
            sleepTimer.pauseNow()
            return
        }
        playerController.togglePlayback()
        // The zoom bar keeps the picture clear, and its open bar would keep the controls from hiding again.
        if activeAdjustmentBar == .zoom {
            pauseScreen.registerInteraction()
            return
        }
        showControls(temporarily: true)
    }

    private func selectSleepTimer(_ mode: SleepTimerMode?) {
        session.selectSleepTimer(mode)
        if mode != nil {
            closeSettingsPanel()
        }
    }

    private func selectVersion(_ versionID: String) {
        guard versionID != viewModel.currentVersionID else { return }
        closeSettingsPanel()
        session.selectVersion(versionID)
    }

    private func openOffsetBar(_ kind: PlaybackOffsetKind) {
        sheetPresentation.item = nil
        hideControlsWorkItem?.cancel()
        withAnimation(Motion.animation(Motion.panel, reduceMotion: reduceMotion)) {
            activeAdjustmentBar = .offset(kind)
            controlsVisible = true
        }
    }

    /// Hides the controls so the whole picture shows while the zoom changes.
    private func openZoomBar() {
        sheetPresentation.item = nil
        hideControlsWorkItem?.cancel()
        withAnimation(Motion.animation(Motion.panel, reduceMotion: reduceMotion)) {
            activeAdjustmentBar = .zoom
            controlsVisible = false
        }
    }

    private func closeAdjustmentBar() {
        if case .offset = activeAdjustmentBar {
            playerController.commitAudioDelay()
        } else if let mode = playerController.videoZoom.persistedMode {
            settingsManager.setVideoScaleMode(mode)
        }
        withAnimation(Motion.animation(Motion.panel, reduceMotion: reduceMotion)) {
            activeAdjustmentBar = nil
        }
        settingsFocusGeneration += 1
        showControls(temporarily: true)
    }

    private func closeSettingsPanel() {
        sheetPresentation.item = nil
        settingsFocusGeneration += 1
        showControls(temporarily: true)
    }

    private func handleExitCommand() {
        if autoScroll != nil {
            finishAutoScroll(commit: false)
            return
        }
        if dismissPauseScreen() {
            return
        }
        if sleepTimer.isPromptPresented {
            sleepTimer.continueAfterPrompt()
            return
        }
        if activeAdjustmentBar != nil {
            closeAdjustmentBar()
            return
        }
        if sheetPresentation.item != nil {
            closeSettingsPanel()
            return
        }
        if nextEpisodePresentation.isPresented {
            nextEpisodePresentation.cancel()
            session.close()
            return
        }

        if controlsVisible, !isScrubbing {
            hideControlsWorkItem?.cancel()
            withAnimation(Motion.animation(Motion.controls, reduceMotion: reduceMotion)) {
                controlsVisible = false
            }
            return
        }

        session.close(leavingSharePlay: true)
    }

    private func restartFromBeginning() {
        session.seek(to: 0)
        timelinePosition = 0
        if playerController.isPaused {
            playerController.resume()
        }
        hideTabs()
    }

    private func selectChapter(_ chapter: MediaChapter) {
        session.seek(to: chapter.startTime)
        timelinePosition = chapter.startTime
        hideTabs()
    }

    private func showTabs() {
        guard canShowTabs else { return }
        isShowingSystemTabs = true
        showControls(temporarily: false)
    }

    private func hideTabs() {
        guard isShowingSystemTabs else { return }
        isShowingSystemTabs = false
        showControls(temporarily: true)
    }

    private func selectQueueItem(at index: Int) {
        hideTabs()
        session.playQueueItem(at: index)
    }

    private func selectPlaybackRate(_ rate: Float) {
        session.setPlaybackRate(rate)
        showControls(temporarily: true)
    }

    private func jump(by seconds: Double) {
        playerController.seek(by: seconds)
        showControls(temporarily: true)
    }

    private func quickSeek(by seconds: Double) {
        let origin = playerController.seekOrigin
        playerController.seek(by: seconds)
        showSeekFeedback(.next(
            after: seekFeedback,
            forward: seconds > 0,
            origin: origin,
            target: playerController.seekOrigin,
        ))
    }

    private func handleScrubbing(editing: Bool) {
        isScrubbing = editing

        if editing {
            timelinePosition = viewModel.position
            playerController.beginScrubPreviewing(at: timelinePosition)
            hideControlsWorkItem?.cancel()
            withAnimation(Motion.animation(Motion.controls, reduceMotion: reduceMotion)) {
                controlsVisible = true
            }
        } else {
            playerController.endScrubPreviewing()
            playerController.seek(to: timelinePosition)
            viewModel.position = timelinePosition
            scheduleControlsHide()
        }
    }

    private var canAutoScroll: Bool {
        !viewModel.isLivePlayback
            && (viewModel.duration ?? 0) > 0
            && sheetPresentation.item == nil
            && activeAdjustmentBar == nil
            && !isShowingSystemTabs
            && !isSystemMenuPresented
            && !isShowingLiveChannels
            && !nextEpisodePresentation.isPresented
            && !sleepTimer.isPromptPresented
    }

    private func handleArrowPress(forward: Bool) {
        if autoScroll != nil {
            autoScroll?.press(forward: forward)
        } else {
            arrowPressOrigin = playerController.seekOrigin
            arrowPressStart = isScrubbing ? timelinePosition : playerController.seekOrigin
        }
    }

    /// The press that started the hold already jumped or stepped; the fast forward starts from before it.
    private func handleArrowHold(forward: Bool) {
        guard autoScroll == nil, canAutoScroll else { return }
        let origin = arrowPressOrigin ?? playerController.seekOrigin
        let start = arrowPressStart ?? origin
        seekFeedbackWorkItem?.cancel()
        seekFeedback = nil
        playerController.pause()
        if !isScrubbing {
            isScrubbing = true
            playerController.beginScrubPreviewing(at: start)
        }
        timelinePosition = start
        autoScroll = PlayerAutoScroll(origin: origin, forward: forward)
        showControls(temporarily: false)
    }

    private func runAutoScroll() async {
        let clock = ContinuousClock()
        var last = clock.now
        while !Task.isCancelled, let autoScroll {
            try? await Task.sleep(for: .milliseconds(33))
            guard !Task.isCancelled, let duration = viewModel.duration else { return }
            let now = clock.now
            // Time spent with the app suspended must not move the playhead on resume.
            let elapsed = min((now - last) / .seconds(1), 0.1)
            timelinePosition = autoScroll.advance(
                timelinePosition,
                by: elapsed,
                upperBound: duration,
            )
            last = now
        }
    }

    /// Plays from the reached position, or from where the fast forward started when cancelled.
    private func finishAutoScroll(commit: Bool) {
        guard let autoScroll else { return }
        endAutoScrollSession()
        let target = commit ? timelinePosition : autoScroll.origin
        playerController.seek(to: target)
        viewModel.position = target
        timelinePosition = target
        playerController.resume()
    }

    private func endAutoScrollSession() {
        autoScroll = nil
        arrowPressOrigin = nil
        arrowPressStart = nil
        isScrubbing = false
        playerController.endScrubPreviewing()
    }

    private func cancelScrubbing() {
        isScrubbing = false
        playerController.endScrubPreviewing()
        timelinePosition = viewModel.position
        scheduleControlsHide()
    }

    private func showControls(temporarily: Bool) {
        pauseScreen.registerInteraction()
        guard !nextEpisodePresentation.isPresented, !sleepTimer.isPromptPresented else { return }

        focusedPlayerSurface = nil

        withAnimation(Motion.animation(Motion.controls, reduceMotion: reduceMotion)) {
            controlsVisible = true
        }

        if temporarily, !isScrubbing {
            scheduleControlsHide()
        } else {
            hideControlsWorkItem?.cancel()
        }
    }

    private var isPauseScreenEligible: Bool {
        settingsManager.playback.showInfoWhenPaused
            && playerController.isPaused
            && !playerController.isBuffering
            && viewModel.media != nil
            && !isScrubbing
            && !isVoiceOverEnabled
            && !isSearchingSubtitles
            && sheetPresentation.item == nil
            && !isShowingSystemTabs
            && !isSystemMenuPresented
            && activeAdjustmentBar == nil
            && viewModel.activeSkipMarker == nil
            && !nextEpisodePresentation.isPresented
            && !sleepTimer.isPromptPresented
            && !session.isRecoveringServerAccess
            && session.alert == nil
            && viewModel.launchNotice == nil
    }

    private func handleSessionEvent(_ event: PlayerSessionEvent) {
        switch event {
        case .loadStarted:
            showControls(temporarily: true)
        case .mediaLoaded:
            #if DEBUG
                if DemoMode.isEnabled {
                    showControls(temporarily: false)
                }
            #endif
        case .itemWillChange:
            // The outgoing item's fast forward must neither seek nor resume the new one.
            if autoScroll != nil {
                endAutoScrollSession()
            }
        case let .feedback(message, systemImage, duration):
            showFeedbackMessage(message, duration: duration, systemImage: systemImage)
        }
    }

    private func handlePauseChangeForControls(isPaused: Bool) {
        if isPaused {
            guard !pauseScreen.isPresented, !isShowingLiveChannels,
                  activeAdjustmentBar != .zoom
            else { return }
            showControls(temporarily: false)
        } else if controlsVisible {
            scheduleControlsHide()
        }
    }

    private func handleHiddenControlsClick() {
        let result = PlayerCenterClickResult.resolve(
            setting: settingsManager.playback.centerClickAction,
            hasContextualAction: viewModel.activeSkipMarker != nil,
            isPauseScreenPresented: pauseScreen.isPresented,
        )
        switch result {
        case .activateContextualAction:
            if let marker = viewModel.activeSkipMarker {
                skipMarker(to: marker)
            }
        case .resumeFromPauseScreen:
            _ = dismissPauseScreen()
            playerController.resume()
        case .togglePlayPause:
            togglePlayPause()
        case .showControls:
            showControls(temporarily: true)
        }
    }

    /// Returns whether the pause screen was visible, in which case the input only dismisses it.
    private func dismissPauseScreen() -> Bool {
        guard pauseScreen.registerInteraction() else { return false }
        showControls(temporarily: true)
        return true
    }

    private func handleSystemTabsPresentation(_ isPresented: Bool) {
        guard isShowingSystemTabs != isPresented else { return }
        isShowingSystemTabs = isPresented
        if isPresented {
            hideControlsWorkItem?.cancel()
        } else {
            scheduleControlsHide()
        }
    }

    private func handleSystemMenuPresentation(_ isPresented: Bool) {
        isSystemMenuPresented = isPresented
        if isPresented {
            hideControlsWorkItem?.cancel()
        } else {
            scheduleControlsHide()
        }
    }

    private func scheduleControlsHide() {
        hideControlsWorkItem?.cancel()
        // The controls stay up for the whole pause, until the pause screen takes their place.
        guard sheetPresentation.item == nil, activeAdjustmentBar == nil, !playerController.isPaused,
              !isScrubbing, !isSystemMenuPresented, !isShowingSystemTabs
        else { return }

        let workItem = DispatchWorkItem {
            withAnimation(Motion.animation(Motion.controls, reduceMotion: reduceMotion)) {
                controlsVisible = false
            }
        }

        hideControlsWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + controlsHideDelay, execute: workItem)
    }

    private func skipMarker(to marker: SkipSegment) {
        session.seek(to: marker.endTime)
        timelinePosition = marker.endTime
        showControls(temporarily: true)
    }

    private func showFeedbackMessage(
        _ message: String,
        duration: TimeInterval = 2.5,
        systemImage: String? = nil,
    ) {
        feedbackWorkItem?.cancel()

        withAnimation(Motion.animation(Motion.crossfade, reduceMotion: reduceMotion)) {
            feedbackMessage = message
            feedbackSystemImage = systemImage
        }

        let workItem = DispatchWorkItem {
            withAnimation(Motion.animation(Motion.crossfade, reduceMotion: reduceMotion)) {
                feedbackMessage = nil
            }
        }
        feedbackWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: workItem)
    }

    private func skipOverlay(marker: SkipSegment, title: String) -> some View {
        SystemPlayerContextualAction(title: title) {
            skipMarker(to: marker)
        }
        .focused($focusedPlayerSurface, equals: .skipOverlay)
    }

    private func focusHiddenControlsTarget(hasSkipOverlay: Bool) {
        let target: PlayerFocusTarget = hasSkipOverlay ? .skipOverlay : .controlsProxy
        DispatchQueue.main.async {
            guard !controlsVisible,
                  !nextEpisodePresentation.isPresented,
                  !sleepTimer.isPromptPresented
            else { return }
            focusedPlayerSurface = target
        }
    }

    private func seekFeedbackOverlay(_ feedback: SeekFeedback) -> some View {
        VStack {
            Spacer()
            SeekFeedbackView(feedback: feedback)
            Spacer()
        }
        .padding(.bottom, 120)
    }

    private func handleMoveCommand(_ direction: MoveCommandDirection) {
        guard !nextEpisodePresentation.isPresented, !dismissPauseScreen() else { return }

        switch direction {
        case .up:
            showControls(temporarily: true)
        case .left:
            guard !controlsVisible else { return }
            quickSeek(by: -seekBackwardInterval)
        case .right:
            guard !controlsVisible else { return }
            quickSeek(by: seekForwardInterval)
        case .down:
            guard !controlsVisible else { return }
            showTabs()
        default:
            break
        }
    }

    private func handleSkipOverlayMoveCommand(_ direction: MoveCommandDirection) {
        handleMoveCommand(direction)

        guard !controlsVisible, viewModel.activeSkipMarker != nil else { return }

        DispatchQueue.main.async {
            guard !controlsVisible, viewModel.activeSkipMarker != nil else { return }
            focusedPlayerSurface = .skipOverlay
        }
    }

    private func showSeekFeedback(_ feedback: SeekFeedback) {
        seekFeedbackWorkItem?.cancel()
        seekFeedback = feedback

        let workItem = DispatchWorkItem {
            withAnimation(Motion.animation(Motion.crossfade, reduceMotion: reduceMotion)) {
                seekFeedback = nil
            }
        }

        seekFeedbackWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + seekFeedbackDelay, execute: workItem)
    }
}

private enum PlayerAdjustmentBar: Hashable {
    case offset(PlaybackOffsetKind)
    case zoom
}

private enum PlayerSettingsSheet: String, Identifiable {
    case subtitleAppearance

    var id: String {
        rawValue
    }
}

private enum PlayerFocusTarget: Hashable {
    case controlsProxy
    case skipOverlay
}
