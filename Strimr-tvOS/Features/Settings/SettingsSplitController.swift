import SwiftUI
import UIKit

struct SettingsContext {
    let environment: EnvironmentValues
    let settingsManager: SettingsManager
    let sessionManager: SessionManager
    let registry: ServerRegistry
    let seerrStore: SeerrStore
    let libraryStore: LibraryStore
    let exploreRegistry: ExploreSourceRegistry
}

struct SettingsScreen: View {
    @Environment(SettingsManager.self) private var settingsManager
    @Environment(SessionManager.self) private var sessionManager
    @Environment(ServerRegistry.self) private var registry
    @Environment(SeerrStore.self) private var seerrStore
    @Environment(LibraryStore.self) private var libraryStore
    @Environment(ExploreSourceRegistry.self) private var exploreRegistry
    let cache: SettingsNavigationCache

    var body: some View {
        ParentalSettingsLock {
            SettingsSplit(cache: cache) { environment in
                SettingsContext(
                    environment: environment,
                    settingsManager: settingsManager,
                    sessionManager: sessionManager,
                    registry: registry,
                    seerrStore: seerrStore,
                    libraryStore: libraryStore,
                    exploreRegistry: exploreRegistry,
                )
            }
            .ignoresSafeArea(edges: [.horizontal, .bottom])
        }
        .background(Color("Background").ignoresSafeArea())
        // The tab view takes Back before the UIKit pages would see it, and only lets it through without a handler.
        .onExitCommand(perform: cache.canGoBack ? { _ = cache.goBack() } : nil)
        .toolbar(.hidden, for: .navigationBar)
    }
}

private struct SettingsSplit: UIViewControllerRepresentable {
    let cache: SettingsNavigationCache
    let makeContext: (EnvironmentValues) -> SettingsContext

    func makeUIViewController(context: Context) -> SettingsSplitHost {
        SettingsSplitHost(cache: cache, context: makeContext(context.environment))
    }

    func updateUIViewController(_: SettingsSplitHost, context _: Context) {}
}

/// Rebuilding the tab view can make a second host before the first one leaves: the one on screen takes Settings.
private final class SettingsSplitHost: UIViewController {
    private let cache: SettingsNavigationCache
    private let context: SettingsContext

    init(cache: SettingsNavigationCache, context: SettingsContext) {
        self.cache = cache
        self.context = context
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        view = focusCoordinator.makePageView()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        let split = cache.controller(profileID: context.sessionManager.activeProfile?.id) { [context] in
            SettingsSplitController(context: context)
        }
        guard split.parent !== self else { return }
        split.detach()
        addChild(split)
        split.view.frame = view.bounds
        split.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(split.view)
        split.didMove(toParent: self)
    }

    private lazy var focusCoordinator = FocusCoordinator(self)

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        focusCoordinator.target.map { [$0] } ?? super.preferredFocusEnvironments
    }

    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        focusCoordinator.allows(context) && super.shouldUpdateFocus(in: context)
    }
}

/// Keeps Settings alive while it is open, so rebuilding the tab view (switching the tab bar placement
/// or a tab) keeps the user's place. Another profile starts over, since its categories differ.
@MainActor
@Observable
final class SettingsNavigationCache {
    /// Whether Back stays in Settings: the focus is in a page, which Back closes or leaves for the categories.
    private(set) var canGoBack = false
    @ObservationIgnored private var controller: SettingsSplitController?
    @ObservationIgnored private var profileID: String?

    func controller(profileID: String?, make: () -> SettingsSplitController) -> SettingsSplitController {
        if let controller, self.profileID == profileID {
            return controller
        }
        let controller = make()
        controller.onFocusInPageChange = { [weak self] in self?.canGoBack = $0 }
        self.controller = controller
        self.profileID = profileID
        return controller
    }

    func goBack() -> Bool {
        controller?.goBack() ?? false
    }
}

final class SettingsSplitController: UISplitViewController {
    private let context: SettingsContext
    private lazy var sidebar = SettingsSidebarController(context: context) { [weak self] category in
        self?.show(category)
    }

    private var stacks: [SettingsCategory: UINavigationController] = [:]
    private var category: SettingsCategory?
    private var wasFocusInDetail = false
    var onFocusInPageChange: ((Bool) -> Void)?

    init(context: SettingsContext) {
        self.context = context
        super.init(style: .doubleColumn)
        preferredDisplayMode = .oneBesideSecondary
        preferredSplitBehavior = .tile
        presentsWithGesture = false
        displayModeButtonVisibility = .never
        preferredPrimaryColumnWidthFraction = 0.32
        maximumPrimaryColumnWidth = 640
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        setViewController(sidebar, for: .primary)
        sidebar.navigationController?.isNavigationBarHidden = true
        sidebar.select(sidebar.categories.first ?? .playback)
    }

    /// The tab view is rebuilding: the next focus update returns to where the user was.
    func detach() {
        guard parent != nil else { return }
        willMove(toParent: nil)
        view.removeFromSuperview()
        removeFromParent()
    }

    /// After the tab view rebuilt, nothing is focused until something asks for it.
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard let focusSystem = UIFocusSystem.focusSystem(for: view), focusSystem.focusedItem == nil else { return }
        focusSystem.requestFocusUpdate(to: self)
        focusSystem.updateFocusIfNeeded()
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        let next = context.nextFocusedView
        let isInPage = next
            .map { next in category.flatMap { stacks[$0] }.map { next.isDescendant(of: $0.view) } ?? false }
        onFocusInPageChange?(isInPage ?? false)
        guard let next, next.isDescendant(of: view) else { return }
        wasFocusInDetail = isInPage ?? false
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        if wasFocusInDetail, let category, let stack = stacks[category] {
            return [stack]
        }
        return [sidebar]
    }

    func moveFocus(toDetail: Bool) {
        wasFocusInDetail = toDetail
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }

    private func show(_ category: SettingsCategory) {
        guard category != self.category else { return }
        self.category = category
        let stack = stacks[category] ?? {
            let stack = UINavigationController(rootViewController: rootController(for: category))
            stack.isNavigationBarHidden = true
            let menu = NSNumber(value: UIPress.PressType.menu.rawValue)
            for recognizer in stack.view.gestureRecognizers ?? [] where recognizer.allowedPressTypes.contains(menu) {
                recognizer.isEnabled = false
            }
            stacks[category] = stack
            return stack
        }()
        setViewController(stack, for: .secondary)
    }

    /// Back pops a page of the category, then returns to the sidebar.
    func goBack() -> Bool {
        guard let category, let stack = stacks[category], isFocused(in: stack.view) else { return false }
        if let page = stack.topViewController as? SettingsPageController, page.isMoving {
            page.cancelMove()
        } else if stack.viewControllers.count > 1 {
            stack.popViewController(animated: true)
        } else {
            moveFocus(toDetail: false)
        }
        return true
    }

    private func isFocused(in view: UIView) -> Bool {
        guard let focused = UIFocusSystem.focusSystem(for: view)?.focusedItem as? UIView else { return false }
        return focused.isDescendant(of: view)
    }

    private func rootController(for category: SettingsCategory) -> UIViewController {
        switch category {
        case .playback: SettingsPages.playback(context)
        case .player: SettingsPages.player(context)
        case .audio: SettingsPages.audio(context)
        case .subtitles: SettingsPages.subtitles(context)
        case .appearance: SettingsPages.appearance(context)
        case .privacy: SettingsPages.privacy(context)
        case .about: SettingsPages.about(context)
        case .parental: SettingsPages.parental(context.sessionManager.activeProfile?.id ?? "", context: context)
        case .accounts: SettingsPages.accounts(context)
        case .profiles: SettingsPages.profiles(context)
        case .home: SettingsPages.home(context)
        case .tabsLibraries: SettingsPages.tabsLibraries(context)
        case .accountPreferences: SettingsPages.accountPreferences(context)
        case .integrations: SettingsPages.integrations(context)
        }
    }
}

enum SettingsListLayout {
    /// Half the gutter between the columns, on each side of it: a focused row grows past its bounds.
    static let columnSpacing: CGFloat = 40
    private static let focusGrowth: CGFloat = 16

    /// Replaces the navigation bar title, which sits centered over each column, away from its rows. Only pages opened
    /// from another page have one: the tab names the first column, and the first column names its pages.
    @discardableResult
    static func install(
        _ scrollView: UIScrollView,
        in controller: UIViewController,
        column: UISplitViewController.Column,
    ) -> UILabel {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.clipsToBounds = false
        scrollView.contentInset.top += focusGrowth
        let title = UILabel()
        title.text = controller.title
        title.font = PageTitle.uiFont
        title.textColor = .label
        title.accessibilityTraits = .header
        let showsTitle = column == .secondary && controller.navigationController?.viewControllers.first !== controller
        title.isHidden = !showsTitle
        title.translatesAutoresizingMaskIntoConstraints = false
        let clip = FadingClipView(scrollView: scrollView)
        clip.translatesAutoresizingMaskIntoConstraints = false
        clip.addSubview(scrollView)
        controller.view.addSubview(title)
        controller.view.addSubview(clip)
        let guide = controller.view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: guide.topAnchor, constant: 24),
            title.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor, constant: 30),
            title.trailingAnchor.constraint(lessThanOrEqualTo: scrollView.trailingAnchor),
            clip.topAnchor.constraint(
                equalTo: showsTitle ? title.bottomAnchor : title.topAnchor,
                constant: (showsTitle ? PageTitleHeader.spacing : 0) - focusGrowth,
            ),
            clip.bottomAnchor.constraint(equalTo: controller.view.bottomAnchor),
            clip.leadingAnchor.constraint(equalTo: controller.view.leadingAnchor),
            clip.trailingAnchor.constraint(equalTo: controller.view.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: clip.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: clip.bottomAnchor),
            scrollView.leadingAnchor.constraint(
                equalTo: guide.leadingAnchor, constant: column == .secondary ? columnSpacing : 0,
            ),
            scrollView.trailingAnchor.constraint(
                equalTo: guide.trailingAnchor, constant: column == .primary ? -columnSpacing : 0,
            ),
        ])
        return title
    }
}

private final class FadingClipView: UIView {
    private static let fadeHeight: CGFloat = 80
    private let fade = CAGradientLayer()
    private var offset: NSKeyValueObservation?
    private var fadesTop = false

    init(scrollView: UIScrollView) {
        super.init(frame: .zero)
        clipsToBounds = true
        layer.mask = fade
        offset = scrollView.observe(\.contentOffset) { [weak self] scrollView, _ in
            MainActor.assumeIsolated {
                let fadesTop = scrollView.contentOffset.y + scrollView.adjustedContentInset.top > 1
                guard let self, fadesTop != self.fadesTop else { return }
                self.fadesTop = fadesTop
                self.updateFade()
            }
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateFade()
    }

    private func updateFade() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade.frame = bounds
        let edge = NSNumber(value: Double(Self.fadeHeight / max(bounds.height, Self.fadeHeight * 2)))
        fade.colors = [fadesTop ? UIColor.clear : .black, .black, .black, .clear].map(\.cgColor)
        fade.locations = [0, edge, NSNumber(value: 1 - edge.doubleValue), 1]
        CATransaction.commit()
    }
}

final class SettingsSidebarController: UIViewController, UICollectionViewDelegate {
    private let context: SettingsContext
    private let onSelect: (SettingsCategory) -> Void
    private lazy var collectionView = makeCollectionView()
    private lazy var dataSource = makeDataSource()
    private(set) var categories: [SettingsCategory] = []
    private var selected: SettingsCategory?
    private var footer: String?
    private var sectionCount = 0

    init(context: SettingsContext, onSelect: @escaping (SettingsCategory) -> Void) {
        self.context = context
        self.onSelect = onSelect
        super.init(nibName: nil, bundle: nil)
        title = String(localized: "settings.title")
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [collectionView]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.delegate = self
        SettingsListLayout.install(collectionView, in: self, column: .primary)
    }

    override func updateProperties() {
        super.updateProperties()
        let session = context.sessionManager
        categories = SettingsCategory.visible(
            canManageAccounts: session.canManageAccounts,
            isChildProfile: session.isChildProfileActive,
        )
        footer = session.profiles.count > 1
            ? session.activeProfile.map { String(localized: "settings.profileScope.footer \($0.name)") } : nil
        var snapshot = NSDiffableDataSourceSnapshot<Int, SettingsCategory>()
        for (index, group) in SettingsCategory.groups.enumerated() {
            let items = group.filter(categories.contains)
            guard !items.isEmpty else { continue }
            snapshot.appendSections([index])
            snapshot.appendItems(items, toSection: index)
        }
        sectionCount = snapshot.numberOfSections
        dataSource.apply(snapshot, animatingDifferences: false)
        if let selected, !categories.contains(selected), let first = categories.first {
            select(first)
        }
    }

    func select(_ category: SettingsCategory) {
        let previous = selected
        selected = category
        onSelect(category)
        guard isViewLoaded else { return }
        var snapshot = dataSource.snapshot()
        let changed = Set([previous, category].compactMap(\.self)).filter { snapshot.indexOfItem($0) != nil }
        snapshot.reconfigureItems(Array(changed))
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    func indexPathForPreferredFocusedView(in _: UICollectionView) -> IndexPath? {
        selected.flatMap { dataSource.indexPath(for: $0) }
    }

    func collectionView(
        _: UICollectionView,
        didUpdateFocusIn context: UICollectionViewFocusUpdateContext,
        with _: UIFocusAnimationCoordinator,
    ) {
        guard let indexPath = context.nextFocusedIndexPath,
              let category = dataSource.itemIdentifier(for: indexPath), category != selected
        else { return }
        select(category)
    }

    func collectionView(_: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let category = dataSource.itemIdentifier(for: indexPath) else { return }
        select(category)
        (splitViewController as? SettingsSplitController)?.moveFocus(toDetail: true)
    }

    private func makeCollectionView() -> UICollectionView {
        let layout = UICollectionViewCompositionalLayout { [weak self] index, environment in
            var configuration = UICollectionLayoutListConfiguration(appearance: .grouped)
            configuration.backgroundColor = .clear
            let isLast = index == (self?.sectionCount ?? 0) - 1
            configuration.footerMode = self?.footer == nil || !isLast ? .none : .supplementary
            let section = NSCollectionLayoutSection.list(using: configuration, layoutEnvironment: environment)
            section.contentInsets.top = index == 0 ? 0 : section.contentInsets.top + 32
            return section
        }
        let collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.backgroundColor = .clear
        collectionView.remembersLastFocusedIndexPath = true
        collectionView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 48, right: 0)
        return collectionView
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<Int, SettingsCategory> {
        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, SettingsCategory> {
            [weak self] cell, _, category in
            cell.ignoreSafeArea()
            let isSelected = self?.selected == category
            cell.accessibilityTraits = isSelected ? .selected : []
            cell.configurationUpdateHandler = { cell, state in
                var content = UIListContentConfiguration.cell().updated(for: state)
                content.text = String(localized: category.title)
                content.image = UIImage(systemName: category.symbol)
                content.imageProperties.reservedLayoutSize = CGSize(width: 44, height: 0)
                if !state.isFocused {
                    let color: UIColor = isSelected ? .label : .secondaryLabel
                    content.textProperties.color = color
                    content.imageProperties.tintColor = color
                }
                cell.contentConfiguration = content
                var background = UIBackgroundConfiguration.listGroupedCell().updated(for: state)
                if !state.isFocused {
                    background.backgroundColor = isSelected ? UIColor.white.withAlphaComponent(0.16) : .clear
                }
                cell.backgroundConfiguration = background
            }
        }
        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter,
        ) { [weak self] view, _, _ in
            var content = UIListContentConfiguration.groupedFooter()
            content.text = self?.footer
            view.contentConfiguration = content
        }
        let dataSource = UICollectionViewDiffableDataSource<Int, SettingsCategory>(collectionView: collectionView) {
            collectionView, indexPath, category in
            collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: category)
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: footer, for: indexPath)
        }
        return dataSource
    }
}
