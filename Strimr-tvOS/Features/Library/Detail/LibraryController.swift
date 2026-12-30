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
    private static let textFadeOut: TimeInterval = 0.15
    private static let textFadeIn: TimeInterval = 0.25
    private static let textFadeInDelay: TimeInterval = 0.27
    private static let topFade: CGFloat = 48
    /// How far the rows reach below the screen, so the first line of the grid is loaded before focus moves there.
    private static let rowsOverhang: CGFloat = 240

    var model: LibraryScreenModel? {
        didSet {
            updateContent()
            setNeedsUpdateProperties()
        }
    }

    private let state: LibraryScreenState
    private let rails = CardRailsController()
    private let railsContainer = UIView()
    private let slideFade = CAGradientLayer()
    private let gridHeader = LibraryGridHeaderController()
    private let heroText = MediaHeroTextView()
    private lazy var heroTextTop = heroText.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor)
    private lazy var railsTop = rails.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor)
    private lazy var railsBottom = rails.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)

    private var playables: [MediaItem] = []
    private var showsGrid: Bool?
    /// How far the grid is below the last row while the two slide in or out together. The view is taller by as much,
    /// so nothing is cut off on the way, and it doesn't scroll.
    private var slideDistance: CGFloat?
    private var slideCount = 0

    init(state: LibraryScreenState) {
        self.state = state
        super.init(nibName: nil, bundle: nil)
        rails.snapsToRows = true
        rails.topFade = Self.topFade
        rails.insets = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: LayoutMetrics.pageMargin)
        rails.onFocusRegionChange = { [weak self] region in
            self?.focusRegionChanged(region)
        }
        rails.onFocusUpdate = { [weak self] in self?.endSlide() }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private lazy var focusCoordinator = FocusCoordinator(self) { [weak self] in self?.rails.focusRows ?? [] }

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
        railsContainer.addSubview(rails.view)
        railsContainer.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(railsContainer)
        rails.didMove(toParent: self)
        rails.setGridHeader(CardRailsHeader(make: { [gridHeader] in gridHeader }, update: { _, _ in }))

        slideFade.colors = [UIColor.clear.cgColor, UIColor.black.cgColor]

        NSLayoutConstraint.activate([
            railsContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            railsContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            railsContainer.topAnchor.constraint(equalTo: view.topAnchor),
            railsContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            rails.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            rails.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            railsTop,
            railsBottom,

            heroText.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor),
            heroText.widthAnchor.constraint(equalTo: safeArea.widthAnchor, multiplier: Self.textWidth),
            heroTextTop,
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

    private var textInset: CGFloat {
        model?.environment.sidebarLabelInset ?? 0
    }

    private var rowsTop: CGFloat {
        LayoutMetrics.heroRowsTop(
            screenHeight: view.bounds.height - view.safeAreaInsets.top - view.safeAreaInsets.bottom,
            posterScale: interface?.posterSize.scale ?? 1,
            heroSize: interface?.heroSize ?? .standard,
            textInset: textInset,
        )
    }

    private func updateMetrics() {
        let distance = slideDistance ?? 0
        railsTop.constant = showsGrid == true ? -distance : rowsTop
        railsBottom.constant = if showsGrid == true {
            0
        } else {
            slideDistance == nil ? Self.rowsOverhang : rowsTop + distance
        }
        rails.browsingHeight = view.bounds.height - view.safeAreaInsets.top - rowsTop
        heroTextTop.constant = textInset
        heroText.maxHeight = rowsTop - LayoutMetrics.heroRowsGap - textInset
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
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        withAnimation(isFirst ? nil : Motion.animation(Motion.crossfade, reduceMotion: reduceMotion)) {
            state.showsGrid = showsGrid
        }
        guard animated, !isFirst, view.window != nil, !reduceMotion else {
            self.showsGrid = showsGrid
            updateMetrics()
            heroText.alpha = showsGrid ? 0 : 1
            view.layoutIfNeeded()
            return
        }
        beginSlide(toGrid: showsGrid)
        self.showsGrid = showsGrid
        let slide = slideCount
        UIView.animate(
            springDuration: Self.modeDuration,
            bounce: 0,
            options: [.beginFromCurrentState, .allowUserInteraction],
        ) {
            self.updateMetrics()
            self.view.layoutIfNeeded()
        } completion: { [weak self] _ in
            guard let self, slide == slideCount else { return }
            endSlide()
        }
        // The rows cross the text, so it leaves before them and only comes back behind them.
        UIView.animate(
            withDuration: showsGrid ? Self.textFadeOut : Self.textFadeIn,
            delay: showsGrid ? 0 : Self.textFadeInDelay,
            options: [.beginFromCurrentState, .allowUserInteraction],
        ) {
            self.heroText.alpha = showsGrid ? 0 : 1
        }
    }

    private func beginSlide(toGrid: Bool) {
        let position = rails.scrollPosition
        let row = toGrid ? position : rails.focusedRowPosition ?? position
        let grid = toGrid ? rails.gridPosition ?? position : position
        slideCount += 1
        slideDistance = max(0, grid - row)
        rails.heldScrollPosition = row
        showSlideFade()
        UIView.performWithoutAnimation {
            updateMetrics()
            view.layoutIfNeeded()
            rails.scrollPosition = row
        }
    }

    /// The fade of the rows moves with them, so the top of the screen needs its own until they rest there.
    private func showSlideFade() {
        let bounds = view.bounds
        let top = view.safeAreaInsets.top
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        slideFade.frame = bounds
        slideFade.locations = [top - Self.topFade, top].map { NSNumber(value: Double($0 / max(bounds.height, 1))) }
        railsContainer.layer.mask = slideFade
        CATransaction.commit()
    }

    /// Swaps the taller view for one that scrolls, which looks the same once the slide is over.
    private func endSlide() {
        guard slideDistance != nil else { return }
        slideDistance = nil
        rails.heldScrollPosition = nil
        railsContainer.layer.mask = nil
        UIView.performWithoutAnimation {
            updateMetrics()
            view.layoutIfNeeded()
            // Over the rows it already is where it belongs, or focus has started to scroll it further.
            if showsGrid == true, let position = rails.gridPosition {
                rails.scrollPosition = position
            }
        }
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
