import SwiftUI
import UIKit

enum LiveTVChannelPanel {
    static func make(viewModel: PlayerViewModel, onSelect: @escaping (Int) -> Void) -> PanelController {
        PanelController(
            content: LiveTVChannelListController(viewModel: viewModel, onSelect: onSelect),
            placement: .side,
        )
    }
}

private final class LiveTVChannelListController: UIViewController, UICollectionViewDelegate, FocusRowsProviding {
    private struct RowContent: Equatable {
        let title: String
        let subtitle: String
        let imagePath: String?
        let isCurrent: Bool
    }

    private let viewModel: PlayerViewModel
    private let onSelect: (Int) -> Void
    private let filter = UISegmentedControl(items: [
        String(localized: "livetv.guide.filter.all"),
        String(localized: "livetv.shelf.favorites"),
    ])
    private lazy var collectionView = makeCollectionView()
    private lazy var dataSource = makeDataSource()
    private var rows: [Int: RowContent] = [:]
    private var images: [String: UIImage] = [:]
    private var imageTasks: [String: Task<Void, Never>] = [:]
    private var hasScrolledToCurrent = false

    private static let imageSize = CGSize(width: 160, height: 90)

    init(viewModel: PlayerViewModel, onSelect: @escaping (Int) -> Void) {
        self.viewModel = viewModel
        self.onSelect = onSelect
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        imageTasks.values.forEach { $0.cancel() }
    }

    var focusRows: [FocusRow] {
        [FocusRow(filter, entry: .selected(filter.selectedSegmentView)), .section(0, of: collectionView)]
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [collectionView]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let title = UILabel()
        title.text = String(localized: "livetv.player.channels")
        title.font = .systemFont(ofSize: 36, weight: .semibold)
        title.textColor = UIColor(Color.textPrimary)
        filter.selectedSegmentIndex = 0
        filter.addAction(UIAction { [weak self] _ in self?.setNeedsUpdateProperties() }, for: .valueChanged)
        let header = UIStackView(arrangedSubviews: [title, filter])
        header.axis = .vertical
        header.alignment = .leading
        header.spacing = 20
        header.translatesAutoresizingMaskIntoConstraints = false
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.delegate = self
        view.addSubview(header)
        view.addSubview(collectionView)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.topAnchor, constant: 36),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 44),
            header.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -44),
            collectionView.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 16),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    private func makeCollectionView() -> UICollectionView {
        var configuration = UICollectionLayoutListConfiguration(appearance: .grouped)
        configuration.backgroundColor = .clear
        let collectionView = UICollectionView(
            frame: .zero,
            collectionViewLayout: UICollectionViewCompositionalLayout.list(using: configuration),
        )
        collectionView.backgroundColor = .clear
        collectionView.remembersLastFocusedIndexPath = true
        collectionView.contentInset = UIEdgeInsets(top: 8, left: 28, bottom: 32, right: 28)
        return collectionView
    }

    override func updateProperties() {
        super.updateProperties()
        let favoritesOnly = filter.selectedSegmentIndex == 1
        let store = viewModel.liveStore
        let currentIndex = viewModel.liveChannelIndex
        var rows: [Int: RowContent] = [:]
        var order: [Int] = []
        for (index, channel) in viewModel.liveChannels.enumerated() where !favoritesOnly || channel.isFavorite {
            let program = store?.currentProgram(on: channel.identity)
            order.append(index)
            rows[index] = RowContent(
                title: program?.showTitle ?? channel.title,
                subtitle: [channel.displayTitle, program.map(LiveTVText.timeRange)]
                    .compactMap(\.self)
                    .joined(separator: "\n"),
                imagePath: program?.thumbPath ?? program?.artPath ?? channel.thumbPath,
                isCurrent: index == currentIndex,
            )
        }
        var snapshot = NSDiffableDataSourceSnapshot<Int, Int>()
        snapshot.appendSections([0])
        snapshot.appendItems(order)
        snapshot.reconfigureItems(order.filter { self.rows[$0] != nil && self.rows[$0] != rows[$0] })
        self.rows = rows
        dataSource.apply(snapshot, animatingDifferences: false)
        contentUnavailableConfiguration = order.isEmpty ? emptyConfiguration : nil

        if !hasScrolledToCurrent, let currentIndex, let indexPath = dataSource.indexPath(for: currentIndex) {
            hasScrolledToCurrent = true
            collectionView.layoutIfNeeded()
            collectionView.scrollToItem(at: indexPath, at: .centeredVertically, animated: false)
        }
    }

    private var emptyConfiguration: UIContentUnavailableConfiguration {
        var configuration = UIContentUnavailableConfiguration.empty()
        configuration.image = UIImage(systemName: "star")
        configuration.text = String(localized: "common.empty.nothingToShow")
        return configuration
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<Int, Int> {
        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, Int> { [weak self] cell, _, index in
            guard let self, let row = rows[index] else { return }
            var configuration = UIListContentConfiguration.subtitleCell()
            configuration.text = row.title
            configuration.textProperties.numberOfLines = 1
            configuration.secondaryText = row.subtitle
            configuration.secondaryTextProperties.numberOfLines = 2
            configuration.image = row.imagePath.flatMap { self.images[$0] } ?? UIImage(systemName: "tv")
            configuration.imageProperties.reservedLayoutSize = Self.imageSize
            configuration.imageProperties.maximumSize = Self.imageSize
            configuration.imageProperties.cornerRadius = 8
            configuration.imageProperties.tintColor = .secondaryLabel
            configuration.imageToTextPadding = 20
            cell.contentConfiguration = configuration
            cell.accessories = row.isCurrent ? [.checkmark()] : []
            cell.accessibilityTraits = row.isCurrent ? .selected : []
            loadImage(row.imagePath)
        }
        return UICollectionViewDiffableDataSource<Int, Int>(collectionView: collectionView) {
            collectionView, indexPath, index in
            collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: index)
        }
    }

    private func loadImage(_ path: String?) {
        guard let path, images[path] == nil, imageTasks[path] == nil else { return }
        let scale = traitCollection.displayScale > 0 ? traitCollection.displayScale : 2
        let context = MediaCardCell.Context(
            style: MediaCardCell.Style(shape: .landscape, cardWidth: Self.imageSize.width),
            services: viewModel.artworkServices,
            settings: nil,
            scale: scale,
            liftsOnFocus: false,
        )
        imageTasks[path] = Task { [weak self] in
            let image = await MediaCardCell.image(path: path, context: context)
            guard !Task.isCancelled, let self else { return }
            imageTasks[path] = nil
            guard let image else { return }
            images[path] = image
            var snapshot = dataSource.snapshot()
            let shown = snapshot.itemIdentifiers.filter { self.rows[$0]?.imagePath == path }
            guard !shown.isEmpty else { return }
            snapshot.reconfigureItems(shown)
            await dataSource.apply(snapshot, animatingDifferences: false)
        }
    }

    func indexPathForPreferredFocusedView(in _: UICollectionView) -> IndexPath? {
        viewModel.liveChannelIndex.flatMap { dataSource.indexPath(for: $0) }
    }

    func collectionView(_: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let index = dataSource.itemIdentifier(for: indexPath) else { return }
        onSelect(index)
    }
}
