import UIKit

enum LibraryFiltersPanel {
    static func make(controls: LibraryBrowseControlsViewModel) -> UIViewController {
        let navigation = UINavigationController(rootViewController: LibraryFiltersController(controls: controls))
        navigation.setNavigationBarHidden(true, animated: false)
        return PanelController(content: navigation, placement: .side)
    }
}

final class LibraryFiltersController: UIViewController, UICollectionViewDelegate {
    private nonisolated enum Section: Hashable {
        case reset
        case filters
    }

    private nonisolated enum Row: Hashable {
        case reset
        case plex(String)
        case jellyfin(String)
    }

    private struct RowContent: Equatable {
        var title: String
        var value: String?
        var isOn = false
        var opensChoices = false
    }

    private let controls: LibraryBrowseControlsViewModel
    private let collectionView = PanelList.makeCollectionView()
    private lazy var dataSource = makeDataSource()
    private var contents: [Row: RowContent] = [:]

    init(controls: LibraryBrowseControlsViewModel) {
        self.controls = controls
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

    override func updateProperties() {
        super.updateProperties()
        var rows: [Row: RowContent] = [:]
        var filterRows: [Row] = []
        if controls.hasControls, controls.showsFilterControl {
            if controls.isJellyfinBrowse {
                for filter in LibraryBrowseControlsViewModel.JellyfinFilter.allCases {
                    let row = Row.jellyfin(filter.rawValue)
                    filterRows.append(row)
                    rows[row] = filter.isBoolean
                        ? RowContent(title: filter.title, isOn: controls.jellyfinFilterIsSelected(filter))
                        : RowContent(title: filter.title, value: jellyfinSummary(filter), opensChoices: true)
                }
            } else {
                for filter in controls.availableFilters where rows[.plex(filter.filter)] == nil {
                    let row = Row.plex(filter.filter)
                    filterRows.append(row)
                    rows[row] = filter.isBoolean
                        ? RowContent(title: filter.title, isOn: controls.isFilterOn(filter))
                        : RowContent(
                            title: filter.title,
                            value: controls.filterSelection(for: filter)?.selectedOption?.title
                                ?? String(localized: "library.browse.filters.all"),
                            opensChoices: true,
                        )
                }
            }
        }
        var snapshot = NSDiffableDataSourceSnapshot<Section, Row>()
        if controls.canResetSelection {
            snapshot.appendSections([.reset])
            snapshot.appendItems([.reset], toSection: .reset)
            rows[.reset] = RowContent(title: String(localized: "library.browse.filters.reset"))
        }
        snapshot.appendSections([.filters])
        snapshot.appendItems(filterRows, toSection: .filters)
        snapshot.reconfigureItems(filterRows.filter { contents[$0] != nil && contents[$0] != rows[$0] })
        contents = rows
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    private func jellyfinSummary(_ filter: LibraryBrowseControlsViewModel.JellyfinFilter) -> String {
        if filter == .watchStatus {
            return controls.jellyfinOptions(for: filter)
                .first { $0.id == controls.jellyfinWatchStatus.rawValue }?.title
                ?? String(localized: "library.browse.filters.all")
        }
        let count = controls.jellyfinSelectionCount(filter)
        return count == 0 ? String(localized: "library.browse.filters.all") : String(count)
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<Section, Row> {
        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, Row> { [weak self] cell, _, row in
            guard let content = self?.contents[row] else { return }
            var configuration = content.opensChoices
                ? UIListContentConfiguration.valueCell()
                : UIListContentConfiguration.cell()
            configuration.text = content.title
            configuration.secondaryText = content.value
            if row == .reset {
                configuration.textProperties.color = .systemRed
            }
            cell.contentConfiguration = configuration
            cell.accessories = content.opensChoices
                ? [.disclosureIndicator()]
                : content.isOn ? [.checkmark()] : []
            cell.accessibilityTraits = content.isOn ? .selected : []
        }
        let header = PanelList.header { [weak self] section in
            self?.dataSource.sectionIdentifier(for: section) == .filters
                ? String(localized: "library.browse.filters.title")
                : nil
        }
        let dataSource = UICollectionViewDiffableDataSource<Section, Row>(collectionView: collectionView) {
            collectionView, indexPath, row in
            collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: row)
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
        return dataSource
    }

    func collectionView(_: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        switch dataSource.itemIdentifier(for: indexPath) {
        case .reset:
            controls.resetSelection()
        case let .plex(key):
            guard let filter = controls.availableFilters.first(where: { $0.filter == key }) else { return }
            if filter.isBoolean {
                controls.setFilter(filter, isOn: !controls.isFilterOn(filter))
            } else {
                show(PanelChoicesController(choices: .plex(filter, controls: controls)), sender: self)
            }
        case let .jellyfin(raw):
            guard let filter = LibraryBrowseControlsViewModel.JellyfinFilter(rawValue: raw) else { return }
            if filter.isBoolean {
                controls.setJellyfinFlag(filter, isOn: !controls.jellyfinFilterIsSelected(filter))
            } else {
                show(PanelChoicesController(choices: .jellyfin(filter, controls: controls)), sender: self)
            }
        case nil:
            break
        }
    }
}

extension PanelChoices {
    static func plex(_ filter: PlexSectionItemFilter, controls: LibraryBrowseControlsViewModel) -> PanelChoices {
        PanelChoices(
            title: filter.title,
            includesAll: true,
            closesOnSelect: true,
            options: { controls.options(for: filter).map { LibraryBrowseValueOption(id: $0.id, title: $0.title) } },
            isSelected: { id in
                let selected = controls.filterSelection(for: filter)
                return id == nil ? selected == nil : selected?.selectedOption?.id == id
            },
            select: { id in
                if let option = controls.options(for: filter).first(where: { $0.id == id }) {
                    controls.selectFilterOption(option, for: filter)
                } else {
                    controls.clearFilter(filter)
                }
            },
            isLoading: {
                controls.isLoadingOptions(for: filter)
                    || (controls.filterOptions[filter.filter] == nil && controls.optionsError(for: filter) == nil)
            },
            error: { controls.optionsError(for: filter) },
            load: { await controls.loadFilterOptionsIfNeeded(for: filter) },
        )
    }

    static func jellyfin(
        _ filter: LibraryBrowseControlsViewModel.JellyfinFilter,
        controls: LibraryBrowseControlsViewModel,
    ) -> PanelChoices {
        PanelChoices(
            title: filter.title,
            // Single choices already list their own "All".
            includesAll: filter.supportsMultiple,
            closesOnSelect: !filter.supportsMultiple,
            options: { controls.jellyfinOptions(for: filter) },
            isSelected: { id in
                guard let option = controls.jellyfinOptions(for: filter).first(where: { $0.id == id }) else {
                    return !controls.jellyfinFilterIsSelected(filter)
                }
                return controls.jellyfinOptionIsSelected(option, for: filter)
            },
            select: { id in
                if let option = controls.jellyfinOptions(for: filter).first(where: { $0.id == id }) {
                    controls.selectJellyfinOption(option, for: filter)
                } else {
                    controls.clearJellyfinFilter(filter)
                }
            },
            isLoading: {
                filter.supportsMultiple && (controls.isLoadingJellyfinFilterOptions
                    || (controls.jellyfinFilterOptions == LibraryBrowseFilterOptions()
                        && controls.jellyfinFilterOptionsError == nil))
            },
            error: { filter.supportsMultiple ? controls.jellyfinFilterOptionsError : nil },
            load: {
                if filter.supportsMultiple {
                    await controls.loadJellyfinFilterOptionsIfNeeded()
                }
            },
        )
    }
}
