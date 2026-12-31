import SwiftUI
import UIKit

enum PlayerAdjustmentBar: Hashable {
    case offset(PlaybackOffsetKind)
    case zoom
}

enum PlayerSettingsPanel: Hashable {
    case subtitleAppearance
}

enum PlayerMenuKind: Hashable {
    case subtitles
    case audio
    case record
    case more
}

struct PlayerFeedback: Equatable {
    var message: String
    var systemImage: String?
}

/// What the player shows over the video, and how it answers the remote, independent of the views that draw it.
@MainActor
@Observable
final class PlayerChrome: ChangeObserving {
    let session: PlayerSession
    let pauseScreen = PauseScreenPresentation()

    private(set) var controlsVisible = true
    private(set) var feedback: PlayerFeedback?
    private(set) var seekFeedback: SeekFeedback?
    private(set) var timelinePosition = 0.0 {
        didSet {
            if isScrubbing {
                playerController.updateScrubPreview(to: timelinePosition)
            }
        }
    }

    /// Where the running scrub or fast forward started, which the timeline marks.
    private(set) var scrubOrigin: Double?
    /// Direction of the last left or right jump during playback, shown beside the elapsed time for a moment.
    private(set) var jumpDirection: Bool?
    private(set) var settingsPanel: PlayerSettingsPanel?
    private(set) var adjustmentBar: PlayerAdjustmentBar?
    private(set) var isMenuPresented = false
    private(set) var isShowingTabs = false
    private(set) var autoScroll: PlayerAutoScroll?
    /// Raised when the focus should go back to the button that opened a panel, an adjustment bar or a search.
    private(set) var buttonFocusRequest = 0
    var showsStatistics = false
    var isShowingLiveChannels = false
    var isSearchingSubtitles = false
    var liveRecordingRequest: LiveTVRecordingAction?
    var liveRecordingOptionsProgram: LiveTVProgram?
    var isVoiceOverEnabled = false
    var videoAreaSize = CGSize.zero

    @ObservationIgnored private let settingsManager: SettingsManager
    @ObservationIgnored private var scrub = PlayerScrubSession()
    @ObservationIgnored private var panStartPosition: Double?
    /// A swipe that already ended a scrub must not start the next one before the finger lifts.
    @ObservationIgnored private var ignoresPan = false
    /// The player still reports a pause until it plays again, and a moving thumb must not start a scrub in between.
    @ObservationIgnored private var isResuming = false
    @ObservationIgnored private var arrowPressOrigin: Double?
    @ObservationIgnored private var arrowPressStart: Double?
    @ObservationIgnored private var arrowHoldWorkItem: DispatchWorkItem?
    @ObservationIgnored private var hideControlsWorkItem: DispatchWorkItem?
    @ObservationIgnored private var feedbackWorkItem: DispatchWorkItem?
    @ObservationIgnored private var seekFeedbackWorkItem: DispatchWorkItem?
    @ObservationIgnored private var jumpWorkItem: DispatchWorkItem?
    @ObservationIgnored private var autoScrollTask: Task<Void, Never>?
    @ObservationIgnored private var observers: [Task<Void, Never>] = []

    private static let controlsHideDelay: TimeInterval = 3.0
    private static let seekFeedbackDelay: TimeInterval = 1.2
    private static let arrowHoldDelay: TimeInterval = 0.45
    /// Share of the video a swipe across the whole touch surface covers.
    private static let swipeSpan = 0.06

    init(session: PlayerSession, settingsManager: SettingsManager) {
        self.session = session
        self.settingsManager = settingsManager
    }

    var viewModel: PlayerViewModel {
        session.viewModel
    }

    var playerController: PlayerController {
        session.playerController
    }

    var settings: PlaybackSettings {
        settingsManager.playback
    }

    var isScrubbing: Bool {
        session.isScrubbing
    }

    // MARK: Lifecycle

    func start() {
        session.onEvent = { [weak self] in self?.handleSessionEvent($0) }
        observers = [
            observeChanges(of: { $0.playerController.isPaused }) { $0.handlePauseChange(isPaused: $1) },
            observeChanges(of: { $0.session.nextEpisodePresentation.isPresented }) { chrome, isPresented in
                guard isPresented else { return }
                chrome.hideTabs()
                chrome.setControlsVisible(false)
            },
            observeChanges(of: { $0.session.sleepTimer.isPromptPresented }) { chrome, isPresented in
                if isPresented {
                    if chrome.adjustmentBar != nil {
                        chrome.closeAdjustmentBar()
                    }
                    chrome.settingsPanel = nil
                    chrome.hideTabs()
                    chrome.setControlsVisible(false)
                } else {
                    chrome.showControls(temporarily: true)
                }
            },
            observeChanges(initial: true, of: { $0.isPauseScreenEligible }) { $0.pauseScreen.update(isEligible: $1) },
            observeChanges(of: { $0.pauseScreen.isPresented }) { chrome, isPresented in
                if isPresented {
                    chrome.setControlsVisible(false)
                }
            },
            observeChanges(of: { $0.liveRecordingOptionsProgram != nil }) { chrome, isOpen in
                if !isOpen {
                    chrome.buttonFocusRequest += 1
                    chrome.showControls(temporarily: true)
                }
            },
            observeChanges(of: { $0.viewModel.position }) { chrome, position in
                if !chrome.isScrubbing {
                    chrome.timelinePosition = position
                }
            },
        ]
        showControls(temporarily: true)
        session.start()
    }

    func stop() {
        observers.forEach { $0.cancel() }
        observers = []
        autoScrollTask?.cancel()
        arrowHoldWorkItem?.cancel()
        hideControlsWorkItem?.cancel()
        feedbackWorkItem?.cancel()
        seekFeedbackWorkItem?.cancel()
        jumpWorkItem?.cancel()
        pauseScreen.cancel()
        session.stop()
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
            showFeedback(message, systemImage: systemImage, duration: duration)
        }
    }

    // MARK: Controls

    private var reduceMotion: Bool {
        UIAccessibility.isReduceMotionEnabled
    }

    private func animated(_ animation: Animation, _ change: () -> Void) {
        withAnimation(Motion.animation(animation, reduceMotion: reduceMotion), change)
    }

    private func setControlsVisible(_ isVisible: Bool) {
        if !isVisible {
            hideControlsWorkItem?.cancel()
        }
        guard controlsVisible != isVisible else { return }
        animated(Motion.controls) { controlsVisible = isVisible }
        if !isVisible {
            isShowingTabs = false
            finishAutoScroll(commit: false)
        }
    }

    func showControls(temporarily: Bool) {
        pauseScreen.registerInteraction()
        guard !session.nextEpisodePresentation.isPresented, !session.sleepTimer.isPromptPresented else { return }
        setControlsVisible(true)
        if temporarily, !isScrubbing {
            scheduleControlsHide()
        } else {
            hideControlsWorkItem?.cancel()
        }
    }

    private func scheduleControlsHide() {
        hideControlsWorkItem?.cancel()
        // The controls stay up for the whole pause, until the pause screen takes their place.
        guard settingsPanel == nil, adjustmentBar == nil, !playerController.isPaused,
              !isScrubbing, !isMenuPresented, !isShowingTabs
        else { return }

        let workItem = DispatchWorkItem { [weak self] in self?.setControlsVisible(false) }
        hideControlsWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.controlsHideDelay, execute: workItem)
    }

    private func handlePauseChange(isPaused: Bool) {
        isResuming = false
        // A scrub keeps the controls up, so none may outlast the pause.
        if !isPaused, scrub.isActive {
            cancelScrub()
        }
        if isPaused {
            guard !pauseScreen.isPresented, !isShowingLiveChannels, adjustmentBar != .zoom else { return }
            showControls(temporarily: false)
        } else if controlsVisible {
            scheduleControlsHide()
        }
    }

    /// Keeps the controls on screen while the user moves around in them.
    func registerInteraction() {
        showControls(temporarily: true)
    }

    func setMenuPresented(_ isPresented: Bool) {
        isMenuPresented = isPresented
        if isPresented {
            hideControlsWorkItem?.cancel()
        } else {
            scheduleControlsHide()
        }
    }

    var canShowTabs: Bool {
        viewModel.media != nil && !viewModel.isLivePlayback
    }

    var showsQueueTab: Bool {
        viewModel.hasNavigableQueue && viewModel.artworkServices != nil
    }

    var tabs: [PlayerInfoTab] {
        guard canShowTabs else { return [] }
        var tabs: [PlayerInfoTab] = [.info]
        if viewModel.chapters.count >= 2 {
            tabs.append(.chapters)
        }
        if showsQueueTab {
            tabs.append(.queue)
        }
        return tabs
    }

    func setTabsPresented(_ isPresented: Bool) {
        guard isShowingTabs != isPresented, !isPresented || canShowTabs else { return }
        isShowingTabs = isPresented
        if isPresented {
            showControls(temporarily: false)
        } else {
            showControls(temporarily: true)
        }
    }

    private func hideTabs() {
        setTabsPresented(false)
    }

    // MARK: Remote

    func togglePlayPause() {
        if autoScroll != nil {
            finishAutoScroll(commit: true)
            return
        }
        if session.sleepTimer.isPromptPresented {
            session.sleepTimer.pauseNow()
            return
        }
        if session.nextEpisodePresentation.isPresented {
            session.playNextEpisode()
            return
        }
        if scrub.isActive {
            commitScrub(resuming: true)
            return
        }
        isResuming = playerController.isPaused && !isResuming
        playerController.togglePlayback()
        // The zoom bar keeps the picture clear, and its open bar would keep the controls from hiding again.
        if adjustmentBar == .zoom {
            pauseScreen.registerInteraction()
            return
        }
        showControls(temporarily: true)
    }

    /// Back closes whatever is on top: the fast forward, a scrub, a prompt or panel, the tabs, then the controls,
    /// and finally the player.
    func handleBack() {
        if autoScroll != nil {
            finishAutoScroll(commit: false)
        } else if scrub.isActive {
            cancelScrub()
        } else if dismissPauseScreen() {
            return
        } else if session.sleepTimer.isPromptPresented {
            session.sleepTimer.continueAfterPrompt()
        } else if adjustmentBar != nil {
            closeAdjustmentBar()
        } else if settingsPanel != nil {
            closeSettingsPanel()
        } else if isShowingLiveChannels {
            isShowingLiveChannels = false
            showControls(temporarily: true)
        } else if session.nextEpisodePresentation.isPresented {
            session.nextEpisodePresentation.cancel()
            session.close()
        } else if isShowingTabs {
            hideTabs()
        } else if controlsVisible {
            setControlsVisible(false)
        } else {
            session.close(leavingSharePlay: true)
        }
    }

    /// A click while the controls are hidden.
    func handleHiddenControlsClick() {
        let result = PlayerCenterClickResult.resolve(
            setting: settings.centerClickAction,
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
            resume()
        case .togglePlayPause:
            togglePlayPause()
        case .showControls:
            showControls(temporarily: true)
        }
    }

    /// Up shows the controls and down opens the tabs, while the controls are hidden.
    func handleHiddenControlsMove(up: Bool) {
        guard !session.nextEpisodePresentation.isPresented, !dismissPauseScreen() else { return }
        if up {
            showControls(temporarily: true)
        } else if canShowTabs {
            setTabsPresented(true)
        } else {
            showControls(temporarily: true)
        }
    }

    func toggleControlsFromTap() {
        guard controlsVisible else {
            handleHiddenControlsMove(up: true)
            return
        }
        guard !isShowingTabs, !isMenuPresented, settingsPanel == nil, adjustmentBar == nil, !scrub.isActive,
              autoScroll == nil
        else { return }
        setControlsVisible(false)
    }

    /// Returns whether the pause screen was visible, in which case the input only dismisses it.
    func dismissPauseScreen() -> Bool {
        guard pauseScreen.registerInteraction() else { return false }
        showControls(temporarily: true)
        return true
    }

    /// Starts following a left or right press. Returns false when a running fast forward took the press to change
    /// its speed, so it must not also jump or step.
    func beginArrowPress(forward: Bool) -> Bool {
        if autoScroll != nil {
            autoScroll?.press(forward: forward)
            return false
        }
        arrowPressOrigin = playerController.seekOrigin
        arrowPressStart = isScrubbing ? timelinePosition : playerController.seekOrigin
        arrowHoldWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in self?.handleArrowHold(forward: forward) }
        arrowHoldWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.arrowHoldDelay, execute: workItem)
        return true
    }

    func endArrowPress() {
        arrowHoldWorkItem?.cancel()
        arrowHoldWorkItem = nil
    }

    /// A left or right press while the controls are hidden jumps without showing them.
    func quickSeek(forward: Bool) {
        guard !session.nextEpisodePresentation.isPresented, !dismissPauseScreen() else { return }
        let seconds = forward ? seekForwardInterval : -seekBackwardInterval
        let origin = playerController.seekOrigin
        playerController.seek(by: seconds)
        showSeekFeedback(.next(
            after: seekFeedback,
            forward: seconds > 0,
            origin: origin,
            target: playerController.seekOrigin,
        ))
    }

    /// A left or right press on the timeline during playback.
    func jump(forward: Bool) {
        playerController.seek(by: forward ? seekForwardInterval : -seekBackwardInterval)
        showControls(temporarily: true)
        jumpWorkItem?.cancel()
        animated(Motion.crossfade) { jumpDirection = forward }
        let workItem = DispatchWorkItem { [weak self] in
            self?.animated(Motion.crossfade) { self?.jumpDirection = nil }
        }
        jumpWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: workItem)
    }

    var seekBackwardInterval: Double {
        Double(settings.seekBackwardSeconds)
    }

    var seekForwardInterval: Double {
        Double(settings.seekForwardSeconds)
    }

    // MARK: Scrubbing

    /// The upper end of the timeline, which a scrub cannot pass.
    var timelineUpperBound: Double {
        max(viewModel.duration ?? 0, timelinePosition, viewModel.position, 1)
    }

    /// About 300 presses across the video.
    var scrubStepSize: Double {
        guard let duration = viewModel.duration else { return 10 }
        return min(max(duration / 300, 5), 60)
    }

    var isScrubActive: Bool {
        scrub.isActive
    }

    /// As in the system player, the timeline only scrubs while paused.
    var canScrub: Bool {
        scrub.isActive || playerController.isPaused && !isResuming
    }

    private func resume() {
        isResuming = playerController.isPaused
        playerController.resume()
    }

    private func beginScrubIfNeeded() {
        guard scrub.begin(at: timelinePosition) else { return }
        timelinePosition = viewModel.position
        session.isScrubbing = true
        playerController.beginScrubPreviewing(at: timelinePosition)
        animated(Motion.crossfade) { scrubOrigin = timelinePosition }
        hideControlsWorkItem?.cancel()
        setControlsVisible(true)
    }

    func scrubStep(forward: Bool) {
        guard autoScroll == nil else { return }
        beginScrubIfNeeded()
        timelinePosition = scrub.step(
            from: timelinePosition,
            forward: forward,
            stepSize: scrubStepSize,
            upperBound: timelineUpperBound,
        )
    }

    /// Follows a swipe on the touch surface: `fraction` is how far it went across the surface.
    func scrubPan(fraction: Double) {
        guard autoScroll == nil, !ignoresPan else { return }
        if panStartPosition == nil {
            beginScrubIfNeeded()
            panStartPosition = timelinePosition
        }
        guard let panStartPosition else { return }
        let upperBound = timelineUpperBound
        timelinePosition = min(max(panStartPosition + fraction * upperBound * Self.swipeSpan, 0), upperBound)
    }

    /// The playhead stays where the swipe left it, previewing, until a click commits it.
    func endScrubPan() {
        panStartPosition = nil
        ignoresPan = false
    }

    private func releasePan() {
        ignoresPan = panStartPosition != nil
        panStartPosition = nil
    }

    /// Like the system player, confirming a scrub made while paused resumes playback.
    func commitScrub(resuming: Bool) {
        guard scrub.commit() else { return }
        releasePan()
        session.isScrubbing = false
        animated(Motion.crossfade) { scrubOrigin = nil }
        playerController.endScrubPreviewing()
        session.seek(to: timelinePosition)
        if resuming, playerController.isPaused {
            togglePlayPause()
        } else {
            scheduleControlsHide()
        }
    }

    func cancelScrub() {
        guard scrub.cancel() != nil else { return }
        releasePan()
        session.isScrubbing = false
        animated(Motion.crossfade) { scrubOrigin = nil }
        playerController.endScrubPreviewing()
        timelinePosition = viewModel.position
        scheduleControlsHide()
    }

    // MARK: Fast forward

    private var canAutoScroll: Bool {
        !viewModel.isLivePlayback
            && (viewModel.duration ?? 0) > 0
            && settingsPanel == nil
            && adjustmentBar == nil
            && !isShowingTabs
            && !isMenuPresented
            && !isShowingLiveChannels
            && !session.nextEpisodePresentation.isPresented
            && !session.sleepTimer.isPromptPresented
    }

    /// The press that started the hold already jumped or stepped; the fast forward starts from before it.
    private func handleArrowHold(forward: Bool) {
        guard autoScroll == nil, canAutoScroll else { return }
        let origin = arrowPressOrigin ?? playerController.seekOrigin
        let start = arrowPressStart ?? origin
        seekFeedbackWorkItem?.cancel()
        seekFeedback = nil
        playerController.pause()
        // The fast forward takes over a scrub the first press started.
        scrub = PlayerScrubSession()
        panStartPosition = nil
        if !isScrubbing {
            session.isScrubbing = true
            playerController.beginScrubPreviewing(at: start)
        }
        timelinePosition = start
        autoScroll = PlayerAutoScroll(origin: origin, forward: forward)
        scrubOrigin = origin
        showControls(temporarily: false)
        autoScrollTask?.cancel()
        autoScrollTask = Task { [weak self] in await self?.runAutoScroll() }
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
            timelinePosition = autoScroll.advance(timelinePosition, by: elapsed, upperBound: duration)
            last = now
        }
    }

    /// Plays from the reached position, or from where the fast forward started when cancelled.
    func finishAutoScroll(commit: Bool) {
        guard let autoScroll else { return }
        endAutoScrollSession()
        let target = commit ? timelinePosition : autoScroll.origin
        session.seek(to: target)
        timelinePosition = target
        resume()
    }

    private func endAutoScrollSession() {
        autoScroll = nil
        autoScrollTask?.cancel()
        autoScrollTask = nil
        arrowPressOrigin = nil
        arrowPressStart = nil
        scrubOrigin = nil
        session.isScrubbing = false
        playerController.endScrubPreviewing()
    }

    // MARK: Navigation in the item

    func restartFromBeginning() {
        session.seek(to: 0)
        timelinePosition = 0
        if playerController.isPaused {
            resume()
        }
        hideTabs()
    }

    func selectChapter(_ chapter: MediaChapter) {
        session.seek(to: chapter.startTime)
        timelinePosition = chapter.startTime
        hideTabs()
    }

    func selectQueueItem(at index: Int) {
        hideTabs()
        session.playQueueItem(at: index)
    }

    func skipMarker(to marker: SkipSegment) {
        session.seek(to: marker.endTime)
        timelinePosition = marker.endTime
        showControls(temporarily: true)
    }

    func goLive() {
        playerController.seekToLiveEdge()
    }

    func showLiveChannels() {
        setControlsVisible(false)
        isShowingLiveChannels = true
    }

    func selectLiveChannel(at index: Int) {
        isShowingLiveChannels = false
        session.switchLiveChannel(to: index)
    }

    func liveChannelsDidClose() {
        guard isShowingLiveChannels else { return }
        isShowingLiveChannels = false
        buttonFocusRequest += 1
        showControls(temporarily: true)
    }

    // MARK: Panels

    func openSubtitleSearch() {
        hideControlsWorkItem?.cancel()
        isSearchingSubtitles = true
        animated(Motion.panel) { controlsVisible = false }
    }

    func subtitleSearchDidClose() {
        isSearchingSubtitles = false
        session.refreshTracks()
        buttonFocusRequest += 1
        showControls(temporarily: true)
    }

    func openSettingsPanel(_ panel: PlayerSettingsPanel) {
        hideControlsWorkItem?.cancel()
        animated(Motion.panel) {
            settingsPanel = panel
            controlsVisible = false
        }
    }

    func closeSettingsPanel() {
        animated(Motion.panel) { settingsPanel = nil }
        buttonFocusRequest += 1
        showControls(temporarily: true)
    }

    private func openOffsetBar(_ kind: PlaybackOffsetKind) {
        settingsPanel = nil
        hideControlsWorkItem?.cancel()
        animated(Motion.panel) {
            adjustmentBar = .offset(kind)
            controlsVisible = true
        }
    }

    /// Hides the controls so the whole picture shows while the zoom changes.
    private func openZoomBar() {
        settingsPanel = nil
        hideControlsWorkItem?.cancel()
        animated(Motion.panel) {
            adjustmentBar = .zoom
            controlsVisible = false
        }
    }

    /// Audio writes the device-wide preference, subtitles stay in the session.
    func setPlaybackOffset(_ kind: PlaybackOffsetKind, milliseconds: Int) {
        switch kind {
        case .audio:
            playerController.setAudioDelay(milliseconds: milliseconds)
            settingsManager.setAudioDelayMilliseconds(playerController.audioDelayMilliseconds)
        case .subtitles:
            playerController.setSubtitleDelay(milliseconds: milliseconds)
        }
    }

    /// Kept for the session until the zoom bar closes, which saves fit or fill as the preference.
    func previewVideoZoom(_ zoom: VideoZoom) {
        animated(Motion.focus) { playerController.setVideoZoom(zoom) }
    }

    func closeAdjustmentBar() {
        if case .offset = adjustmentBar {
            playerController.commitAudioDelay()
        } else if let mode = playerController.videoZoom.persistedMode {
            settingsManager.setVideoScaleMode(mode)
        }
        animated(Motion.panel) { adjustmentBar = nil }
        buttonFocusRequest += 1
        showControls(temporarily: true)
    }

    // MARK: Feedback

    func showFeedback(_ message: String, systemImage: String? = nil, duration: TimeInterval = 2.5) {
        feedbackWorkItem?.cancel()
        animated(Motion.crossfade) { feedback = PlayerFeedback(message: message, systemImage: systemImage) }
        let workItem = DispatchWorkItem { [weak self] in
            self?.animated(Motion.crossfade) { self?.feedback = nil }
        }
        feedbackWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: workItem)
    }

    private func showSeekFeedback(_ feedback: SeekFeedback) {
        seekFeedbackWorkItem?.cancel()
        seekFeedback = feedback
        let workItem = DispatchWorkItem { [weak self] in
            self?.animated(Motion.crossfade) { self?.seekFeedback = nil }
        }
        seekFeedbackWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.seekFeedbackDelay, execute: workItem)
    }

    // MARK: Pause screen

    private var isPauseScreenEligible: Bool {
        settings.showInfoWhenPaused
            && playerController.isPaused
            && !playerController.isBuffering
            && viewModel.media != nil
            && !isScrubbing
            && !isVoiceOverEnabled
            && !isSearchingSubtitles
            && settingsPanel == nil
            && !isShowingTabs
            && !isMenuPresented
            && adjustmentBar == nil
            && viewModel.activeSkipMarker == nil
            && !session.nextEpisodePresentation.isPresented
            && !session.sleepTimer.isPromptPresented
            && !session.isRecoveringServerAccess
            && session.alert == nil
            && viewModel.launchNotice == nil
    }

    // MARK: Video

    var videoFillScale: Double {
        VideoZoom.fillScale(
            video: playerController.displayVideoSize ?? playerController.sourceVideoSize,
            container: videoAreaSize,
        )
    }

    var videoZoomScale: Double {
        playerController.videoZoom.scale(fillScale: videoFillScale)
    }

    private func selectVideoZoom(_ zoom: VideoZoom) {
        animated(Motion.focus) { playerController.setVideoZoom(zoom) }
        if let mode = zoom.persistedMode {
            settingsManager.setVideoScaleMode(mode)
        }
    }

    var subtitleAppearanceAvailability: SubtitleAppearanceAvailability {
        playerController.subtitleAppearanceAvailability(burnsSubtitles: viewModel.burnsSubtitles)
    }

    var subtitleControlsInset: CGFloat {
        // The controls are hidden behind the settings panel, and would misrepresent the subtitle position.
        guard controlsVisible, settingsPanel != .subtitleAppearance else { return 0 }
        return isShowingTabs ? PlayerControlsMetrics.expandedSubtitleInset : PlayerControlsMetrics.subtitleInset
    }

    var timelineSkipSegments: [SkipSegment] {
        settings.showSkipSegmentsOnTimeline ? viewModel.markers : []
    }

    // MARK: Menus

    func sections(for menu: PlayerMenuKind) -> [PlayerMenuSection] {
        switch menu {
        case .subtitles: subtitlesMenu
        case .audio: audioMenu
        case .record: recordMenu
        case .more: moreMenu
        }
    }

    private var subtitlesMenu: [PlayerMenuSection] {
        PlayerMenus.subtitles(PlayerMenus.Subtitles(
            tracks: session.settingsSubtitleTracks,
            selectedTrackID: session.selectedSubtitleTrackID,
            canSearch: viewModel.canSearchSubtitles,
            canResetTrackSelections: viewModel.canResetRememberedTrackSelections,
            sync: playerController.offsetMenuItem(.subtitles, burnsSubtitles: viewModel.burnsSubtitles),
            appearance: subtitleAppearanceAvailability,
            onSelect: { [session] in session.selectSubtitleTrack($0) },
            onSearch: { [weak self] in self?.openSubtitleSearch() },
            onResetTrackSelections: { [viewModel] in viewModel.resetRememberedTrackSelections() },
            onSync: { [weak self] in self?.openOffsetBar($0) },
            onAppearance: { [weak self] in self?.openSettingsPanel(.subtitleAppearance) },
        ))
    }

    private var audioMenu: [PlayerMenuSection] {
        PlayerMenus.audio(PlayerMenus.Audio(
            tracks: session.settingsAudioTracks,
            selectedTrackID: session.selectedAudioTrackID,
            nightMode: settings.nightMode,
            dialogueBoost: settings.dialogueBoost,
            isAudioShapingAvailable: playerController.isAudioShapingAvailable,
            sync: playerController.offsetMenuItem(.audio, burnsSubtitles: viewModel.burnsSubtitles),
            onSelect: { [session] in session.selectAudioTrack($0) },
            onToggleNightMode: { [weak self] in
                guard let self else { return }
                session.setNightMode(!settings.nightMode)
            },
            onSelectDialogueBoost: { [session] in session.selectDialogueBoost($0) },
            onSync: { [weak self] in self?.openOffsetBar($0) },
        ))
    }

    private var recordMenu: [PlayerMenuSection] {
        let recording = viewModel.liveRecordingState
        return PlayerMenus.record(
            actions: recording?.actions ?? [],
            isSubmitting: recording?.isSubmitting ?? false,
            onAction: { [weak self] in self?.liveRecordingRequest = $0 },
        )
    }

    private var moreMenu: [PlayerMenuSection] {
        let sleepTimer = session.sleepTimer
        return PlayerMenus.more(PlayerMenus.More(
            isLive: viewModel.isLivePlayback,
            playbackRate: session.playbackRate,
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
            showsStatistics: showsStatistics,
            canSwitchPreviousChannel: viewModel.canSwitchToPreviousLiveChannel,
            canSwitchNextChannel: viewModel.canSwitchToNextLiveChannel,
            canRestart: PlayerRestartButton.isAvailable(at: viewModel.position),
            onSelectRate: { [weak self] in
                self?.session.setPlaybackRate($0)
                self?.showControls(temporarily: true)
            },
            onSelectQuality: { [session] in session.selectQuality($0) },
            onSelectVersion: { [weak self] in self?.selectVersion($0) },
            onSelectZoom: { [weak self] in self?.selectVideoZoom($0) },
            onCustomZoom: { [weak self] in self?.openZoomBar() },
            onSelectSleepTimer: { [weak self] in self?.selectSleepTimer($0) },
            onExtendSleepTimer: { sleepTimer.extend() },
            onToggleStatistics: { [weak self] in self?.showsStatistics.toggle() },
            onPreviousChannel: { [session] in session.switchLiveChannel(by: -1) },
            onNextChannel: { [session] in session.switchLiveChannel(by: 1) },
            onRestart: { [weak self] in self?.restartFromBeginning() },
        ))
    }

    private func selectSleepTimer(_ mode: SleepTimerMode?) {
        session.selectSleepTimer(mode)
        if mode != nil {
            settingsPanel = nil
            showControls(temporarily: true)
        }
    }

    private func selectVersion(_ versionID: String) {
        guard versionID != viewModel.currentVersionID else { return }
        settingsPanel = nil
        session.selectVersion(versionID)
    }
}
