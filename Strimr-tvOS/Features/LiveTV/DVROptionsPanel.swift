import SwiftUI
import UIKit

enum DVROptionsPanel {
    static func make(
        program: LiveTVProgram,
        template: DVRRecordingTemplate,
        store: LiveTVStore,
    ) -> PanelController {
        make(DVROptionsController(form: .record(program, template), store: store, onOpenLibrary: nil))
    }

    static func make(
        rule: DVRRecordingRule,
        store: LiveTVStore,
        onOpenLibrary: @escaping (String) -> Void,
    ) -> PanelController {
        make(DVROptionsController(form: .rule(rule), store: store, onOpenLibrary: onOpenLibrary))
    }

    private static func make(_ controller: DVROptionsController) -> PanelController {
        let navigation = UINavigationController(rootViewController: controller)
        navigation.setNavigationBarHidden(true, animated: false)
        return PanelController(content: navigation, placement: .side)
    }
}

private final class DVROptionsController: UIViewController, UICollectionViewDelegate {
    enum Form {
        case record(LiveTVProgram, DVRRecordingTemplate)
        case rule(DVRRecordingRule)
    }

    private nonisolated enum Row: Hashable {
        case mode
        case library
        case option(String)
        case message
        case submit
    }

    private nonisolated enum Section: Hashable {
        case settings
        case options
        case submit
    }

    private struct RowContent: Equatable {
        var title: String
        var secondary: String?
        var value: String?
        var isOn: Bool?
        var isEnabled = true
        var isBusy = false
    }

    private let form: Form
    private let store: LiveTVStore
    private let onOpenLibrary: ((String) -> Void)?
    private let collectionView = PanelList.makeCollectionView()
    private lazy var dataSource = makeDataSource()
    private var contents: [Row: RowContent] = [:]
    private var recordsSeries = false
    private var targetLibraryID: String?
    private var values: [String: String] = [:]
    private let baseline: [String: String]
    private var isSubmitting = false

    init(form: Form, store: LiveTVStore, onOpenLibrary: ((String) -> Void)?) {
        self.form = form
        self.store = store
        self.onOpenLibrary = onOpenLibrary
        switch form {
        case let .record(_, template):
            baseline = [:]
            super.init(nibName: nil, bundle: nil)
            let mode = template.preferredMode ?? (template.supportsSingle ? .single : .series)
            selectMode(series: mode == .series)
        case let .rule(rule):
            baseline = Dictionary(uniqueKeysWithValues: rule.options.map { option in
                (option.id, rule.optionValues[option.id] ?? option.resolvedValue)
            })
            values = baseline
            super.init(nibName: nil, bundle: nil)
        }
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
        reload()
    }

    // MARK: Content

    private var heading: String {
        switch form {
        case .record: String(localized: "livetv.recording.options")
        case let .rule(rule): rule.title
        }
    }

    private var options: [DVRRecordingOption] {
        switch form {
        case .record: modeTemplate?.options ?? []
        case let .rule(rule): rule.options
        }
    }

    private var modeTemplate: DVRRecordingModeTemplate? {
        guard case let .record(_, template) = form else { return nil }
        return template.template(for: recordsSeries ? .series : .single)
    }

    private func selectMode(series: Bool) {
        recordsSeries = series
        values = Dictionary(
            (modeTemplate?.options ?? []).map { ($0.id, $0.defaultValue) },
            uniquingKeysWith: { first, _ in first },
        )
        targetLibraryID = modeTemplate?.defaultLibraryID
    }

    private func reload() {
        var rows: [Row: RowContent] = [:]
        var snapshot = NSDiffableDataSourceSnapshot<Section, Row>()
        snapshot.appendSections([.settings])
        switch form {
        case let .record(_, template):
            if template.supportsSingle, template.supportsSeries {
                rows[.mode] = RowContent(title: String(localized: "livetv.recording.mode"), value: modeTitle)
                snapshot.appendItems([.mode], toSection: .settings)
            }
            if !template.libraries.isEmpty {
                rows[.library] = RowContent(
                    title: String(localized: "livetv.recording.library"),
                    value: template.libraries.first { $0.id == targetLibraryID }?.title,
                )
                snapshot.appendItems([.library], toSection: .settings)
            }
        case let .rule(rule):
            rows[.mode] = RowContent(
                title: String(localized: "livetv.recording.mode"),
                value: String(localized: rule.modeTitle),
                isEnabled: false,
            )
            snapshot.appendItems([.mode], toSection: .settings)
            if let library = rule.targetLibraryTitle {
                rows[.library] = RowContent(
                    title: String(localized: "livetv.recording.library"),
                    value: library,
                    isEnabled: rule.targetLibraryID != nil && onOpenLibrary != nil,
                )
                snapshot.appendItems([.library], toSection: .settings)
            }
        }
        snapshot.appendSections([.options])
        let options = options
        if options.isEmpty, case .rule = form {
            rows[.message] = RowContent(title: String(localized: "livetv.dvr.noEditableOptions"), isEnabled: false)
            snapshot.appendItems([.message], toSection: .options)
        }
        for option in options where rows[.option(option.id)] == nil {
            rows[.option(option.id)] = content(for: option)
            snapshot.appendItems([.option(option.id)], toSection: .options)
        }
        snapshot.appendSections([.submit])
        rows[.submit] = RowContent(
            title: String(localized: isRule ? "common.done" : "livetv.record"),
            isEnabled: !isSubmitting && (isRule || modeTemplate != nil),
            isBusy: isSubmitting,
        )
        snapshot.appendItems([.submit], toSection: .submit)
        snapshot.reconfigureItems(rows.keys.filter { contents[$0] != nil && contents[$0] != rows[$0] })
        contents = rows
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    private var isRule: Bool {
        if case .rule = form {
            true
        } else {
            false
        }
    }

    private var modeTitle: String {
        String(localized: recordsSeries ? "livetv.recording.mode.series" : "livetv.recording.mode.episode")
    }

    private func value(of option: DVRRecordingOption) -> String {
        values[option.id] ?? (isRule ? option.resolvedValue : option.defaultValue)
    }

    private static func isOn(_ value: String) -> Bool {
        ["true", "1", "yes"].contains(value.lowercased())
    }

    private func content(for option: DVRRecordingOption) -> RowContent {
        let value = value(of: option)
        switch option.kind {
        case .toggle:
            return RowContent(title: option.title, secondary: option.summary, isOn: Self.isOn(value))
        case let .choice(choices):
            return RowContent(
                title: option.title,
                secondary: option.summary,
                value: choices.first { $0.id == value }?.title ?? value,
            )
        case .integer, .text:
            return RowContent(title: option.title, secondary: option.summary, value: value)
        }
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<Section, Row> {
        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, Row> { [weak self] cell, _, row in
            guard let content = self?.contents[row] else { return }
            if row == .submit {
                var configuration = UIListContentConfiguration.cell()
                configuration.text = content.title
                configuration.textProperties.alignment = .center
                cell.contentConfiguration = configuration
                cell.accessories = content.isBusy
                    ? [.customView(configuration: .init(customView: UIActivityIndicatorView(), placement: .trailing()))]
                    : []
                return
            }
            let value = content.value ?? content.isOn.map { String(localized: $0 ? "common.on" : "common.off") }
            var configuration: UIListContentConfiguration
            if let secondary = content.secondary {
                configuration = .subtitleCell()
                configuration.secondaryText = secondary
                configuration.secondaryTextProperties.color = .systemGray
            } else if let value {
                configuration = .valueCell()
                configuration.secondaryText = value
            } else {
                configuration = .cell()
            }
            configuration.text = content.title
            if row == .message {
                configuration.textProperties.color = .secondaryLabel
            }
            cell.contentConfiguration = configuration
            var accessories: [UICellAccessory] = []
            if content.secondary != nil, let value {
                accessories.append(.label(text: value))
            }
            if content.isEnabled, content.isOn == nil, row != .message {
                accessories.append(.disclosureIndicator())
            }
            cell.accessories = accessories
        }
        let header = PanelList.header { [weak self] section in section == 0 ? self?.heading : nil }
        let dataSource = UICollectionViewDiffableDataSource<Section, Row>(collectionView: collectionView) {
            collectionView, indexPath, row in
            collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: row)
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
        return dataSource
    }

    // MARK: Interaction

    func collectionView(_: UICollectionView, canFocusItemAt indexPath: IndexPath) -> Bool {
        guard let row = dataSource.itemIdentifier(for: indexPath) else { return false }
        return contents[row]?.isEnabled ?? false
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let row = dataSource.itemIdentifier(for: indexPath) else { return }
        switch row {
        case .mode:
            choose(
                title: String(localized: "livetv.recording.mode"),
                options: [
                    LibraryBrowseValueOption(id: "episode", title: String(localized: "livetv.recording.mode.episode")),
                    LibraryBrowseValueOption(id: "series", title: String(localized: "livetv.recording.mode.series")),
                ],
                selected: recordsSeries ? "series" : "episode",
            ) { [weak self] id in self?.selectMode(series: id == "series") }
        case .library:
            switch form {
            case let .record(_, template):
                choose(
                    title: String(localized: "livetv.recording.library"),
                    options: template.libraries.map { LibraryBrowseValueOption(id: $0.id, title: $0.title) },
                    selected: targetLibraryID,
                ) { [weak self] id in self?.targetLibraryID = id }
            case let .rule(rule):
                guard let libraryID = rule.targetLibraryID, let onOpenLibrary else { return }
                presentingViewController?.dismiss(animated: true) { onOpenLibrary(libraryID) }
            }
        case let .option(id):
            guard let option = options.first(where: { $0.id == id }) else { return }
            edit(option)
        case .submit:
            submit()
        case .message:
            break
        }
    }

    private func choose(
        title: String,
        options: [LibraryBrowseValueOption],
        selected: String?,
        select: @escaping (String) -> Void,
    ) {
        var current = selected
        show(PanelChoicesController(choices: PanelChoices(
            title: title,
            includesAll: false,
            closesOnSelect: true,
            options: { options },
            isSelected: { $0 == current },
            select: { [weak self] id in
                guard let id else { return }
                current = id
                select(id)
                self?.reload()
            },
            isLoading: { false },
            error: { nil },
            load: {},
        )), sender: self)
    }

    private func edit(_ option: DVRRecordingOption) {
        let value = value(of: option)
        switch option.kind {
        case .toggle:
            values[option.id] = String(!Self.isOn(value))
            reload()
        case let .choice(choices):
            let all = choices + (choices.contains { $0.id == value }
                ? []
                : [DVRRecordingOptionChoice(id: value, title: value)])
            choose(
                title: option.title,
                options: all.map { LibraryBrowseValueOption(id: $0.id, title: $0.title) },
                selected: value,
            ) { [weak self] id in self?.values[option.id] = id }
        case .integer, .text:
            let alert = UIAlertController(title: option.title, message: option.summary, preferredStyle: .alert)
            alert.addTextField { field in
                field.text = value
                field.placeholder = option.title
                field.keyboardType = option.kind == .integer ? .numberPad : .default
            }
            alert.addAction(UIAlertAction(title: String(localized: "common.done"), style: .default) {
                [weak self, weak alert] _ in
                self?.values[option.id] = alert?.textFields?.first?.text ?? value
                self?.reload()
            })
            alert.addAction(UIAlertAction(title: String(localized: "common.cancel"), style: .cancel))
            present(alert, animated: true)
        }
    }

    private func submit() {
        guard !isSubmitting else { return }
        switch form {
        case let .record(program, _):
            isSubmitting = true
            reload()
            Task { [weak self, store, recordsSeries, targetLibraryID, values] in
                do {
                    try await store.record(
                        program, series: recordsSeries, libraryID: targetLibraryID, options: values,
                    )
                    self?.presentingViewController?.dismiss(animated: true)
                } catch {
                    guard !Task.isCancelled, !error.isCancellation else { return }
                    if (error as? JellyfinAPIError) != .recordingConflict {
                        LiveTVErrorReporting.capture(error)
                    }
                    self?.fail(error.localizedDescription)
                }
            }
        case let .rule(rule):
            let changed = values.filter { baseline[$0.key] != $0.value }
            guard let dvr = store.dvr, !changed.isEmpty else {
                presentingViewController?.dismiss(animated: true)
                return
            }
            isSubmitting = true
            reload()
            Task { [weak self, store] in
                do {
                    try await dvr.update(rule: rule, options: changed)
                    await store.refreshDVR()
                    self?.presentingViewController?.dismiss(animated: true)
                } catch {
                    guard !Task.isCancelled, !error.isCancellation else { return }
                    LiveTVErrorReporting.capture(error)
                    self?.fail(String(localized: "livetv.dvr.updateError"))
                }
            }
        }
    }

    private func fail(_ message: String) {
        isSubmitting = false
        reload()
        let alert = UIAlertController(
            title: String(localized: "livetv.recording.status.error"), message: message, preferredStyle: .alert,
        )
        alert.addAction(UIAlertAction(title: String(localized: "common.done"), style: .default))
        present(alert, animated: true)
    }
}
