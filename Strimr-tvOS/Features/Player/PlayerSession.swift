import SwiftUI

enum PlayerSessionEvent {
    case loadStarted
    case mediaLoaded
    case itemWillChange
    case feedback(String, systemImage: String?, duration: TimeInterval)
}

enum PlayerSessionAlert: Equatable {
    case termination(String)
    case subtitleSearchFailed(String)
    case serverRecovery(MediaServerAccessRecoveryError)
    case qualityNotice(String)

    enum Kind {
        case termination
        case subtitleSearchFailed
        case serverRecovery
        case qualityNotice
    }

    var kind: Kind {
        switch self {
        case .termination: .termination
        case .subtitleSearchFailed: .subtitleSearchFailed
        case .serverRecovery: .serverRecovery
        case .qualityNotice: .qualityNotice
        }
    }
}

@MainActor
@Observable
final class PlayerSession: ChangeObserving {
    private(set) var viewModel: PlayerViewModel
    let playerController = PlayerController()
    let sleepTimer = SleepTimer()
    let nextEpisodePresentation = NextEpisodePresentation()

    private(set) var playbackRate: Float = 1.0
    private(set) var audioTracks: [PlayerTrack] = []
    private(set) var subtitleTracks: [PlayerTrack] = []
    private(set) var settingsAudioTracks: [PlaybackSettingsTrack] = []
    private(set) var settingsSubtitleTracks: [PlaybackSettingsTrack] = []
    private(set) var selectedAudioTrackID: Int?
    private(set) var selectedSubtitleTrackID: Int?
    private(set) var isRecoveringServerAccess = false
    var automaticSubtitleToast: Toast?
    var alert: PlayerSessionAlert?
    /// Set by the controls: position updates and automatic skips wait while the user scrubs.
    var isScrubbing = false

    @ObservationIgnored var onEvent: ((PlayerSessionEvent) -> Void)?

    @ObservationIgnored private let settingsManager: SettingsManager
    @ObservationIgnored private let sharePlayCoordinator: SharePlayCoordinator
    @ObservationIgnored private let sessionManager: SessionManager
    @ObservationIgnored private let onClose: () -> Void

    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var hasReportedStop = false
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var subtitleSearchTask: Task<Void, Never>?
    @ObservationIgnored private var observers: [Task<Void, Never>] = []
    @ObservationIgnored private var automaticSubtitleSearchKey: String?
    @ObservationIgnored private var pendingRecoveryAudioProviderStreamID: Int?
    @ObservationIgnored private var pendingRecoverySubtitleProviderStreamID: Int?
    @ObservationIgnored private var pendingRecoveryAudioTrackID: Int?
    @ObservationIgnored private var pendingRecoverySubtitleTrackID: Int?
    @ObservationIgnored private var shouldRestoreTracksAfterLoad = false
    @ObservationIgnored private var appliedPreferredAudio = false
    @ObservationIgnored private var appliedPreferredSubtitle = false
    @ObservationIgnored private var appliedResumeOffset = false
    @ObservationIgnored private var awaitingMediaLoad = false
    @ObservationIgnored private var activePlaybackURL: URL?
    @ObservationIgnored private var needsPlaybackReloadAfterBackground = false
    @ObservationIgnored private var backgroundPlaybackPosition: Double?
    @ObservationIgnored private var wasPlayingBeforeBackground = false
    @ObservationIgnored private var shouldResumeAfterMediaLoad = false
    @ObservationIgnored private var shouldPauseAfterMediaLoad = false
    @ObservationIgnored private var lastReloadedServerAccessGeneration = -1

    init(
        viewModel: PlayerViewModel,
        settingsManager: SettingsManager,
        sharePlayCoordinator: SharePlayCoordinator,
        sessionManager: SessionManager,
        onClose: @escaping () -> Void,
    ) {
        self.viewModel = viewModel
        self.settingsManager = settingsManager
        self.sharePlayCoordinator = sharePlayCoordinator
        self.sessionManager = sessionManager
        self.onClose = onClose
    }

    var isSharePlay: Bool {
        sharePlayCoordinator.isInSession
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        playerController.onMediaLoaded = { [weak self] in self?.handleMediaLoaded() }
        playerController.onLiveDemuxFailure = { [weak self] in self?.fallBackToServerTranscode(after: $0) }
        playerController.onPlaybackEnded = { [weak self] in self?.handlePlaybackEnded() }
        playerController.onPartChangeRequested = { [weak self] in self?.openPart(at: $0) }
        configureSleepTimer()
        playbackRate = viewModel.initialPlaybackRate(settings: settingsManager.playback, isSharePlay: isSharePlay)
        playerController.setPlaybackRate(playbackRate)
        if isSharePlay {
            sharePlayCoordinator.attachPlayer(playerController, ratingKey: viewModel.currentRatingKey)
        }
        startPlaybackIfNeeded(url: viewModel.playbackURL)
        startObserving()
        loadTask = Task { [weak self] in
            guard let self else { return }
            viewModel.liveRoutePreference = settingsManager.playback.transcodeLiveTV ? .serverTranscode : .automatic
            await viewModel.load(quality: settingsManager.playback.qualityPreset)
        }
    }

    func stop() {
        reportStop()
        subtitleSearchTask?.cancel()
        nextEpisodePresentation.cancel()
        sleepTimer.cancel()
        playerController.stop()
        if isSharePlay {
            sharePlayCoordinator.leave()
        }
        sharePlayCoordinator.detachPlayer(playerController)
    }

    func close(leavingSharePlay: Bool = false) {
        if leavingSharePlay, isSharePlay {
            sharePlayCoordinator.leave()
        }
        // The screens below reload when the player starts to close, before `stop()`.
        reportStop()
        onClose()
    }

    private func reportStop() {
        guard !hasReportedStop else { return }
        hasReportedStop = true
        loadTask?.cancel()
        observers.forEach { $0.cancel() }
        observers = []
        viewModel.handleStop()
    }

    func handleScenePhase(_ scenePhase: ScenePhase) {
        switch scenePhase {
        case .background:
            preparePlaybackForBackground()
        case .active:
            reloadPlaybackAfterBackgroundIfNeeded()
        default:
            break
        }
    }

    private func startObserving() {
        observe({ $0.viewModel.playbackURL }) { $0.startPlaybackIfNeeded(url: $1) }
        observe({ $0.playerController.isPaused }) { session, isPaused in
            session.syncPlaybackState()
            session.sleepTimer.handlePlaybackStateChange(isPaused: isPaused)
        }
        observe({ $0.playerController.isBuffering }) { session, _ in session.syncPlaybackState() }
        observe({ $0.playerController.position }) { $0.handlePosition($1) }
        observe({ $0.playerController.duration }) { $0.viewModel.handlePlaybackDuration($1) }
        observe({ $0.playerController.bufferedAhead }) { $0.viewModel.handleBufferedAhead($1) }
        observe({ $0.playerController.errorMessage }) { session, message in
            guard let message else { return }
            Task { await session.handlePlaybackError(message) }
        }
        observe({ $0.viewModel.terminationMessage }) { session, message in
            guard let message else { return }
            session.showPlaybackError(message)
        }
        observe({ $0.viewModel.serverAccessGeneration }) { session, generation in
            Task { await session.reloadPlaybackAfterServerAccessChange(generation) }
        }
        observe({ $0.viewModel.serverAccessRecoveryError }) { session, error in
            guard let error else { return }
            session.presentServerRecoveryError(error)
        }
        observe(initial: true, { $0.viewModel.media?.metadataRatingKey }) { session, context in
            session.playerController.prepareVideoZoom(
                for: context,
                persistedMode: session.settingsManager.playback.videoScaleMode,
            )
        }
        observe({ $0.sharePlayCoordinator.activityChangeID }) { session, _ in
            guard let activity = session.sharePlayCoordinator.activity,
                  activity.ratingKey != session.viewModel.currentRatingKey
            else { return }
            Task { await session.startPlayback(for: activity) }
        }
        observe({ $0.sharePlayCoordinator.isInSession }) { session, isInSession in
            if isInSession {
                session.sleepTimer.cancel()
            }
        }
    }

    private func observe<Value: Equatable & Sendable>(
        initial: Bool = false,
        _ value: @escaping @MainActor (PlayerSession) -> Value,
        onChange: @escaping @MainActor (PlayerSession, Value) -> Void,
    ) {
        observers.append(observeChanges(initial: initial, of: value, perform: onChange))
    }

    private func startPlaybackIfNeeded(url: URL?) {
        guard let url, activePlaybackURL != url else { return }
        let startPosition = sharePlayCoordinator.activity?.initialPosition
            ?? (viewModel.shouldResumeFromOffset ? viewModel.resumePosition : nil)
        startPlayback(url: url, startPosition: startPosition, resetTrackSelection: true)
    }

    private func startPlayback(
        url: URL,
        startPosition: Double?,
        resetTrackSelection: Bool,
        shouldResumeAfterLoad: Bool = false,
        shouldPauseAfterLoad: Bool = false,
    ) {
        activePlaybackURL = url
        if resetTrackSelection {
            appliedPreferredAudio = false
            appliedPreferredSubtitle = false
            selectedAudioTrackID = nil
            selectedSubtitleTrackID = nil
            pendingRecoveryAudioProviderStreamID = nil
            pendingRecoverySubtitleProviderStreamID = nil
            pendingRecoveryAudioTrackID = nil
            pendingRecoverySubtitleTrackID = nil
            shouldRestoreTracksAfterLoad = false
        }
        appliedResumeOffset = startPosition != nil
        awaitingMediaLoad = true
        let preferredAudioTrackID: Int? = if !resetTrackSelection, shouldRestoreTracksAfterLoad,
                                             !viewModel.isTranscoding
        {
            pendingRecoveryAudioProviderStreamID.flatMap {
                viewModel.ffIndex(forProviderStreamID: $0)
            } ?? pendingRecoveryAudioTrackID ?? viewModel.preferredAudioStreamFFIndex
        } else {
            viewModel.preferredAudioStreamFFIndex
        }
        let playback = settingsManager.playback
        playerController.load(
            url: url,
            httpHeaders: viewModel.playbackHTTPHeaders,
            startPosition: startPosition,
            preferredAudioTrackID: preferredAudioTrackID,
            losslessAudio: playback.losslessAudio,
            readAhead: playback.readAhead,
            spatialAudioLayout: playback.spatialAudioLayout,
            styledASSSubtitles: playback.styledASSSubtitles,
            mediaIdentifier: viewModel.media?.id ?? url.lastPathComponent,
            providerStreamIDsByFFIndex: viewModel.providerStreamIDsByFFIndex(),
            externalSubtitles: viewModel.externalSubtitleTracks(),
            scrubThumbnailSource: viewModel.scrubThumbnailSource,
            partTimeline: viewModel.partTimeline,
            showsScrubThumbnailPreviews: playback.showScrubThumbnailPreviews,
            generatesMissingScrubThumbnailPreviews: playback.generateMissingScrubThumbnailPreviews,
            showsSubtitlesOnSkipBack: playback.showSubtitlesOnSkipBack && !viewModel.isTranscoding,
            live: viewModel.liveLoadOptions(routesAudioToAirPlay: LiveLoadOptions.routesAudioToAirPlay),
            audioDelayMilliseconds: playback.audioDelayMilliseconds,
            audioShaping: playback.audioShaping,
            autoplay: !isSharePlay,
            nowPlaying: viewModel.nowPlayingItem(settings: playback),
        )
        playerController.setPlaybackRate(playbackRate)
        shouldResumeAfterMediaLoad = shouldResumeAfterLoad
        shouldPauseAfterMediaLoad = shouldPauseAfterLoad
        onEvent?(.loadStarted)
    }

    private func handleMediaLoaded() {
        guard awaitingMediaLoad else { return }
        awaitingMediaLoad = false
        viewModel.confirmLiveChannelSwitch()
        refreshTracks()
        startAutomaticSubtitleSearch(key: viewModel.currentRatingKey)
        if isSharePlay {
            sharePlayCoordinator.playerDidLoad(ratingKey: viewModel.currentRatingKey)
        }
        applyResumeOffsetIfNeeded()
        if shouldPauseAfterMediaLoad {
            shouldPauseAfterMediaLoad = false
            shouldResumeAfterMediaLoad = false
            playerController.pause()
        } else if shouldResumeAfterMediaLoad {
            shouldResumeAfterMediaLoad = false
            playerController.resume()
        }
        onEvent?(.mediaLoaded)
    }

    private func applyResumeOffsetIfNeeded() {
        guard !isSharePlay, viewModel.shouldResumeFromOffset, !appliedResumeOffset,
              let offset = viewModel.resumePosition, offset > 0 else { return }
        appliedResumeOffset = true
        playerController.seek(to: offset)
    }

    private func syncPlaybackState() {
        viewModel.handlePlaybackState(isPaused: playerController.isPaused, isBuffering: playerController.isBuffering)
    }

    private func handlePosition(_ position: Double) {
        viewModel.handlePlaybackPosition(position, isScrubbing: isScrubbing)
        handleAutomaticMarkerSkipIfNeeded()
        sleepTimer.handlePosition(
            position,
            duration: playerController.duration ?? viewModel.duration,
            chapters: viewModel.chapters,
        )
    }

    func seek(to position: Double) {
        playerController.seek(to: position)
        viewModel.position = position
    }

    func setPlaybackRate(_ rate: Float) {
        playbackRate = rate
        playerController.setPlaybackRate(rate)
    }

    func selectQuality(_ quality: TranscodeQualityPreset, force: Bool = false) {
        guard force || quality != viewModel.selectedQuality else { return }
        let position = max(playerController.position, viewModel.position)
        let wasPaused = playerController.isPaused
        Task {
            do {
                let url = try await viewModel.changeQuality(to: quality, force: force)
                activePlaybackURL = nil
                startPlayback(
                    url: url,
                    startPosition: position,
                    resetTrackSelection: true,
                    shouldResumeAfterLoad: !wasPaused,
                    shouldPauseAfterLoad: wasPaused,
                )
                showQualityFallbackNotice()
            } catch {
                guard !Task.isCancelled, !error.isCancellation else { return }
                ErrorReporter.capture(error)
                alert = .qualityNotice(error.localizedDescription)
            }
        }
    }

    func selectVersion(_ versionID: String) {
        guard versionID != viewModel.currentVersionID else { return }
        let position = max(playerController.position, viewModel.position)
        let wasPaused = playerController.isPaused
        Task {
            do {
                let result = try await viewModel.changeVersion(to: versionID, from: position)
                activePlaybackURL = nil
                startPlayback(
                    url: result.url,
                    startPosition: result.position,
                    resetTrackSelection: true,
                    shouldResumeAfterLoad: !wasPaused,
                    shouldPauseAfterLoad: wasPaused,
                )
                showQualityFallbackNotice()
            } catch {
                guard !Task.isCancelled, !error.isCancellation else { return }
                ErrorReporter.capture(error)
                alert = .qualityNotice(error.localizedDescription)
            }
        }
    }

    private func showQualityFallbackNotice() {
        if let message = viewModel.qualityFallbackMessage {
            alert = .qualityNotice(message)
        }
    }

    private func openPart(at target: TimeInterval) {
        let wasPaused = playerController.isPaused
        Task {
            do {
                guard let result = try await viewModel.openPart(containing: target) else { return }
                activePlaybackURL = nil
                startPlayback(
                    url: result.url,
                    startPosition: result.position,
                    resetTrackSelection: true,
                    shouldResumeAfterLoad: !wasPaused,
                    shouldPauseAfterLoad: wasPaused,
                )
            } catch {
                guard !Task.isCancelled, !error.isCancellation else { return }
                ErrorReporter.capture(error)
                playerController.cancelPartChange()
                alert = .qualityNotice(error.localizedDescription)
            }
        }
    }

    func playQueueItem(at index: Int) {
        guard let currentIndex = viewModel.queueCurrentIndex, index != currentIndex,
              let next = viewModel.makePlayerViewModel(at: index, shouldResumeFromOffset: true)
        else { return }
        Task { await startPlayback(using: next) }
    }

    func startPlayback(using next: PlayerViewModel) async {
        onEvent?(.itemWillChange)
        activePlaybackURL = nil
        viewModel = next
        await viewModel.load()
        // The observer misses a URL equal to the previous item's.
        startPlaybackIfNeeded(url: viewModel.playbackURL)
    }

    private func startPlayback(for activity: StrimrWatchActivity) async {
        do {
            let next = try await sharePlayCoordinator.playerViewModel(for: activity)
            await startPlayback(using: next)
        } catch {
            guard !Task.isCancelled, !error.isCancellation else { return }
            ErrorReporter.capture(error)
            sharePlayCoordinator.errorMessage = String(localized: "sharePlay.error.mediaUnavailable")
        }
    }

    func switchLiveChannel(by offset: Int) {
        performLiveSwitch { [viewModel] in try await viewModel.switchLiveChannel(by: offset) }
    }

    func switchLiveChannel(to index: Int) {
        performLiveSwitch { [viewModel] in try await viewModel.switchLiveChannel(to: index) }
    }

    private func performLiveSwitch(_ switching: @escaping () async throws -> URL) {
        Task {
            do {
                let url = try await switching()
                playerController.stop()
                startPlayback(url: url, startPosition: nil, resetTrackSelection: true)
            } catch {
                guard !Task.isCancelled, !error.isCancellation else { return }
                LiveTVErrorReporting.capture(error)
                showPlaybackError(String(localized: "livetv.playback.error"))
            }
        }
    }

    private func fallBackToServerTranscode(after error: Error) {
        LiveTVErrorReporting.capture(error, route: viewModel.liveRoute)
        Task {
            do {
                guard let url = try await viewModel.fallBackToServerTranscode() else {
                    showPlaybackError(String(localized: "livetv.playback.error"))
                    return
                }
                playerController.stop()
                startPlayback(url: url, startPosition: nil, resetTrackSelection: true)
            } catch {
                guard !Task.isCancelled, !error.isCancellation else { return }
                LiveTVErrorReporting.capture(error)
                showPlaybackError(String(localized: "livetv.playback.error"))
            }
        }
    }

    func refreshTracks() {
        Task {
            let tracks = viewModel.isTranscoding ? viewModel.sourcePlayerTracks() : playerController.trackList()
            let audio = tracks.filter { $0.type == .audio }
            let subtitles = tracks.filter { $0.type == .subtitle }
            audioTracks = audio
            subtitleTracks = subtitles
            settingsAudioTracks = audio.map {
                PlaybackSettingsTrack(track: $0, metadata: viewModel.trackMetadata(forID: $0.providerStreamID))
            }
            settingsSubtitleTracks = subtitles.map {
                PlaybackSettingsTrack(track: $0, metadata: viewModel.trackMetadata(forID: $0.providerStreamID))
            }

            if shouldRestoreTracksAfterLoad {
                let audioID = pendingRecoveryAudioProviderStreamID.flatMap { providerStreamID in
                    audio.first { $0.providerStreamID == providerStreamID }?.id
                } ?? pendingRecoveryAudioTrackID
                let subtitleID = pendingRecoverySubtitleProviderStreamID.flatMap { providerStreamID in
                    subtitles.first { $0.providerStreamID == providerStreamID }?.id
                } ?? pendingRecoverySubtitleTrackID
                selectedAudioTrackID = audioID
                selectedSubtitleTrackID = subtitleID
                playerController.selectAudioTrack(id: audioID)
                playerController.selectSubtitleTrack(id: subtitleID, styledASSSubtitles: styledASSSubtitles)
                pendingRecoveryAudioProviderStreamID = nil
                pendingRecoverySubtitleProviderStreamID = nil
                pendingRecoveryAudioTrackID = nil
                pendingRecoverySubtitleTrackID = nil
                shouldRestoreTracksAfterLoad = false
            } else {
                applyPreferredTracksIfNeeded(audioTracks: audio, subtitleTracks: subtitles)

                if selectedAudioTrackID == nil,
                   let activeAudio = audio.first(where: { $0.isSelected })?.id ?? audio.first?.id
                {
                    selectedAudioTrackID = activeAudio
                }

                if viewModel.preferredSubtitleSelectionIsOff {
                    selectedSubtitleTrackID = nil
                    playerController.selectSubtitleTrack(id: nil, styledASSSubtitles: styledASSSubtitles)
                } else if selectedSubtitleTrackID == nil,
                          let activeSubtitle = subtitles.first(where: { $0.isSelected })?.id
                {
                    selectedSubtitleTrackID = activeSubtitle
                }
            }
        }
    }

    private var styledASSSubtitles: Bool {
        settingsManager.playback.styledASSSubtitles
    }

    private func applyPreferredTracksIfNeeded(audioTracks: [PlayerTrack], subtitleTracks: [PlayerTrack]) {
        if !appliedPreferredAudio,
           let preferredAudioIndex = viewModel.preferredAudioStreamFFIndex,
           let track = audioTracks.first(where: { $0.ffIndex == preferredAudioIndex })
        {
            selectedAudioTrackID = track.id
            appliedPreferredAudio = true
        }

        if !appliedPreferredSubtitle,
           let preferredSubtitleStreamID = viewModel.preferredSubtitleStreamID,
           let track = subtitleTracks.first(where: { $0.providerStreamID == preferredSubtitleStreamID })
        {
            selectedSubtitleTrackID = track.id
            playerController.selectSubtitleTrack(id: track.id, styledASSSubtitles: styledASSSubtitles)
            appliedPreferredSubtitle = true
        }
    }

    func selectAudioTrack(_ id: Int?) {
        selectedAudioTrackID = id
        guard let id, let track = audioTracks.first(where: { $0.id == id }) else { return }
        Task {
            await viewModel.persistStreamSelection(for: track)
            if viewModel.isTranscoding {
                selectQuality(viewModel.selectedQuality, force: true)
            } else {
                playerController.selectAudioTrack(id: id)
            }
        }
    }

    func selectSubtitleTrack(_ id: Int?) {
        if id != selectedSubtitleTrackID {
            playerController.setSubtitleDelay(milliseconds: 0)
        }
        selectedSubtitleTrackID = id
        Task {
            let track = id.flatMap { selectedID in subtitleTracks.first(where: { $0.id == selectedID }) }
            await viewModel.persistSubtitleStreamSelection(for: track)
            if viewModel.isTranscoding {
                selectQuality(viewModel.selectedQuality, force: true)
            } else {
                playerController.selectSubtitleTrack(id: id, styledASSSubtitles: styledASSSubtitles)
            }
        }
    }

    func setNightMode(_ enabled: Bool) {
        settingsManager.setNightMode(enabled)
        playerController.setAudioShaping(settingsManager.playback.audioShaping)
    }

    func selectDialogueBoost(_ boost: DialogueBoost) {
        settingsManager.setDialogueBoost(boost)
        playerController.setAudioShaping(settingsManager.playback.audioShaping)
    }

    private func startAutomaticSubtitleSearch(key: String) {
        guard key != automaticSubtitleSearchKey else { return }
        automaticSubtitleSearchKey = key
        subtitleSearchTask?.cancel()
        subtitleSearchTask = Task { await searchMissingSubtitle() }
    }

    private func searchMissingSubtitle() async {
        guard !isSharePlay else { return }
        let searchingViewModel = viewModel
        guard let outcome = await searchingViewModel.searchMissingSubtitle(settings: settingsManager.playback),
              searchingViewModel === viewModel,
              !Task.isCancelled
        else { return }

        if case let .attached(subtitle, language) = outcome {
            do {
                try activateExternalSubtitle(subtitle)
            } catch {
                ErrorReporter.capture(error)
                automaticSubtitleToast = AutomaticSubtitleSearchOutcome.failed(language: language).toast
                return
            }
        }
        automaticSubtitleToast = outcome.toast
    }

    func handleAttachedSubtitle(_: RemoteSubtitleResult) async {
        do {
            let subtitle = try await viewModel.refreshMetadataAfterSubtitleAttachment()
            try activateExternalSubtitle(subtitle)
        } catch {
            guard !Task.isCancelled, !error.isCancellation else { return }
            ErrorReporter.capture(error)
            alert = .subtitleSearchFailed(error.localizedDescription)
        }
    }

    private func activateExternalSubtitle(_ subtitle: PlayerExternalSubtitle) throws {
        let id = try playerController.registerExternalSubtitleIfNeeded(
            subtitle,
            styledASSSubtitles: styledASSSubtitles,
        )
        playerController.setSubtitleDelay(milliseconds: 0)
        selectedSubtitleTrackID = id
        refreshTracks()
    }

    private func handleAutomaticMarkerSkipIfNeeded() {
        let playback = settingsManager.playback
        guard !isScrubbing, !isSharePlay, let marker = viewModel.automaticSkipMarker(
            autoSkipIntros: playback.autoSkipIntros,
            autoSkipCredits: playback.autoSkipCredits,
            autoSkipCommercials: playback.autoSkipCommercials,
        ) else { return }

        seek(to: marker.endTime)
        showFeedback(marker.automaticSkipConfirmation, systemImage: "forward.fill")
    }

    private func showFeedback(_ message: String, systemImage: String? = nil, duration: TimeInterval = 2.5) {
        onEvent?(.feedback(message, systemImage: systemImage, duration: duration))
    }

    private func configureSleepTimer() {
        sleepTimer.pausePlayback = { [weak self] in
            guard let self else { return }
            nextEpisodePresentation.cancelCountdown()
            wasPlayingBeforeBackground = false
            playerController.pause()
        }
        sleepTimer.isPlaybackActive = { [weak self] in
            guard let self else { return false }
            return !playerController.isPaused
                && !nextEpisodePresentation.isPresented
                && !needsPlaybackReloadAfterBackground
        }
        sleepTimer.setVolumeAttenuation = { [weak self] in self?.playerController.setVolumeAttenuation($0) }
        sleepTimer.onBoundaryPause = { [weak self] in
            self?.showFeedback(String(localized: "player.sleepTimer.pausedFeedback"), duration: 5)
        }
        if !isSharePlay {
            sleepTimer.applyDefault(settingsManager.playback.defaultSleepTimer, isLive: viewModel.isLivePlayback)
        }
    }

    func selectSleepTimer(_ mode: SleepTimerMode?) {
        guard let mode else {
            sleepTimer.cancel()
            return
        }
        sleepTimer.start(mode)
        showFeedback(String(localized: "player.sleepTimer.confirmation \(mode.title(for: viewModel.media?.type))"))
    }

    private func handlePlaybackEnded() {
        let stopsForSleepTimer = sleepTimer.consumePlaybackEnd()
        guard let media = viewModel.media else {
            close()
            return
        }

        switch media.type {
        case .movie:
            Task { await handleMovieCompletion(stopsForSleepTimer: stopsForSleepTimer) }
        case .episode:
            Task { await handleEpisodeCompletion(stopsForSleepTimer: stopsForSleepTimer) }
        default:
            if !stopsForSleepTimer {
                close()
            }
        }
    }

    private func handleEpisodeCompletion(stopsForSleepTimer: Bool) async {
        await viewModel.markPlaybackFinished()

        guard viewModel.usesCommonPlaybackQueue, let next = viewModel.makeNextPlayerViewModel() else {
            if !stopsForSleepTimer {
                close()
            }
            return
        }

        if isSharePlay, let media = next.media {
            sharePlayCoordinator.updateToNextItem(media)
            return
        }

        // The sleep timer asked to stop here: offer the next episode without counting down to it.
        let autoplay = stopsForSleepTimer ? .disabled : settingsManager.playback.nextEpisodeAutoplay
        if autoplay == .immediately {
            await startPlayback(using: next)
        } else {
            nextEpisodePresentation.present(next: next, mode: autoplay)
        }
    }

    func playNextEpisode() {
        guard let next = nextEpisodePresentation.playNow() else { return }
        Task { await startPlayback(using: next) }
    }

    private func handleMovieCompletion(stopsForSleepTimer: Bool) async {
        await viewModel.markPlaybackFinished()
        guard !stopsForSleepTimer else { return }

        guard viewModel.usesCommonPlaybackQueue, let next = viewModel.makeNextPlayerViewModel() else {
            close()
            return
        }
        if isSharePlay, let media = next.media {
            sharePlayCoordinator.updateToNextItem(media)
            return
        }
        await startPlayback(using: next)
    }

    private func preparePlaybackForBackground() {
        if viewModel.isLivePlayback {
            Task {
                if await viewModel.enterLiveBackground() {
                    close()
                }
            }
        }
        guard activePlaybackURL != nil, !needsPlaybackReloadAfterBackground else { return }

        backgroundPlaybackPosition = max(playerController.position, viewModel.position)
        wasPlayingBeforeBackground = !viewModel.isPaused
        captureTrackSelectionForReload()
        needsPlaybackReloadAfterBackground = true
        playerController.stop()
        viewModel.handlePlaybackState(isPaused: true, isBuffering: false)
    }

    private func reloadPlaybackAfterBackgroundIfNeeded() {
        viewModel.leaveLiveBackground()
        guard needsPlaybackReloadAfterBackground, let url = activePlaybackURL else { return }

        needsPlaybackReloadAfterBackground = false
        activePlaybackURL = nil
        let startPosition = backgroundPlaybackPosition ?? viewModel.position
        backgroundPlaybackPosition = nil
        startPlayback(
            url: url,
            startPosition: startPosition,
            resetTrackSelection: false,
            shouldResumeAfterLoad: wasPlayingBeforeBackground,
            shouldPauseAfterLoad: !wasPlayingBeforeBackground,
        )
        wasPlayingBeforeBackground = false
    }

    private func captureTrackSelectionForReload() {
        pendingRecoveryAudioTrackID = selectedAudioTrackID
        pendingRecoverySubtitleTrackID = selectedSubtitleTrackID
        captureTrackStreamsForReload()
    }

    private func captureTrackStreamsForReload() {
        pendingRecoveryAudioProviderStreamID = audioTracks.first { $0.id == selectedAudioTrackID }?.providerStreamID
        pendingRecoverySubtitleProviderStreamID = subtitleTracks.first {
            $0.id == selectedSubtitleTrackID
        }?.providerStreamID
        shouldRestoreTracksAfterLoad = true
    }

    private func handlePlaybackError(_ message: String) async {
        guard !isRecoveringServerAccess else { return }
        isRecoveringServerAccess = true
        defer { isRecoveringServerAccess = false }

        do {
            let recovered = try await viewModel.recoverServerAccessIfUnauthorized()
            guard recovered else {
                showPlaybackError(message)
                return
            }
        } catch let error as MediaServerAccessRecoveryError {
            presentServerRecoveryError(error)
        } catch {
            guard !Task.isCancelled, !error.isCancellation else { return }
            showPlaybackError(message)
        }
    }

    private func reloadPlaybackAfterServerAccessChange(_ generation: Int) async {
        guard !viewModel.isLocalPlayback,
              generation != lastReloadedServerAccessGeneration,
              activePlaybackURL != nil
        else { return }

        lastReloadedServerAccessGeneration = generation
        let position = max(playerController.position, viewModel.position)
        let wasPaused = playerController.isPaused
        captureTrackStreamsForReload()
        isRecoveringServerAccess = true
        playerController.stop()
        activePlaybackURL = nil

        do {
            let url = try await viewModel.refreshPlaybackSource()
            startPlayback(
                url: url,
                startPosition: position,
                resetTrackSelection: false,
                shouldResumeAfterLoad: !isSharePlay && !wasPaused,
                shouldPauseAfterLoad: !isSharePlay && wasPaused,
            )
            isRecoveringServerAccess = false
        } catch let error as MediaServerAccessRecoveryError {
            isRecoveringServerAccess = false
            presentServerRecoveryError(error)
        } catch {
            isRecoveringServerAccess = false
            guard !Task.isCancelled, !error.isCancellation else { return }
            presentServerRecoveryError(.connectionFailed)
        }
    }

    func retryServerAccessRecovery() async {
        guard !isRecoveringServerAccess else { return }
        alert = nil
        isRecoveringServerAccess = true
        do {
            try await viewModel.forceServerAccessRecovery()
        } catch let error as MediaServerAccessRecoveryError {
            isRecoveringServerAccess = false
            presentServerRecoveryError(error)
        } catch {
            isRecoveringServerAccess = false
            guard !Task.isCancelled, !error.isCancellation else { return }
            presentServerRecoveryError(.connectionFailed)
        }
    }

    func exitAfterServerAccessFailure(_ error: MediaServerAccessRecoveryError) {
        activePlaybackURL = nil
        if isSharePlay {
            sharePlayCoordinator.leave()
        }
        if let server = viewModel.serverIdentity {
            sessionManager.handleTerminalServerAccessFailure(error, server: server)
        }
        close()
    }

    private func presentServerRecoveryError(_ error: MediaServerAccessRecoveryError) {
        playerController.pause()
        viewModel.clearServerAccessRecoveryError()
        alert = .serverRecovery(error)
    }

    private func showPlaybackError(_ message: String) {
        alert = .termination(message)
        playerController.pause()
    }
}

extension MediaServerAccessRecoveryError {
    var playerRecoveryMessage: String {
        switch self {
        case .accountUnauthorized:
            String(localized: "player.serverRecovery.accountUnauthorized")
        case .serverUnavailable:
            String(localized: "player.serverRecovery.serverUnavailable")
        case .connectionFailed:
            String(localized: "player.serverRecovery.connectionFailed")
        }
    }
}
