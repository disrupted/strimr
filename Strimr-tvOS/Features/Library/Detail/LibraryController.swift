import SwiftUI
import UIKit

struct LibraryGridHeaderModel {
    var canGoBack = false
    var typeTitle: String?
    var typeMenu: UIMenu?
    var filterCount: Int?
    var sortTitle: String?
    var isSortAscending: Bool?
    var sortMenu: UIMenu?
    var viewSymbol: String?
    var viewMenu: UIMenu?
    var summary: String?
    var isError = false
    var manageMenu: UIMenu?
    var onBack: () -> Void = {}
    var makeFilters: () -> UIViewController? = { nil }
}

struct LibraryScreenModel {
    var rails: [CardRail]
    var isLoadingRails: Bool
    var grid: CardRailsGrid
    var header: LibraryGridHeaderModel
    var menu: MediaCardMenuController
    var environment = EnvironmentValues()
    var onSelect: (MediaDisplayItem) -> Void
}

@Observable
final class LibraryScreenState {
    var showsGrid = false
}

final class LibraryController: UIViewController {
    private static let textWidth: CGFloat = 0.6
    private static let modeDuration: TimeInterval = 0.45
    private static let topFade: CGFloat = 48

    var model: LibraryScreenModel? {
        didSet {
            updateContent()
            setNeedsUpdateProperties()
        }
    }

    private let state: LibraryScreenState
    private let rails = CardRailsController()
    private let gridHeader = LibraryGridHeaderController()
    private let heroText = MediaHeroTextView()
    private lazy var railsTop = rails.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor)

    private var playables: [MediaItem] = []
    private var showsGrid: Bool?

    init(state: LibraryScreenState) {
        self.state = state
        super.init(nibName: nil, bundle: nil)
        rails.snapsToRows = true
        rails.topFade = Self.topFade
        rails.insets = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: LayoutMetrics.pageMargin)
        rails.onFocusRegionChange = { [weak self] region in
            self?.focusRegionChanged(region)
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private lazy var focusCoordinator = FocusCoordinator(self)

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        if let target = focusCoordinator.target {
            return [target]
        }
        return [rails]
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

        heroText.isUserInteractionEnabled = false
        heroText.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(heroText)

        addChild(rails)
        rails.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(rails.view)
        rails.didMove(toParent: self)
        rails.setGridHeader(CardRailsHeader(make: { [gridHeader] in gridHeader }, update: { _, _ in }))

        NSLayoutConstraint.activate([
            rails.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            rails.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            railsTop,
            rails.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            heroText.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor),
            heroText.widthAnchor.constraint(equalTo: safeArea.widthAnchor, multiplier: Self.textWidth),
            heroText.topAnchor.constraint(equalTo: safeArea.topAnchor),
        ])
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        updateMetrics()
    }

    // MARK: Layout

    private var interface: InterfaceSettings? {
        model?.environment[SettingsManager.self]?.interface
    }

    private var rowsTop: CGFloat {
        LayoutMetrics.heroRowsTop(
            screenHeight: view.bounds.height - view.safeAreaInsets.top - view.safeAreaInsets.bottom,
            posterScale: interface?.posterSize.scale ?? 1,
            heroSize: interface?.heroSize ?? .standard,
        )
    }

    private func updateMetrics() {
        railsTop.constant = showsGrid == true ? 0 : rowsTop
        rails.browsingHeight = view.bounds.height - view.safeAreaInsets.top - rowsTop
        heroText.maxHeight = rowsTop - LayoutMetrics.heroRowsGap
    }

    // MARK: Content

    private func updateContent() {
        guard let model else { return }
        rails.environment = model.environment
        rails.menu = model.menu
        rails.onSelect = model.onSelect
        gridHeader.model = model.header
        rails.update(
            rails: model.rails,
            isLoading: model.isLoadingRails,
            showsLabels: interface?.showsCardLabels ?? true,
            posterScale: interface?.posterSize.scale ?? 1,
            grid: model.grid,
        )
        playables = model.rails.flatMap { $0.items.compactMap(\.playableItem) }
        if model.rails.isEmpty, !model.isLoadingRails {
            setShowsGrid(true, animated: false)
        } else if showsGrid == nil {
            setShowsGrid(false, animated: false)
        }
    }

    override func updateProperties() {
        super.updateProperties()
        guard let model,
              let media = HomeHeroState.browsingMedia(
                  among: playables, focused: model.environment[MediaFocusModel.self]?.focusedMedia,
              )
        else { return }
        heroText.show(
            MediaHeroTextContent(
                media: media,
                logoPath: media.preferredLogoPath,
                badges: media.playbackResolutionLabel.map { [$0] } ?? [],
                reservesLines: false,
                namesStandardEdition: false,
                userRating: nil,
                spoilerProtection: interface?.spoilerProtection ?? .off,
                showsTitleLogo: interface?.showsTitleLogo ?? true,
            ),
            services: model.environment[ServerRegistry.self]?.services(
                for: .playable(media), scoped: model.environment[MediaServices.self],
            ),
            animated: view.window != nil,
        )
    }

    // MARK: Focus

    private func focusRegionChanged(_ region: CardRailsFocusRegion) {
        switch region {
        case .rails, .header: setShowsGrid(false, animated: true)
        case .grid, .gridHeader: setShowsGrid(true, animated: true)
        case .outside: break
        }
    }

    /// The grid takes the whole screen: the hero only describes cards of the rows.
    private func setShowsGrid(_ showsGrid: Bool, animated: Bool) {
        guard showsGrid != self.showsGrid else { return }
        let isFirst = self.showsGrid == nil
        self.showsGrid = showsGrid
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        withAnimation(isFirst ? nil : Motion.animation(Motion.crossfade, reduceMotion: reduceMotion)) {
            state.showsGrid = showsGrid
        }
        let changes = {
            self.updateMetrics()
            self.heroText.alpha = showsGrid ? 0 : 1
            self.view.layoutIfNeeded()
        }
        guard animated, !isFirst, view.window != nil, !reduceMotion else {
            changes()
            return
        }
        UIView.animate(
            springDuration: Self.modeDuration,
            bounce: 0,
            options: [.beginFromCurrentState, .allowUserInteraction],
            animations: changes,
        )
    }
}

final class LibraryGridHeaderController: UIViewController {
    var model = LibraryGridHeaderModel() {
        didSet {
            if isViewLoaded {
                apply()
            }
        }
    }

    private let backButton = LibraryGridHeaderController.pill(symbol: "chevron.left")
    private let typeButton = HeroButtonStyle.picker(symbol: nil, size: .medium)
    private let titleLabel = UILabel()
    private let filtersButton = LibraryGridHeaderController.pill(symbol: "line.3.horizontal.decrease")
    private let sortButton = HeroButtonStyle.picker(symbol: "arrow.up.arrow.down", size: .medium)
    private let manageButton = HeroButtonStyle.round()
    private let viewButton = HeroButtonStyle.picker(symbol: nil, size: .medium)
    private let summaryLabel = UILabel()

    private static func pill(symbol: String) -> UIButton {
        let button = HeroButtonStyle.picker(symbol: symbol, size: .medium)
        button.configuration?.indicator = .none
        button.showsMenuAsPrimaryAction = false
        return button
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        let spacer = UIView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        titleLabel.font = .systemFont(ofSize: 36, weight: .semibold)
        titleLabel.textColor = .white
        titleLabel.accessibilityTraits = .header
        summaryLabel.font = .preferredFont(forTextStyle: .caption1)
        summaryLabel.numberOfLines = 1
        summaryLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [
            backButton, titleLabel, typeButton, filtersButton, sortButton, manageButton, summaryLabel, spacer,
            viewButton,
        ])
        row.spacing = 16
        row.setCustomSpacing(24, after: manageButton)
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            row.topAnchor.constraint(equalTo: view.topAnchor),
            row.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        backButton.accessibilityLabel = String(localized: "library.browse.folders.back")
        filtersButton.accessibilityLabel = String(localized: "library.browse.filters.title")
        sortButton.accessibilityLabel = String(localized: "library.browse.sort.title")
        manageButton.configuration?.image = UIImage(systemName: "ellipsis")
        manageButton.accessibilityLabel = MediaQuickAction.manage.title
        viewButton.accessibilityLabel = String(localized: "library.browse.view.title")
        backButton.addAction(UIAction { [weak self] _ in self?.model.onBack() }, for: .primaryActionTriggered)
        filtersButton.addAction(UIAction { [weak self] _ in self?.presentFilters() }, for: .primaryActionTriggered)
        manageButton.showsMenuAsPrimaryAction = true
        apply()
    }

    private func presentFilters() {
        guard presentedViewController == nil, let filters = model.makeFilters() else { return }
        present(filters, animated: true)
    }

    private func apply() {
        backButton.isHidden = !model.canGoBack

        typeButton.configuration?.title = model.typeTitle
        typeButton.menu = model.typeMenu
        typeButton.isHidden = model.typeTitle == nil || model.typeMenu == nil
        titleLabel.text = model.typeTitle
        titleLabel.isHidden = model.typeTitle == nil || model.typeMenu != nil

        if let count = model.filterCount {
            filtersButton.configuration?.title = count > 0
                ? "\(String(localized: "library.browse.filters.title")) \(count)"
                : String(localized: "library.browse.filters.title")
            filtersButton.accessibilityValue = count > 0 ? String(count) : nil
        }
        filtersButton.isHidden = model.filterCount == nil

        sortButton.configuration?.title = model.sortTitle
        let sortSymbol = switch model.isSortAscending {
        case true?: "arrow.up"
        case false?: "arrow.down"
        case nil: "arrow.up.arrow.down"
        }
        sortButton.configuration?.image = UIImage(systemName: sortSymbol)
        sortButton.menu = model.sortMenu
        sortButton.isHidden = model.sortMenu == nil
        sortButton.accessibilityValue = model.sortTitle

        manageButton.menu = model.manageMenu
        manageButton.isHidden = model.manageMenu == nil

        viewButton.configuration?.image = model.viewSymbol.flatMap { UIImage(systemName: $0) }
        viewButton.menu = model.viewMenu
        viewButton.isHidden = model.viewMenu == nil

        summaryLabel.text = model.summary
        summaryLabel.textColor = model.isError ? .systemRed : UIColor(white: 1, alpha: 0.6)
        summaryLabel.isHidden = model.summary == nil
    }
}
