import SwiftUI
import UIKit

struct LiveTVScreenActions {
    let store: LiveTVStore
    let tuneChannel: (LiveTVChannel) -> Void
    let tuneProgram: (_ program: LiveTVProgram, _ fromStart: Bool) -> Void
    let showDetails: (LiveTVProgram) -> Void
    let openRecording: (DVRRecording) -> Void
    let playRecording: (MediaItem) -> Void
    let openLibrary: (String) -> Void
    let manageFavorites: () -> Void

    func watch(_ channel: LiveTVChannel, _ program: LiveTVProgram?) {
        if let program, program.isCurrentlyAiring {
            tuneProgram(program, false)
        } else {
            tuneChannel(channel)
        }
    }

    func open(_ program: LiveTVProgram) {
        if program.isCurrentlyAiring {
            tuneProgram(program, false)
        } else {
            showDetails(program)
        }
    }

    var canRecord: Bool {
        store.dvr?.canManageRecordings == true
    }

    func record(_ program: LiveTVProgram) {
        Task { [store] in
            do {
                try await store.record(program, series: false)
            } catch {
                guard !Task.isCancelled, !error.isCancellation else { return }
                if (error as? JellyfinAPIError) != .recordingConflict {
                    LiveTVErrorReporting.capture(error)
                }
            }
        }
    }

    func toggleFavorite(_ channel: LiveTVChannel) {
        Task { [store] in await store.toggleFavorite(channel) }
    }

    func menu(for item: LiveTVShelfItem) -> [UIMenuElement] {
        var elements: [UIMenuElement] = []
        if let program = item.program {
            elements.append(UIAction(
                title: String(localized: "livetv.program.details"), image: UIImage(systemName: "info.circle"),
            ) { _ in showDetails(program) })
        }
        if item.program?.isCurrentlyAiring ?? true {
            elements.append(UIAction(
                title: String(localized: "livetv.watchLive"), image: UIImage(systemName: "play.fill"),
            ) { _ in watch(item.channel, item.program) })
        }
        if let program = item.program, canRecord, !program.isScheduledForRecording {
            elements.append(UIAction(
                title: String(localized: "livetv.record"), image: UIImage(systemName: "record.circle"),
            ) { _ in record(program) })
        }
        elements.append(favoriteAction(for: item.channel))
        return elements
    }

    func favoriteAction(for channel: LiveTVChannel) -> UIAction {
        UIAction(
            title: String(localized: channel.isFavorite ? "livetv.favorite.remove" : "livetv.favorite.add"),
            image: UIImage(systemName: channel.isFavorite ? "star.slash" : "star"),
        ) { _ in toggleFavorite(channel) }
    }
}

final class LiveTVController: UIViewController {
    enum Section: String {
        case onNow
        case guide
        case recordings

        var title: String {
            switch self {
            case .onNow: String(localized: "livetv.section.onNow")
            case .guide: String(localized: "livetv.section.guide")
            case .recordings: String(localized: "livetv.section.dvr")
            }
        }
    }

    struct Model {
        var environment = EnvironmentValues()
        var onPlayLive: (LiveTVLaunchContext) -> Void
        var onPlayRecording: (MediaItem) -> Void
        var onOpenLibrary: (String) -> Void
    }

    var model: Model? {
        didSet {
            if oldValue == nil {
                restoreSection()
            }
            for case let child as LiveTVSectionController in sectionControllers.values {
                child.environment = model?.environment ?? EnvironmentValues()
            }
            setNeedsUpdateProperties()
        }
    }

    private let store: LiveTVStore
    private var section = Section.onNow
    private var sectionButtons: [Section: UIButton] = [:]
    private let sectionStack = UIStackView()
    private let searchButton = LiveTVChip.make(symbol: "magnifyingglass")
    private let refreshButton = LiveTVChip.make(symbol: "arrow.clockwise")
    private lazy var tools = UIStackView(arrangedSubviews: [searchButton, refreshButton])
    private let content = UIView()
    private let statusView = UIContentUnavailableView(configuration: .loading())
    private var sectionControllers: [Section: UIViewController] = [:]
    private weak var shownController: UIViewController?
    private weak var programPanel: UIViewController?

    private lazy var actions = LiveTVScreenActions(
        store: store,
        tuneChannel: { [weak self] in self?.tune($0) },
        tuneProgram: { [weak self] in self?.tune($0, fromStart: $1) },
        showDetails: { [weak self] in self?.showDetails($0) },
        openRecording: { [weak self] in self?.open($0) },
        playRecording: { [weak self] in self?.model?.onPlayRecording($0) },
        openLibrary: { [weak self] in self?.model?.onOpenLibrary($0) },
        manageFavorites: { [weak self] in self?.manageFavorites() },
    )

    init(store: LiveTVStore) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private lazy var focusCoordinator = FocusCoordinator(self) { [weak self] in self?.focusRows ?? [] }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        if let target = focusCoordinator.target {
            return [target]
        }
        return [shownController as (any UIFocusEnvironment)?, sectionButtons[section]].compactMap(\.self)
    }

    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        focusCoordinator.allows(context) && super.shouldUpdateFocus(in: context)
    }

    override func loadView() {
        view = focusCoordinator.makePageView()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        let safeArea = view.safeAreaLayoutGuide

        sectionStack.spacing = LayoutMetrics.chipSpacing
        for section in [Section.onNow, .guide, .recordings] {
            let button = LiveTVChip.make(title: section.title)
            button.addAction(UIAction { [weak self] _ in self?.select(section) }, for: .primaryActionTriggered)
            sectionButtons[section] = button
            sectionStack.addArrangedSubview(button)
        }
        searchButton.accessibilityLabel = String(localized: "livetv.search.title")
        searchButton.addAction(UIAction { [weak self] _ in self?.showSearch() }, for: .primaryActionTriggered)
        refreshButton.accessibilityLabel = String(localized: "common.refresh")
        refreshButton.addAction(UIAction { [store] _ in
            Task { await store.load(start: store.guideStart, force: true) }
        }, for: .primaryActionTriggered)
        tools.spacing = LayoutMetrics.chipSpacing
        for view in [sectionStack, tools, content, statusView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            self.view.addSubview(view)
        }
        statusView.setContentHuggingPriority(.fittingSizeLevel, for: .vertical)
        NSLayoutConstraint.activate([
            sectionStack.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor),
            sectionStack.topAnchor.constraint(equalTo: safeArea.topAnchor, constant: 8),
            tools.trailingAnchor.constraint(equalTo: safeArea.trailingAnchor),
            tools.centerYAnchor.constraint(equalTo: sectionStack.centerYAnchor),
            tools.leadingAnchor.constraint(greaterThanOrEqualTo: sectionStack.trailingAnchor, constant: 24),
            content.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            content.topAnchor.constraint(equalTo: sectionStack.bottomAnchor, constant: 24),
            content.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            statusView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            statusView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            statusView.topAnchor.constraint(equalTo: content.topAnchor),
            statusView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        Task { [store] in await store.load() }
    }

    override func updateProperties() {
        super.updateProperties()
        let sections = availableSections
        if !sections.contains(section) {
            section = .onNow
        }
        for (section, button) in sectionButtons {
            button.isHidden = !sections.contains(section)
            LiveTVChip.setSelected(button, section == self.section)
        }
        searchButton.isEnabled = !store.channels.isEmpty

        let status = statusConfiguration()
        statusView.isHidden = status == nil
        if let status {
            statusView.configuration = status
        }
        show(status == nil ? section : nil)
    }

    private var availableSections: [Section] {
        store.dvr == nil ? [.onNow, .guide] : [.onNow, .guide, .recordings]
    }

    private func statusConfiguration() -> UIContentUnavailableConfiguration? {
        if store.isLoading, store.channels.isEmpty {
            return .loading()
        }
        var configuration = UIContentUnavailableConfiguration.empty()
        configuration.secondaryText = store.errorMessage
        if !store.isAvailable {
            guard store.availability != .unknown else { return .loading() }
            configuration.image = UIImage(systemName: "tv.slash")
            configuration.text = String(localized: "livetv.unavailable")
            return configuration
        }
        guard store.channels.isEmpty else { return nil }
        configuration.image = UIImage(systemName: "tv")
        configuration.text = String(localized: "livetv.empty.channels")
        return configuration
    }

    // MARK: Sections

    private var focusRows: [FocusRow] {
        [FocusRow(sectionStack, tools, entry: .selected(sectionButtons[section]))]
            + ((shownController as? any FocusRowsProviding)?.focusRows ?? [])
    }

    private var settings: SettingsManager? {
        model?.environment[SettingsManager.self]
    }

    private var serverIdentity: ServerIdentity? {
        model?.environment[MediaServices.self]?.identity
    }

    private func restoreSection() {
        #if DEBUG
            if DemoMode.isEnabled, let demo = DemoLiveTV.section.flatMap(Section.init(rawValue:)) {
                section = demo
                return
            }
        #endif
        guard let settings, let server = serverIdentity else { return }
        store.channelSort = settings.liveTVChannelSort(server: server)
        if let saved = settings.liveTVSection(server: server).flatMap(Section.init(rawValue:)) {
            section = saved
        }
    }

    private func select(_ section: Section) {
        guard section != self.section else { return }
        self.section = section
        if let settings, let server = serverIdentity {
            settings.setLiveTVSection(section.rawValue, server: server)
        }
        setNeedsUpdateProperties()
    }

    private func controller(for section: Section) -> UIViewController {
        if let controller = sectionControllers[section] {
            return controller
        }
        let controller: UIViewController & LiveTVSectionController = switch section {
        case .onNow: LiveTVWhatsOnController(store: store, actions: actions)
        case .guide: LiveTVGuideController(store: store, actions: actions)
        case .recordings: LiveTVRecordingsController(store: store, actions: actions)
        }
        controller.environment = model?.environment ?? EnvironmentValues()
        sectionControllers[section] = controller
        return controller
    }

    private func show(_ section: Section?) {
        let next = section.map(controller(for:))
        guard next !== shownController else { return }
        if let shownController {
            shownController.willMove(toParent: nil)
            shownController.view.removeFromSuperview()
            shownController.removeFromParent()
        }
        shownController = next
        guard let next else { return }
        addChild(next)
        next.view.frame = content.bounds
        next.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        content.addSubview(next.view)
        next.didMove(toParent: self)
    }

    // MARK: Actions

    private var presenter: UIViewController {
        UIApplication.shared.frontController ?? self
    }

    private func showDetails(_ program: LiveTVProgram) {
        let panel = LiveTVProgramPanel.make(
            program: program, store: store, services: model?.environment[MediaServices.self], actions: actions,
        )
        programPanel = panel
        presenter.present(panel, animated: true)
    }

    private func manageFavorites() {
        presenter.present(FavoriteChannelOrderPanel.make(store: store), animated: true)
    }

    private func open(_ recording: DVRRecording) {
        if let media = recording.playableMedia {
            model?.onPlayRecording(media)
        } else if let program = recording.programID.flatMap({ id in store.programs.first { $0.id == id } }) {
            showDetails(program)
        }
    }

    private func showSearch() {
        let search = LiveTVSearchController(store: store) { [weak self] result in
            switch result {
            case let .channel(channel): self?.showInGuide(channel)
            case let .program(program): self?.showInGuide(program)
            }
        }
        presenter.present(search, animated: true)
    }

    private func showInGuide(_ channel: LiveTVChannel) {
        select(.guide)
        guide?.scroll(to: LiveTVGuideScrollRequest(date: Date(), channel: channel.identity, movesFocus: true))
    }

    /// A search result can air past what the guide has loaded.
    private func showInGuide(_ program: LiveTVProgram) {
        select(.guide)
        let date = max(program.startDate, Date())
        let request = LiveTVGuideScrollRequest(date: date, channel: program.channelIdentity, movesFocus: true)
        if store.guideCovers(date) {
            guide?.scroll(to: request)
        } else {
            Task { [weak self, store] in
                await store.load(start: date, force: true)
                if store.guideCovers(date) {
                    self?.guide?.scroll(to: request)
                }
            }
        }
    }

    private var guide: LiveTVGuideController? {
        controller(for: .guide) as? LiveTVGuideController
    }

    private func tune(_ program: LiveTVProgram, fromStart: Bool = false) {
        guard let index = store.channels.firstIndex(where: { $0.identity == program.channelIdentity }) else { return }
        let launch = LiveTVLaunchContext(
            channels: store.channels, selectedIndex: index, program: program, startsFromBeginning: fromStart,
        )
        if let programPanel, programPanel.presentingViewController != nil {
            programPanel.dismiss(animated: true) { [weak self] in self?.model?.onPlayLive(launch) }
        } else {
            model?.onPlayLive(launch)
        }
    }

    private func tune(_ channel: LiveTVChannel) {
        guard let index = store.channels.firstIndex(where: { $0.identity == channel.identity }) else { return }
        model?.onPlayLive(LiveTVLaunchContext(channels: store.channels, selectedIndex: index))
    }
}

protocol LiveTVSectionController: AnyObject {
    var environment: EnvironmentValues { get set }
}

enum LiveTVChip {
    private static let mutedFill = UIColor(white: 1, alpha: 0.07)
    private static let mutedLabel = UIColor(white: 1, alpha: 0.7)

    static func make(title: String? = nil, symbol: String? = nil) -> UIButton {
        var configuration = UIButton.Configuration.bordered()
        configuration.cornerStyle = .capsule
        configuration.buttonSize = .small
        configuration.title = title
        configuration.image = symbol.flatMap { UIImage(systemName: $0) }
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(scale: .small)
        configuration.imagePadding = 10
        let button = UIButton(configuration: configuration)
        setSelected(button, false)
        return button
    }

    static func setSelected(_ button: UIButton, _ isSelected: Bool) {
        button.configuration?.baseBackgroundColor = isSelected ? nil : mutedFill
        button.configuration?.baseForegroundColor = isSelected ? nil : mutedLabel
        button.accessibilityTraits = isSelected ? [.button, .selected] : .button
    }
}
