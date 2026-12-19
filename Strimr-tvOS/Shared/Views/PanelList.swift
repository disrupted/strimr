import UIKit

enum PanelList {
    static func makeCollectionView(footers: Bool = false) -> UICollectionView {
        var configuration = UICollectionLayoutListConfiguration(appearance: .grouped)
        configuration.backgroundColor = .clear
        configuration.headerMode = .supplementary
        configuration.footerMode = footers ? .supplementary : .none
        let collectionView = UICollectionView(
            frame: .zero, collectionViewLayout: UICollectionViewCompositionalLayout.list(using: configuration),
        )
        collectionView.backgroundColor = .clear
        collectionView.remembersLastFocusedIndexPath = true
        collectionView.contentInset = UIEdgeInsets(top: 8, left: 28, bottom: 32, right: 28)
        return collectionView
    }

    static func install(_ collectionView: UICollectionView, in controller: UIViewController) {
        collectionView.frame = controller.view.bounds
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        controller.view.addSubview(collectionView)
    }

    static func header(title: @escaping (Int) -> String?) -> UICollectionView.SupplementaryRegistration<
        UICollectionViewListCell,
    > {
        UICollectionView.SupplementaryRegistration(elementKind: UICollectionView.elementKindSectionHeader) {
            header, _, indexPath in
            var content = UIListContentConfiguration.groupedHeader()
            content.text = title(indexPath.section)
            header.contentConfiguration = content
        }
    }
}

struct PanelChoices {
    var title: String
    var includesAll: Bool
    var closesOnSelect: Bool
    var options: () -> [LibraryBrowseValueOption]
    var isSelected: (_ id: String?) -> Bool
    var select: (_ id: String?) -> Void
    var isLoading: () -> Bool
    var error: () -> String?
    var load: () async -> Void
}

final class PanelChoicesController: UIViewController, UICollectionViewDelegate {
    private nonisolated enum Row: Hashable {
        case all
        case option(String)
    }

    private struct RowContent: Equatable {
        var title: String
        var isSelected: Bool
    }

    private let choices: PanelChoices
    private let collectionView = PanelList.makeCollectionView()
    private lazy var dataSource = makeDataSource()
    private var contents: [Row: RowContent] = [:]
    private var loading: Task<Void, Never>?

    init(choices: PanelChoices) {
        self.choices = choices
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        loading?.cancel()
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [collectionView]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.delegate = self
        PanelList.install(collectionView, in: self)
        loading = Task { [choices] in await choices.load() }
    }

    override func updateProperties() {
        super.updateProperties()
        let isLoading = choices.isLoading()
        let error = choices.error()
        var rows: [Row: RowContent] = [:]
        var order: [Row] = []
        if !isLoading, error == nil {
            let options = choices.options()
            if choices.includesAll, !options.isEmpty {
                order.append(.all)
                rows[.all] = RowContent(
                    title: String(localized: "library.browse.filters.all"), isSelected: choices.isSelected(nil),
                )
            }
            for option in options where rows[.option(option.id)] == nil {
                order.append(.option(option.id))
                rows[.option(option.id)] = RowContent(title: option.title, isSelected: choices.isSelected(option.id))
            }
        }
        var snapshot = NSDiffableDataSourceSnapshot<Int, Row>()
        snapshot.appendSections([0])
        snapshot.appendItems(order)
        snapshot.reconfigureItems(order.filter { contents[$0] != nil && contents[$0] != rows[$0] })
        contents = rows
        dataSource.apply(snapshot, animatingDifferences: false)
        contentUnavailableConfiguration = message(isLoading: isLoading, error: error, isEmpty: order.isEmpty)
    }

    private func message(isLoading: Bool, error: String?, isEmpty: Bool) -> UIContentUnavailableConfiguration? {
        if isLoading {
            var configuration = UIContentUnavailableConfiguration.loading()
            configuration.text = String(localized: "library.browse.filters.loading")
            return configuration
        }
        var configuration = UIContentUnavailableConfiguration.empty()
        if let error {
            configuration.image = UIImage(systemName: "exclamationmark.triangle.fill")
            configuration.text = error
            configuration.secondaryText = String(localized: "common.errors.tryAgainLater")
            return configuration
        }
        guard isEmpty else { return nil }
        configuration.image = UIImage(systemName: "line.3.horizontal.decrease")
        configuration.text = String(localized: "common.empty.nothingToShow")
        return configuration
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<Int, Row> {
        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, Row> { [weak self] cell, _, row in
            guard let content = self?.contents[row] else { return }
            var configuration = UIListContentConfiguration.cell()
            configuration.text = content.title
            cell.contentConfiguration = configuration
            cell.accessories = content.isSelected ? [.checkmark()] : []
            cell.accessibilityTraits = content.isSelected ? .selected : []
        }
        let header = PanelList.header { [choices] _ in choices.title }
        let dataSource = UICollectionViewDiffableDataSource<Int, Row>(collectionView: collectionView) {
            collectionView, indexPath, row in
            collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: row)
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
        return dataSource
    }

    func indexPathForPreferredFocusedView(in _: UICollectionView) -> IndexPath? {
        dataSource.snapshot().itemIdentifiers.first { contents[$0]?.isSelected == true }
            .flatMap { dataSource.indexPath(for: $0) }
    }

    func collectionView(_: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        switch dataSource.itemIdentifier(for: indexPath) {
        case .all: choices.select(nil)
        case let .option(id): choices.select(id)
        case nil: return
        }
        if choices.closesOnSelect {
            navigationController?.popViewController(animated: true)
        }
    }
}
