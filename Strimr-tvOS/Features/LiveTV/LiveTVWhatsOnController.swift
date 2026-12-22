import SwiftUI
import UIKit

final class LiveTVWhatsOnController: UIViewController, LiveTVSectionController, FocusRowsProviding {
    private static let railsGap: CGFloat = 24

    var environment = EnvironmentValues() {
        didSet { setNeedsUpdateProperties() }
    }

    private var services: MediaServices? {
        environment[MediaServices.self]
    }

    private let store: LiveTVStore
    private let actions: LiveTVScreenActions
    private let rails = LiveTVRailsController()
    private let hero = LiveTVWhatsOnHeroView()
    private let emptyView = UIContentUnavailableView(configuration: .empty())
    private var heroItem: LiveTVShelfItem?
    private var focusedItemID: String?
    private var focusTask: Task<Void, Never>?
    private var clock: Timer?

    init(store: LiveTVStore, actions: LiveTVScreenActions) {
        self.store = store
        self.actions = actions
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    var focusRows: [FocusRow] {
        [FocusRow(hero, entry: .first)] + rails.focusRows
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [rails, hero]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        hero.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hero)
        addChild(rails)
        rails.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(rails.view)
        rails.didMove(toParent: self)
        emptyView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(emptyView)
        NSLayoutConstraint.activate([
            hero.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hero.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hero.topAnchor.constraint(equalTo: view.topAnchor),
            rails.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            rails.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            rails.view.topAnchor.constraint(equalTo: hero.bottomAnchor, constant: Self.railsGap),
            rails.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            emptyView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            emptyView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            emptyView.topAnchor.constraint(equalTo: view.topAnchor),
            emptyView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        hero.watchButton.addAction(UIAction { [weak self] _ in
            guard let self, let item = heroItem else { return }
            actions.watch(item.channel, item.program)
        }, for: .primaryActionTriggered)
        hero.detailsButton.addAction(UIAction { [weak self] _ in
            guard let program = self?.heroItem?.program else { return }
            self?.actions.showDetails(program)
        }, for: .primaryActionTriggered)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        clock?.invalidate()
        clock = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.setNeedsUpdateProperties() }
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        clock?.invalidate()
        clock = nil
    }

    override func updateProperties() {
        super.updateProperties()
        rails.services = services
        rails.posterScale = environment[SettingsManager.self]?.interface.posterSize.scale ?? 1
        let now = Date()
        let shelves = store.shelves(now: now)
        var content = shelves.shelves.map { shelf in
            LiveTVRail(
                id: "\(shelf.kind)",
                title: String(localized: shelf.kind.title),
                items: shelf.items.map { item(for: $0, showsStartTime: shelf.kind == .upcoming, now: now) },
            )
        }
        if !shelves.recordings.isEmpty {
            content.append(LiveTVRail(
                id: "recordings",
                title: String(localized: "livetv.dvr.upcoming"),
                items: shelves.recordings.map(item(for:)),
            ))
        }
        rails.update(content)

        let all = shelves.shelves.flatMap(\.items)
        let focused = focusedItemID.flatMap { id in all.first { $0.id == id } }
        heroItem = focused
            ?? (focusedItemID == nil ? nil : heroItem)
            ?? shelves.shelves.first { $0.kind == .onNow }?.items.first
            ?? all.first
        if let heroItem {
            hero.show(heroItem, services: services, now: now)
        }
        hero.isHidden = heroItem == nil

        let isEmpty = shelves.shelves.isEmpty && shelves.recordings.isEmpty
        emptyView.isHidden = !isEmpty
        if isEmpty {
            var configuration = UIContentUnavailableConfiguration.empty()
            configuration.image = UIImage(systemName: "clock")
            configuration.text = String(localized: "livetv.empty.onNow")
            configuration.secondaryText = store.errorMessage
            emptyView.configuration = configuration
        }
    }

    private func item(for item: LiveTVShelfItem, showsStartTime: Bool, now: Date) -> LiveTVRailItem {
        LiveTVRailItem(
            id: item.id,
            content: LiveTVCardCell.Content(item: item, showsStartTime: showsStartTime, now: now),
            onSelect: { [actions] in
                if let program = item.program, !program.isCurrentlyAiring {
                    actions.showDetails(program)
                } else {
                    actions.watch(item.channel, item.program)
                }
            },
            onFocus: { [weak self] in self?.focus(item) },
            menu: { [actions] in actions.menu(for: item) },
        )
    }

    private func item(for recording: DVRRecording) -> LiveTVRailItem {
        let program = recording.programID.flatMap { id in store.programs.first { $0.id == id } }
        return LiveTVRailItem(
            id: recording.id,
            content: LiveTVCardCell.Content(recording: recording, program: program),
            onSelect: { [actions] in actions.openRecording(recording) },
        )
    }

    /// Waits for focus to settle, so sweeping along a row does not reload the hero for every card.
    private func focus(_ item: LiveTVShelfItem) {
        focusTask?.cancel()
        focusTask = Task { [weak self] in
            try? await Task.sleep(for: Motion.heroFocusDelay)
            guard !Task.isCancelled, let self else { return }
            focusedItemID = item.id
            heroItem = item
            setNeedsUpdateProperties()
        }
    }
}

private final class LiveTVWhatsOnHeroView: UIView {
    private static let backdropWidth: CGFloat = 0.6
    private static let textWidth: CGFloat = 0.5
    private static let spacing: CGFloat = 12
    private static let buttonsGap: CGFloat = 24
    private static let eyebrowFont = UIFont.systemFont(ofSize: 18, weight: .semibold)
    private static let titleFont = UIFont.systemFont(ofSize: 56, weight: .bold)
    private static let factsFont = UIFont.systemFont(ofSize: 24)
    private static let summaryFont = UIFont.systemFont(ofSize: 26)

    /// Fixed, so the rails below stay in place as the hero follows focus: room for the longest text it shows.
    static var height: CGFloat {
        let lines = eyebrowFont.lineHeight + titleFont.lineHeight * 2 + factsFont.lineHeight + summaryFont
            .lineHeight * 3
        return (lines + spacing * 4 + buttonsGap + HeroButtonStyle.height).rounded(.up)
    }

    let watchButton = UIButton(configuration: HeroButtonStyle.play)
    let detailsButton = UIButton(configuration: HeroButtonStyle.muted(symbol: "info.circle"))
    private let backdrop = UIImageView()
    private let backdropMask = CAGradientLayer()
    private let eyebrow = UILabel()
    private let title = UILabel()
    private let facts = UILabel()
    private let summary = UILabel()
    private lazy var buttons = UIStackView(arrangedSubviews: [watchButton, detailsButton])
    private lazy var stack = UIStackView(arrangedSubviews: [eyebrow, title, facts, summary])
    private var backdropPath: String?
    private var backdropTask: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backdrop.contentMode = .scaleAspectFill
        backdrop.clipsToBounds = true
        backdropMask.colors = [UIColor.clear.cgColor, UIColor.black.cgColor]
        backdropMask.startPoint = CGPoint(x: 0, y: 0.5)
        backdropMask.endPoint = CGPoint(x: 1, y: 0.5)
        backdrop.layer.mask = backdropMask
        backdrop.translatesAutoresizingMaskIntoConstraints = false
        backdrop.setContentCompressionResistancePriority(.fittingSizeLevel, for: .vertical)
        addSubview(backdrop)

        eyebrow.textColor = UIColor(Color.liveIndicator)
        title.font = Self.titleFont
        title.textColor = UIColor(Color.textPrimary)
        title.numberOfLines = 2
        facts.font = Self.factsFont
        facts.textColor = UIColor(Color.textSecondary)
        summary.font = Self.summaryFont
        summary.textColor = UIColor(Color.textSecondary)
        summary.numberOfLines = 3
        watchButton.configuration?.title = String(localized: "livetv.hero.watch")
        detailsButton.configuration?.title = String(localized: "livetv.hero.details")
        buttons.spacing = 24
        buttons.alignment = .center
        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = Self.spacing
        for view in [stack, buttons] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            backdrop.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor),
            backdrop.widthAnchor.constraint(equalTo: safeAreaLayoutGuide.widthAnchor, multiplier: Self.backdropWidth),
            backdrop.topAnchor.constraint(equalTo: topAnchor),
            backdrop.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor),
            stack.widthAnchor.constraint(equalTo: safeAreaLayoutGuide.widthAnchor, multiplier: Self.textWidth),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: Self.spacing),
            buttons.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor),
            buttons.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(equalToConstant: Self.height),
            watchButton.heightAnchor.constraint(equalToConstant: HeroButtonStyle.height),
            detailsButton.heightAnchor.constraint(equalToConstant: HeroButtonStyle.height),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backdropMask.frame = backdrop.bounds
        CATransaction.commit()
    }

    func show(_ item: LiveTVShelfItem, services: MediaServices?, now: Date) {
        let program = item.program
        let isLive = program?.isAiring(at: now) == true
        eyebrow.attributedText = NSAttributedString(
            string: String(localized: "livetv.player.live").uppercased(),
            attributes: [.font: Self.eyebrowFont, .kern: 1.2],
        )
        eyebrow.alpha = isLive ? 1 : 0
        title.text = program?.showTitle ?? item.channel.title
        facts.text = LiveTVText.facts(of: program, channel: item.channel)
        summary.text = program?.summary
        summary.isHidden = program?.summary?.isEmpty ?? true
        watchButton.isHidden = !(program.map { $0.isAiring(at: now) } ?? true)
        detailsButton.isHidden = program == nil
        loadBackdrop(path: program?.artPath ?? program?.thumbPath, services: services)
    }

    private func loadBackdrop(path: String?, services: MediaServices?) {
        guard path != backdropPath else { return }
        backdropPath = path
        backdropTask?.cancel()
        let scale = traitCollection.displayScale > 0 ? traitCollection.displayScale : 2
        let context = MediaCardCell.Context(
            style: MediaCardCell.Style(shape: .landscape, cardWidth: 1280), services: services, settings: nil,
            scale: scale, liftsOnFocus: false,
        )
        backdropTask = Task { [weak self] in
            let image = await MediaCardCell.image(path: path, context: context)
            guard !Task.isCancelled, let self, backdropPath == path else { return }
            let duration = UIAccessibility.isReduceMotionEnabled ? 0 : 0.3
            UIView.transition(with: backdrop, duration: duration, options: .transitionCrossDissolve) {
                self.backdrop.image = image
            }
        }
    }
}
