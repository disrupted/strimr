import SwiftUI
import UIKit

/// Everything behind a rail's See All, as a grid of cards.
struct ExploreRailView: View {
    @State private var viewModel: ExploreRailViewModel
    let onSelect: (ExploreItem) -> Void

    init(viewModel: ExploreRailViewModel, onSelect: @escaping (ExploreItem) -> Void) {
        _viewModel = State(initialValue: viewModel)
        self.onSelect = onSelect
    }

    var body: some View {
        ExploreRailRepresentable(viewModel: viewModel, onSelect: onSelect)
            .ignoresSafeArea(edges: [.horizontal, .bottom])
            .toolbar(.hidden, for: .navigationBar)
            .task {
                await viewModel.load()
            }
    }
}

private struct ExploreRailRepresentable: UIViewControllerRepresentable {
    let viewModel: ExploreRailViewModel
    let onSelect: (ExploreItem) -> Void

    func makeUIViewController(context _: Context) -> ExploreGridController {
        ExploreGridController(viewModel: viewModel)
    }

    func updateUIViewController(_ controller: ExploreGridController, context: Context) {
        controller.onSelect = onSelect
        controller.environment = context.environment
    }
}

final class ExploreGridController: UIViewController, UICollectionViewDelegate {
    private static let spacing: CGFloat = 32
    private static let inset: CGFloat = 48

    var environment = EnvironmentValues() {
        didSet { setNeedsUpdateProperties() }
    }

    var onSelect: ((ExploreItem) -> Void)?

    private let viewModel: ExploreRailViewModel
    private var items: [String: ExploreItem] = [:]
    private var style = MediaCardCell.Style(cardWidth: 200)
    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
    private lazy var dataSource = UICollectionViewDiffableDataSource<Int, String>(
        collectionView: collectionView,
    ) { [weak self] collectionView, indexPath, id in
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "card", for: indexPath)
        if let self, let cell = cell as? MediaCardCell, let item = items[id] {
            cell.configure(explore: item, context: context)
        }
        return cell
    }

    init(viewModel: ExploreRailViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private lazy var focusCoordinator = FocusCoordinator(self)

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        focusCoordinator.target.map { [$0] } ?? super.preferredFocusEnvironments
    }

    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        focusCoordinator.allows(context) && super.shouldUpdateFocus(in: context)
    }

    override func loadView() {
        view = focusCoordinator.makePageView()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        collectionView.contentInset.top = Self.inset
        collectionView.remembersLastFocusedIndexPath = true
        collectionView.register(MediaCardCell.self, forCellWithReuseIdentifier: "card")
        let title = PageTitleHeader.registration(title: viewModel.rail.title)
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: title, for: indexPath)
        }
        collectionView.frame = view.bounds
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(collectionView)
    }

    override func updateProperties() {
        super.updateProperties()
        let entries = viewModel.items
        var byID: [String: ExploreItem] = [:]
        var ids: [String] = []
        for item in entries where byID.updateValue(item, forKey: item.id) == nil {
            ids.append(item.id)
        }
        let changed = ids.filter { items[$0] != nil && items[$0] != byID[$0] }
        items = byID
        var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
        snapshot.appendSections([0])
        snapshot.appendItems(ids)
        snapshot.reconfigureItems(changed)
        dataSource.apply(snapshot, animatingDifferences: false)

        if ids.isEmpty, let error = viewModel.errorMessage {
            var configuration = UIContentUnavailableConfiguration.empty()
            configuration.image = UIImage(systemName: "exclamationmark.triangle.fill")
            configuration.text = error
            contentUnavailableConfiguration = configuration
        } else if ids.isEmpty, viewModel.isLoading {
            contentUnavailableConfiguration = UIContentUnavailableConfiguration.loading()
        } else {
            contentUnavailableConfiguration = nil
        }
    }

    private var context: MediaCardCell.Context {
        MediaCardCell.Context(
            style: style,
            services: nil,
            settings: environment[SettingsManager.self],
            scale: traitCollection.displayScale,
        )
    }

    private func makeLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout { [weak self] _, layoutEnvironment in
            guard let self else { return nil }
            let interface = environment[SettingsManager.self]?.interface
            let insets = NSDirectionalEdgeInsets(
                top: 0,
                leading: view.safeAreaInsets.left + Self.inset,
                bottom: Self.inset,
                trailing: view.safeAreaInsets.right + Self.inset,
            )
            let layout = PosterGridLayout(
                availableWidth: layoutEnvironment.container.contentSize.width - insets.leading - insets.trailing,
                targetWidth: LayoutMetrics.cardSize(
                    for: .portrait, sizeClass: nil, posterScale: interface?.posterSize.scale ?? 1,
                ).width,
                spacing: Self.spacing,
            )
            let style = MediaCardCell.Style(
                shape: .portrait, cardWidth: layout.cardWidth, showsLabels: interface?.showsCardLabels ?? true,
            )
            if style != self.style {
                self.style = style
                // Cells configured during an earlier layout pass still have the previous width.
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    var snapshot = dataSource.snapshot()
                    snapshot.reconfigureItems(snapshot.itemIdentifiers)
                    dataSource.apply(snapshot, animatingDifferences: false)
                }
            }
            let item = NSCollectionLayoutItem(layoutSize: NSCollectionLayoutSize(
                widthDimension: .absolute(layout.cardWidth),
                heightDimension: .absolute(style.cellHeight),
            ))
            let group = NSCollectionLayoutGroup.horizontal(
                layoutSize: NSCollectionLayoutSize(
                    widthDimension: .fractionalWidth(1),
                    heightDimension: .absolute(style.cellHeight),
                ),
                repeatingSubitem: item,
                count: layout.columnCount,
            )
            group.interItemSpacing = .fixed(Self.spacing)
            let section = NSCollectionLayoutSection(group: group)
            section.interGroupSpacing = Self.spacing
            section.contentInsetsReference = .none
            section.contentInsets = insets
            section.boundarySupplementaryItems = [PageTitleHeader.layoutItem()]
            return section
        }
    }

    func collectionView(_: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        select(at: indexPath)
    }

    private func select(at indexPath: IndexPath) {
        guard let id = dataSource.itemIdentifier(for: indexPath), let item = items[id] else { return }
        onSelect?(item)
    }

    /// Play/Pause opens a card like Select does.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard presses.contains(where: { $0.type == .playPause }),
              let cell = UIFocusSystem.focusSystem(for: collectionView)?.focusedItem as? UICollectionViewCell,
              let indexPath = collectionView.indexPath(for: cell)
        else {
            super.pressesBegan(presses, with: event)
            return
        }
        select(at: indexPath)
    }
}
