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
            .ignoresSafeArea()
        }
        .background(Color("Background").ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
    }
}

private struct SettingsSplit: UIViewControllerRepresentable {
    let cache: SettingsNavigationCache
    let makeContext: (EnvironmentValues) -> SettingsContext

    func makeUIViewController(context: Context) -> SettingsSplitController {
        let settingsContext = makeContext(context.environment)
        return cache.controller(profileID: settingsContext.sessionManager.activeProfile?.id) {
            SettingsSplitController(context: settingsContext)
        }
    }

    func updateUIViewController(_: SettingsSplitController, context _: Context) {}
}

/// Keeps Settings alive while it is open, so rebuilding the tab view (switching the tab bar placement
/// or a tab) keeps the user's place. Another profile starts over, since its categories differ.
@MainActor
final class SettingsNavigationCache {
    private var controller: SettingsSplitController?
    private var profileID: String?

    func controller(profileID: String?, make: () -> SettingsSplitController) -> SettingsSplitController {
        if let controller, self.profileID == profileID {
            controller.detach()
            return controller
        }
        let controller = make()
        self.controller = controller
        self.profileID = profileID
        return controller
    }

    func reset() {
        controller = nil
        profileID = nil
    }
}

final class SettingsSplitController: UISplitViewController, UIGestureRecognizerDelegate {
    private let context: SettingsContext
    private lazy var sidebar = SettingsSidebarController(context: context) { [weak self] category in
        self?.show(category)
    }

    private var stacks: [SettingsCategory: UINavigationController] = [:]
    private var category: SettingsCategory?
    private var focusesDetail = false
    private var wasFocusInDetail = false
    private var restoresDetailFocus = false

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
        let back = UITapGestureRecognizer(target: self, action: #selector(returnToSidebar))
        back.allowedPressTypes = [NSNumber(value: UIPress.PressType.menu.rawValue)]
        back.delegate = self
        view.addGestureRecognizer(back)
        sidebar.select(sidebar.categories.first ?? .playback)
    }

    /// The tab view is rebuilding: the next focus update returns to where the user was.
    func detach() {
        guard parent != nil else { return }
        restoresDetailFocus = wasFocusInDetail
        willMove(toParent: nil)
        view.removeFromSuperview()
        removeFromParent()
    }

    /// After the tab view rebuilt, nothing is focused until something asks for it.
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard let focusSystem = UIFocusSystem.focusSystem(for: view), !isFocused(in: view) else { return }
        focusSystem.requestFocusUpdate(to: self)
        focusSystem.updateFocusIfNeeded()
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        guard let next = context.nextFocusedView, next.isDescendant(of: view) else { return }
        restoresDetailFocus = false
        wasFocusInDetail = category.flatMap { stacks[$0] }.map { next.isDescendant(of: $0.view) } ?? false
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        if focusesDetail || restoresDetailFocus, let category, let stack = stacks[category] {
            return [stack]
        }
        return [sidebar]
    }

    func moveFocus(toDetail: Bool) {
        focusesDetail = toDetail
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
        focusesDetail = false
    }

    private func show(_ category: SettingsCategory) {
        guard category != self.category else { return }
        self.category = category
        let stack = stacks[category] ?? {
            let stack = UINavigationController(rootViewController: rootController(for: category))
            stacks[category] = stack
            return stack
        }()
        setViewController(stack, for: .secondary)
    }

    /// Back from the first page of a category returns to the sidebar before it leaves Settings.
    @objc private func returnToSidebar() {
        moveFocus(toDetail: false)
    }

    func gestureRecognizerShouldBegin(_: UIGestureRecognizer) -> Bool {
        guard let category, let stack = stacks[category],
              (stack.topViewController as? SettingsPageController)?.isMoving != true else { return false }
        return stack.viewControllers.count == 1 && isFocused(in: stack.view)
    }

    private func isFocused(in view: UIView) -> Bool {
        guard let focused = UIFocusSystem.focusSystem(for: view)?.focusedItem as? UIView else { return false }
        return focused.isDescendant(of: view)
    }

    private func rootController(for category: SettingsCategory) -> UIViewController {
        let title = String(localized: category.title)
        switch category {
        case .playback: return SettingsPages.playback(context)
        case .player: return SettingsPages.player(context)
        case .audio: return SettingsPages.audio(context)
        case .subtitles: return SettingsPages.subtitles(context)
        case .appearance: return SettingsPages.appearance(context)
        case .privacy: return SettingsPages.privacy(context)
        case .about: return SettingsPages.about(context)
        case .parental:
            return SettingsHostedPage(title: title, context: context) {
                if let profileID = context.sessionManager.activeProfile?.id {
                    ParentalControlsEditorView(profileID: profileID)
                }
            }
        case .accounts: return SettingsHostedPage(title: title, context: context) { TVAccountsSettingsView() }
        case .profiles: return SettingsHostedPage(title: title, context: context) { TVProfilesSettingsView() }
        case .homeNavigation: return SettingsPages.homeNavigation(context)
        case .accountPreferences: return SettingsPages.accountPreferences(context)
        case .integrations: return SettingsPages.integrations(context)
        }
    }
}

enum SettingsListLayout {
    /// Below the navigation bar: in a split view column the bar does not scroll away, and rows would pass under its
    /// title.
    static func install(_ collectionView: UICollectionView, in controller: UIViewController) {
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.contentInsetAdjustmentBehavior = .never
        collectionView.clipsToBounds = false
        let clip = UIView()
        clip.clipsToBounds = true
        clip.translatesAutoresizingMaskIntoConstraints = false
        clip.addSubview(collectionView)
        controller.view.addSubview(clip)
        let guide = controller.view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            clip.topAnchor.constraint(equalTo: guide.topAnchor),
            clip.bottomAnchor.constraint(equalTo: controller.view.bottomAnchor),
            clip.leadingAnchor.constraint(equalTo: controller.view.leadingAnchor),
            clip.trailingAnchor.constraint(equalTo: controller.view.trailingAnchor),
            collectionView.topAnchor.constraint(equalTo: clip.topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: clip.bottomAnchor),
            collectionView.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
        ])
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
        SettingsListLayout.install(collectionView, in: self)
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
        snapshot.appendSections([0])
        snapshot.appendItems(categories)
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
        let changed = [previous, category].compactMap(\.self).filter { snapshot.indexOfItem($0) != nil }
        snapshot.reconfigureItems(changed)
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
        let layout = UICollectionViewCompositionalLayout { [weak self] _, environment in
            var configuration = UICollectionLayoutListConfiguration(appearance: .grouped)
            configuration.backgroundColor = .clear
            configuration.footerMode = self?.footer == nil ? .none : .supplementary
            return .list(using: configuration, layoutEnvironment: environment)
        }
        let collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.backgroundColor = .clear
        collectionView.remembersLastFocusedIndexPath = true
        collectionView.contentInset = UIEdgeInsets(top: 8, left: 0, bottom: 48, right: 0)
        return collectionView
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<Int, SettingsCategory> {
        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, SettingsCategory> {
            [weak self] cell, _, category in
            var content = UIListContentConfiguration.cell()
            content.text = String(localized: category.title)
            content.image = UIImage(systemName: category.symbol)
            content.imageProperties.reservedLayoutSize = CGSize(width: 44, height: 0)
            cell.contentConfiguration = content
            cell.ignoreSafeArea()
            let isSelected = self?.selected == category
            cell.accessibilityTraits = isSelected ? .selected : []
            cell.configurationUpdateHandler = { cell, state in
                var background = UIBackgroundConfiguration.listGroupedCell().updated(for: state)
                if isSelected, !state.isFocused {
                    background.backgroundColor = UIColor.white.withAlphaComponent(0.3)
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

/// A SwiftUI settings page that is not rebuilt in UIKit yet.
final class SettingsHostedPage: UIHostingController<AnyView> {
    init(title: String, context: SettingsContext, @ViewBuilder content: () -> some View) {
        let navigation = SettingsNavigation(context: context)
        super.init(rootView: AnyView(
            content()
                .environment(navigation)
                .environment(\.self, context.environment),
        ))
        self.title = title
        navigation.host = self
        view.backgroundColor = .clear
    }

    @available(*, unavailable)
    @MainActor dynamic required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
