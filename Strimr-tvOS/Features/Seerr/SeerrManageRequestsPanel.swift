import UIKit

enum SeerrManageRequestsPanel {
    static func make(viewModel: SeerrManageRequestsViewModel, onComplete: @escaping () -> Void) -> PanelController {
        PanelController(
            content: SeerrManageRequestsController(viewModel: viewModel, onComplete: onComplete),
            placement: .side,
        )
    }
}

private final class SeerrManageRequestsController: UIViewController, UICollectionViewDelegate {
    private nonisolated enum Row: Hashable {
        case requester(Int)
        case accept(Int)
        case decline(Int)
    }

    private struct RowContent: Equatable {
        var title: String
        var secondary: String?
        var avatar: UIImage?
        var badges: [String] = []
        var isBusy = false
        var isEnabled = true
    }

    private static let avatarSize: CGFloat = 56

    private let viewModel: SeerrManageRequestsViewModel
    private let onComplete: () -> Void
    private let collectionView = PanelList.makeCollectionView()
    private lazy var dataSource = makeDataSource()
    private var contents: [Row: RowContent] = [:]
    private var avatars: [Int: UIImage] = [:]
    private var avatarLoads: Set<Int> = []
    private var wasEmpty = false

    init(viewModel: SeerrManageRequestsViewModel, onComplete: @escaping () -> Void) {
        self.viewModel = viewModel
        self.onComplete = onComplete
        super.init(nibName: nil, bundle: nil)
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
        PanelList.install(collectionView, in: self)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if parent?.isBeingDismissed == true {
            onComplete()
        }
    }

    override func updateProperties() {
        super.updateProperties()
        let requests = viewModel.pendingRequests
        var rows: [Row: RowContent] = [:]
        var snapshot = NSDiffableDataSourceSnapshot<Int, Row>()
        for request in requests where rows[.requester(request.id)] == nil {
            let isBusy = viewModel.isUpdating(request)
            rows[.requester(request.id)] = RowContent(
                title: viewModel.displayName(for: request),
                secondary: [viewModel.requestedAtText(for: request), seasonsText(for: request)]
                    .compactMap(\.self).joined(separator: "\n"),
                avatar: avatars[request.id],
                badges: viewModel.is4kRequest(request) ? [String(localized: "seerr.manageRequests.badge.4k")] : [],
                isEnabled: false,
            )
            rows[.accept(request.id)] = RowContent(
                title: String(localized: "seerr.manageRequests.action.accept"), isBusy: isBusy, isEnabled: !isBusy,
            )
            rows[.decline(request.id)] = RowContent(
                title: String(localized: "seerr.manageRequests.action.decline"), isEnabled: !isBusy,
            )
            snapshot.appendSections([request.id])
            snapshot.appendItems([.requester(request.id), .accept(request.id), .decline(request.id)])
            loadAvatar(for: request)
        }
        snapshot.reconfigureItems(rows.keys.filter { contents[$0] != nil && contents[$0] != rows[$0] })
        contents = rows
        dataSource.apply(snapshot, animatingDifferences: true)
        contentUnavailableConfiguration = requests.isEmpty ? emptyMessage() : nil

        if requests.isEmpty, !wasEmpty {
            onComplete()
        }
        wasEmpty = requests.isEmpty
        presentErrorIfNeeded()
    }

    private func seasonsText(for request: SeerrRequest) -> String? {
        guard viewModel.isTV else { return nil }
        let numbers = viewModel.seasonNumbers(for: request)
        guard !numbers.isEmpty else { return String(localized: "seerr.manageRequests.seasons.all") }
        return numbers.map { String(localized: "seerr.manageRequests.season.badge \(String($0))") }
            .joined(separator: ", ")
    }

    private func emptyMessage() -> UIContentUnavailableConfiguration {
        var configuration = UIContentUnavailableConfiguration.empty()
        configuration.image = UIImage(systemName: "checkmark.seal")
        configuration.text = String(localized: "seerr.manageRequests.empty")
        return configuration
    }

    private func loadAvatar(for request: SeerrRequest) {
        guard let url = viewModel.avatarURL(for: request.requestedBy), avatarLoads.insert(request.id).inserted,
              let pixelSize = ArtworkPixelSize(
                  displaySize: CGSize(width: Self.avatarSize, height: Self.avatarSize),
                  scale: traitCollection.displayScale,
              )
        else { return }
        Task { [weak self] in
            guard let image = await ArtworkResourceView.uiImage(for: .url(url), pixelSize: pixelSize) else { return }
            self?.avatars[request.id] = image
            self?.setNeedsUpdateProperties()
        }
    }

    private func presentErrorIfNeeded() {
        guard viewModel.isShowingError, presentedViewController == nil else { return }
        viewModel.isShowingError = false
        let alert = UIAlertController(
            title: String(localized: "integrations.seerr.error.title"),
            message: viewModel.errorMessage,
            preferredStyle: .alert,
        )
        alert.addAction(UIAlertAction(title: String(localized: "common.actions.done"), style: .default))
        present(alert, animated: true)
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<Int, Row> {
        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, Row> { [weak self] cell, _, row in
            guard let content = self?.contents[row] else { return }
            Self.configure(cell, row: row, content: content)
        }
        let header = PanelList.header { index in
            index == 0 ? String(localized: "seerr.manageRequests.title") : nil
        }
        let dataSource = UICollectionViewDiffableDataSource<Int, Row>(collectionView: collectionView) {
            collectionView, indexPath, row in
            collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: row)
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
        return dataSource
    }

    private static func configure(_ cell: UICollectionViewListCell, row: Row, content: RowContent) {
        var configuration: UIListContentConfiguration
        var accessories: [UICellAccessory] = []
        switch row {
        case .requester:
            configuration = .subtitleCell()
            configuration.image = content.avatar ?? UIImage(systemName: "person.crop.circle.fill")
            configuration.imageProperties.maximumSize = CGSize(width: avatarSize, height: avatarSize)
            configuration.imageProperties.reservedLayoutSize = CGSize(width: avatarSize, height: avatarSize)
            configuration.imageProperties.cornerRadius = avatarSize / 2
            configuration.imageProperties.tintColor = .secondaryLabel
            configuration.secondaryTextProperties.color = .secondaryLabel
            accessories = content.badges.map { .label(text: $0) }
        case .accept:
            configuration = .cell()
            configuration.image = UIImage(systemName: "checkmark.circle.fill")
            configuration.imageProperties.tintColor = .systemGreen
        case .decline:
            configuration = .cell()
            configuration.image = UIImage(systemName: "xmark.circle.fill")
            configuration.imageProperties.tintColor = .systemRed
        }
        configuration.text = content.title
        configuration.secondaryText = content.secondary
        if content.isBusy {
            let spinner = UIActivityIndicatorView(style: .medium)
            spinner.startAnimating()
            accessories.append(.customView(configuration: .init(customView: spinner, placement: .trailing())))
        }
        cell.contentConfiguration = configuration
        cell.accessories = accessories
        cell.accessibilityTraits = content.isEnabled ? .button : .staticText
    }

    func collectionView(_: UICollectionView, canFocusItemAt indexPath: IndexPath) -> Bool {
        dataSource.itemIdentifier(for: indexPath).flatMap { contents[$0]?.isEnabled } ?? false
    }

    func collectionView(_: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let row = dataSource.itemIdentifier(for: indexPath), contents[row]?.isEnabled == true else { return }
        let viewModel = viewModel
        switch row {
        case let .accept(id):
            guard let request = viewModel.pendingRequests.first(where: { $0.id == id }) else { return }
            Task { await viewModel.approve(request) }
        case let .decline(id):
            guard let request = viewModel.pendingRequests.first(where: { $0.id == id }) else { return }
            Task { await viewModel.decline(request) }
        case .requester:
            break
        }
    }
}
