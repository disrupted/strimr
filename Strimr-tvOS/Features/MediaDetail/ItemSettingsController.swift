import UIKit

enum ItemSettingsPanel {
    static func make(viewModel: ItemSettingsViewModel) -> PanelController {
        let navigation = UINavigationController(rootViewController: ItemSettingsController(viewModel: viewModel))
        navigation.setNavigationBarHidden(true, animated: false)
        return PanelController(content: navigation, placement: .side)
    }
}

private final class ItemSettingsController: UIViewController, UICollectionViewDelegate {
    private struct RowContent: Equatable {
        var title: String
        var value: String
        var isUpdating: Bool
    }

    private let viewModel: ItemSettingsViewModel
    private let collectionView = PanelList.makeCollectionView(footers: true)
    private lazy var dataSource = makeDataSource()
    private var contents: [String: RowContent] = [:]
    private var summaries: [String: String] = [:]

    init(viewModel: ItemSettingsViewModel) {
        self.viewModel = viewModel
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
        Task { [viewModel] in await viewModel.load() }
    }

    override func updateProperties() {
        super.updateProperties()
        let settings = viewModel.settings ?? []
        var rows: [String: RowContent] = [:]
        var snapshot = NSDiffableDataSourceSnapshot<String, String>()
        for setting in settings where rows[setting.id] == nil {
            rows[setting.id] = RowContent(
                title: setting.label,
                value: setting.options.first { $0.value == setting.value }?.label ?? setting.value,
                isUpdating: viewModel.updatingSettingID == setting.id,
            )
            summaries[setting.id] = setting.summary
            snapshot.appendSections([setting.id])
            snapshot.appendItems([setting.id], toSection: setting.id)
        }
        snapshot.reconfigureItems(rows.keys.filter { contents[$0] != nil && contents[$0] != rows[$0] })
        contents = rows
        dataSource.apply(snapshot, animatingDifferences: false)
        contentUnavailableConfiguration = message(isEmpty: settings.isEmpty)

        if let failure = viewModel.failure, navigationController?.presentedViewController == nil {
            viewModel.failure = nil
            let alert = UIAlertController(
                title: String(localized: "media.advancedSettings.error"),
                message: failure.message,
                preferredStyle: .alert,
            )
            alert.addAction(UIAlertAction(title: String(localized: "common.actions.done"), style: .default))
            present(alert, animated: true)
        }
    }

    private func message(isEmpty: Bool) -> UIContentUnavailableConfiguration? {
        if let error = viewModel.errorMessage {
            var configuration = UIContentUnavailableConfiguration.empty()
            configuration.image = UIImage(systemName: "exclamationmark.triangle.fill")
            configuration.text = error
            configuration.secondaryText = String(localized: "common.errors.tryAgainLater")
            var button = UIButton.Configuration.bordered()
            button.title = String(localized: "common.actions.retry")
            configuration.button = button
            configuration.buttonProperties.primaryAction = UIAction { [viewModel] _ in
                Task { await viewModel.load() }
            }
            return configuration
        }
        if viewModel.settings == nil {
            return .loading()
        }
        guard isEmpty else { return nil }
        var configuration = UIContentUnavailableConfiguration.empty()
        configuration.image = UIImage(systemName: "slider.horizontal.3")
        configuration.text = String(localized: "media.advancedSettings.empty")
        return configuration
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<String, String> {
        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, String> { [weak self] cell, _, id in
            guard let content = self?.contents[id] else { return }
            var configuration = UIListContentConfiguration.valueCell()
            configuration.text = content.title
            configuration.secondaryText = content.value
            cell.contentConfiguration = configuration
            cell.accessories = content.isUpdating
                ? [.customView(configuration: .init(customView: UIActivityIndicatorView(), placement: .trailing()))]
                : [.disclosureIndicator()]
        }
        let header = PanelList.header { section in
            section == 0 ? String(localized: "media.advancedSettings.title") : nil
        }
        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter,
        ) { [weak self] footer, _, indexPath in
            var content = UIListContentConfiguration.groupedFooter()
            content.text = self?.dataSource.sectionIdentifier(for: indexPath.section).flatMap { self?.summaries[$0] }
            footer.contentConfiguration = content
        }
        let dataSource = UICollectionViewDiffableDataSource<String, String>(collectionView: collectionView) {
            collectionView, indexPath, id in
            collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: id)
        }
        dataSource.supplementaryViewProvider = { collectionView, kind, indexPath in
            kind == UICollectionView.elementKindSectionFooter
                ? collectionView.dequeueConfiguredReusableSupplementary(using: footer, for: indexPath)
                : collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
        return dataSource
    }

    func collectionView(_: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let id = dataSource.itemIdentifier(for: indexPath),
              viewModel.updatingSettingID == nil,
              let setting = viewModel.settings?.first(where: { $0.id == id })
        else { return }
        let viewModel = viewModel
        let current = { viewModel.settings?.first { $0.id == id } ?? setting }
        show(PanelChoicesController(choices: PanelChoices(
            title: setting.label,
            includesAll: false,
            closesOnSelect: true,
            options: { current().options.map { LibraryBrowseValueOption(id: $0.value, title: $0.label) } },
            isSelected: { $0 == current().value },
            select: { value in
                guard let value else { return }
                Task { await viewModel.update(current(), to: value) }
            },
            isLoading: { false },
            error: { nil },
            load: {},
        )), sender: self)
    }
}
