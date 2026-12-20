import SwiftUI
import UIKit

struct SettingsSection {
    var id: String
    var header: String?
    var footer: String?
    var rows: [SettingsRow]

    init(_ id: String, header: String? = nil, footer: String? = nil, rows: [SettingsRow?]) {
        self.id = id
        self.header = header
        self.footer = footer
        self.rows = rows.compactMap(\.self)
    }
}

struct SettingsRow {
    enum Kind {
        case toggle(Binding<Bool>)
        case link(value: String?, destination: @MainActor () -> UIViewController)
        case choice(isSelected: Bool, select: @MainActor () -> Void)
        case action(destructive: Bool, perform: @MainActor () -> Void)
        case adjust(value: String, step: @MainActor (Int) -> Void)
        case text(Binding<String>, field: TextField)
        case info(value: String?)
        case content(AnyView)
    }

    struct TextField {
        var placeholder: String?
        var keyboardType: UIKeyboardType = .default
        var isSecure = false
    }

    var id: String
    var title: String
    var subtitle: String?
    var symbol: String?
    var tint: UIColor?
    var isEnabled = true
    var isLoading = false
    var kind: Kind

    static func toggle(_ id: String, title: String, subtitle: String? = nil, isOn: Binding<Bool>) -> SettingsRow {
        SettingsRow(id: id, title: title, subtitle: subtitle, kind: .toggle(isOn))
    }

    static func link(
        _ id: String,
        title: String,
        subtitle: String? = nil,
        value: String? = nil,
        destination: @escaping @MainActor () -> UIViewController,
    ) -> SettingsRow {
        SettingsRow(id: id, title: title, subtitle: subtitle, kind: .link(value: value, destination: destination))
    }

    static func action(
        _ id: String,
        title: String,
        subtitle: String? = nil,
        destructive: Bool = false,
        perform: @escaping @MainActor () -> Void,
    ) -> SettingsRow {
        SettingsRow(id: id, title: title, subtitle: subtitle, kind: .action(destructive: destructive, perform: perform))
    }

    static func adjust(
        _ id: String,
        title: String,
        subtitle: String? = nil,
        value: String,
        step: @escaping @MainActor (Int) -> Void,
    ) -> SettingsRow {
        SettingsRow(id: id, title: title, subtitle: subtitle, kind: .adjust(value: value, step: step))
    }

    static func text(
        _ id: String,
        title: String,
        subtitle: String? = nil,
        text: Binding<String>,
        field: TextField = TextField(),
    ) -> SettingsRow {
        SettingsRow(id: id, title: title, subtitle: subtitle, kind: .text(text, field: field))
    }

    static func info(_ id: String, title: String, subtitle: String? = nil, value: String? = nil) -> SettingsRow {
        SettingsRow(id: id, title: title, subtitle: subtitle, kind: .info(value: value))
    }

    static func note(_ id: String, text: String) -> SettingsRow {
        .content(id) {
            Text(verbatim: text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 28)
        }
    }

    static func content(_ id: String, @ViewBuilder content: () -> some View) -> SettingsRow {
        SettingsRow(id: id, title: "", kind: .content(AnyView(content())))
    }

    static func picker<Value: Hashable>(
        _ id: String,
        title: String,
        subtitle: String? = nil,
        selection: Binding<Value>,
        options: [Value],
        optionTitle: @escaping (Value) -> String,
    ) -> SettingsRow {
        .link(id, title: title, subtitle: subtitle, value: optionTitle(selection.wrappedValue)) {
            SettingsPageController(title: title) { controller in
                [SettingsSection("options", rows: options.enumerated().map { index, option in
                    SettingsRow(
                        id: "option-\(index)",
                        title: optionTitle(option),
                        kind: .choice(isSelected: selection.wrappedValue == option) { [weak controller] in
                            selection.wrappedValue = option
                            controller?.navigationController?.popViewController(animated: true)
                        },
                    )
                })]
            }
        }
    }

    func disabled(_ isDisabled: Bool) -> SettingsRow {
        var row = self
        row.isEnabled = !isDisabled
        return row
    }

    func loading(_ isLoading: Bool) -> SettingsRow {
        var row = self
        row.isLoading = isLoading
        return row
    }

    func symbol(_ name: String, tint: UIColor? = nil) -> SettingsRow {
        var row = self
        row.symbol = name
        row.tint = tint
        return row
    }

    fileprivate var isFocusable: Bool {
        switch kind {
        case .info, .content: false
        default: isEnabled
        }
    }
}

/// Rebuilds its rows whenever an observed value read by `content` changes.
final class SettingsPageController: UIViewController, UICollectionViewDelegate, UITextFieldDelegate {
    private nonisolated struct ItemID: Hashable {
        let section: String
        let row: String
    }

    private let content: @MainActor (SettingsPageController) -> [SettingsSection]
    private lazy var collectionView = makeCollectionView()
    private lazy var dataSource = makeDataSource()
    private var sections: [SettingsSection] = []
    private var rows: [ItemID: SettingsRow] = [:]
    /// Offscreen: becoming first responder opens the full-screen system keyboard.
    private let editor = KeyboardField()
    private var editedText: Binding<String>?
    private let onAppear: (@MainActor () async -> Void)?
    var onDisappear: (@MainActor () -> Void)?
    private var appearTask: Task<Void, Never>?

    init(
        title: String,
        onAppear: (@MainActor () async -> Void)? = nil,
        content: @escaping @MainActor (SettingsPageController) -> [SettingsSection],
    ) {
        self.onAppear = onAppear
        self.content = content
        super.init(nibName: nil, bundle: nil)
        self.title = title
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard let onAppear else { return }
        appearTask?.cancel()
        appearTask = Task { await onAppear() }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        appearTask?.cancel()
        appearTask = nil
        onDisappear?()
    }

    var isTopPage: Bool {
        navigationController?.topViewController === self && view.window != nil
    }

    /// Shown only by the page the user is on; `onDismiss` clears the state that asked for it.
    func showAlert(title: String, message: String?, onDismiss: @escaping @MainActor () -> Void) {
        guard isTopPage, presentedViewController == nil else { return }
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "common.actions.done"), style: .cancel) { _ in
            onDismiss()
        })
        present(alert, animated: true)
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
        for (press, direction) in [(UIPress.PressType.leftArrow, -1), (.rightArrow, 1)] {
            let recognizer = UITapGestureRecognizer(
                target: self,
                action: direction < 0 ? #selector(stepDown) : #selector(stepUp),
            )
            recognizer.allowedPressTypes = [NSNumber(value: press.rawValue)]
            collectionView.addGestureRecognizer(recognizer)
        }
        editor.delegate = self
        editor.frame = CGRect(x: -10, y: -10, width: 1, height: 1)
        editor.autocorrectionType = .no
        view.addSubview(editor)
    }

    private func edit(_ text: Binding<String>, title: String, field: SettingsRow.TextField) {
        editedText = text
        editor.text = text.wrappedValue
        editor.placeholder = field.placeholder ?? title
        editor.keyboardType = field.keyboardType
        editor.isSecureTextEntry = field.isSecure
        editor.autocapitalizationType = field.keyboardType == .default ? .sentences : .none
        editor.becomeFirstResponder()
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        editedText?.wrappedValue = textField.text ?? ""
        editedText = nil
    }

    override func updateProperties() {
        super.updateProperties()
        let sections = content(self)
        var rows: [ItemID: SettingsRow] = [:]
        var snapshot = NSDiffableDataSourceSnapshot<String, ItemID>()
        for section in sections {
            snapshot.appendSections([section.id])
            let ids = section.rows.map { ItemID(section: section.id, row: $0.id) }
            snapshot.appendItems(ids, toSection: section.id)
            for (id, row) in zip(ids, section.rows) {
                rows[id] = row
            }
        }
        snapshot.reconfigureItems(snapshot.itemIdentifiers.filter { self.rows[$0] != nil })
        let footersChanged = sections.map(\.footer) != self.sections.map(\.footer)
            || sections.map(\.header) != self.sections.map(\.header)
        self.sections = sections
        self.rows = rows
        dataSource.apply(snapshot, animatingDifferences: false)
        if footersChanged {
            collectionView.collectionViewLayout.invalidateLayout()
        }
    }

    @objc private func stepDown() {
        focusedAdjustment?(-1)
    }

    @objc private func stepUp() {
        focusedAdjustment?(1)
    }

    private var focusedAdjustment: (@MainActor (Int) -> Void)? {
        guard let indexPath = collectionView.indexPathsForVisibleItems.first(where: {
            collectionView.cellForItem(at: $0)?.isFocused == true
        }), let id = dataSource.itemIdentifier(for: indexPath), case let .adjust(_, step) = rows[id]?.kind
        else { return nil }
        return step
    }

    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        let horizontal = context.focusHeading.contains(.left) || context.focusHeading.contains(.right)
        guard horizontal, let cell = context.previouslyFocusedView as? UICollectionViewCell,
              let indexPath = collectionView.indexPath(for: cell),
              let id = dataSource.itemIdentifier(for: indexPath),
              case .adjust = rows[id]?.kind
        else { return super.shouldUpdateFocus(in: context) }
        return false
    }

    func indexPathForPreferredFocusedView(in _: UICollectionView) -> IndexPath? {
        let items = dataSource.snapshot().itemIdentifiers
        let selected = items.first { id in
            if case .choice(true, _) = rows[id]?.kind {
                return true
            }
            return false
        }
        return (selected ?? items.first { rows[$0]?.isFocusable == true }).flatMap { dataSource.indexPath(for: $0) }
    }

    func collectionView(_: UICollectionView, canFocusItemAt indexPath: IndexPath) -> Bool {
        dataSource.itemIdentifier(for: indexPath).flatMap { rows[$0] }?.isFocusable ?? false
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        guard let id = dataSource.itemIdentifier(for: indexPath), let row = rows[id], row.isEnabled else { return }
        switch row.kind {
        case let .toggle(isOn):
            isOn.wrappedValue.toggle()
        case let .link(_, destination):
            navigationController?.pushViewController(destination(), animated: true)
        case let .choice(_, select):
            select()
        case let .action(_, perform):
            perform()
        case let .text(text, field):
            edit(text, title: row.title, field: field)
        case .adjust, .info, .content:
            break
        }
    }

    private func makeCollectionView() -> UICollectionView {
        var configuration = UICollectionLayoutListConfiguration(appearance: .grouped)
        configuration.backgroundColor = .clear
        configuration.headerMode = .supplementary
        configuration.footerMode = .supplementary
        let layout = UICollectionViewCompositionalLayout { [weak self] index, environment in
            var configuration = configuration
            let section = self?.sections[safe: index]
            configuration.headerMode = section?.header == nil ? .none : .supplementary
            configuration.footerMode = section?.footer == nil ? .none : .supplementary
            return .list(using: configuration, layoutEnvironment: environment)
        }
        let collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.backgroundColor = .clear
        collectionView.remembersLastFocusedIndexPath = true
        collectionView.contentInset = UIEdgeInsets(top: 8, left: 0, bottom: 48, right: 0)
        return collectionView
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<String, ItemID> {
        let cell = UICollectionView.CellRegistration<SettingsRowCell, ItemID> { [weak self] cell, _, id in
            guard let row = self?.rows[id] else { return }
            cell.configure(row)
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader,
        ) { [weak self] view, _, indexPath in
            var content = UIListContentConfiguration.groupedHeader()
            content.text = self?.sections[safe: indexPath.section]?.header
            view.contentConfiguration = content
        }
        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter,
        ) { [weak self] view, _, indexPath in
            var content = UIListContentConfiguration.groupedFooter()
            content.text = self?.sections[safe: indexPath.section]?.footer
            view.contentConfiguration = content
        }
        let dataSource = UICollectionViewDiffableDataSource<String, ItemID>(collectionView: collectionView) {
            collectionView, indexPath, id in
            collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: id)
        }
        dataSource.supplementaryViewProvider = { collectionView, kind, indexPath in
            kind == UICollectionView.elementKindSectionHeader
                ? collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
                : collectionView.dequeueConfiguredReusableSupplementary(using: footer, for: indexPath)
        }
        return dataSource
    }
}

extension UICollectionViewCell {
    /// Lists run to the bottom edge of the screen, past the safe area that would otherwise inflate the cells there.
    func ignoreSafeArea() {
        var views: [UIView] = [self]
        while let view = views.popLast() {
            view.insetsLayoutMarginsFromSafeArea = false
            if view === self || view === contentView || view.superview === contentView {
                views.append(contentsOf: view === self ? [contentView] : view.subviews)
            }
        }
    }
}

private final class KeyboardField: UITextField {
    override var canBecomeFocused: Bool {
        false
    }
}

private final class SettingsRowCell: UICollectionViewListCell {
    private var row: SettingsRow?

    func configure(_ row: SettingsRow) {
        self.row = row
        setNeedsUpdateConfiguration()
    }

    override func updateConfiguration(using state: UICellConfigurationState) {
        guard let row else { return }
        if case let .content(view) = row.kind {
            contentConfiguration = UIHostingConfiguration { view }.margins(.all, 0)
            ignoreSafeArea()
            backgroundConfiguration = .clear()
            accessories = []
            return
        }
        backgroundConfiguration = .listGroupedCell().updated(for: state)
        var content = UIListContentConfiguration.subtitleCell().updated(for: state)
        content.text = row.title
        content.secondaryText = row.subtitle
        content.image = row.symbol.flatMap { UIImage(systemName: $0) }
        if let tint = row.tint, !state.isFocused {
            content.imageProperties.tintColor = tint
        }
        content.imageProperties.reservedLayoutSize = CGSize(width: 44, height: 0)
        content.secondaryTextProperties.numberOfLines = 0
        content.textToSecondaryTextVerticalPadding = 6
        if !row.isEnabled {
            content.textProperties.color = .tertiaryLabel
            content.secondaryTextProperties.color = .tertiaryLabel
        }
        accessories = accessories(for: row, focused: state.isFocused)
        if row.isLoading {
            let spinner = UIActivityIndicatorView(style: .medium)
            spinner.color = state.isFocused ? .black : .secondaryLabel
            spinner.startAnimating()
            accessories.insert(.customView(configuration: .init(customView: spinner, placement: .trailing())), at: 0)
        }
        if case let .action(destructive, _) = row.kind {
            content.textProperties.alignment = .center
            content.textProperties.font = .preferredFont(forTextStyle: .headline)
            if destructive, !state.isFocused {
                content.textProperties.color = .systemRed
            }
        }
        contentConfiguration = content
        ignoreSafeArea()
        accessibilityTraits = row.isEnabled ? [] : .notEnabled
        if case .choice(true, _) = row.kind {
            accessibilityTraits.insert(.selected)
        }
    }

    private func accessories(for row: SettingsRow, focused: Bool) -> [UICellAccessory] {
        let tint: UIColor = focused ? .black.withAlphaComponent(0.6) : .secondaryLabel
        switch row.kind {
        case let .toggle(isOn):
            return [.label(
                text: String(localized: isOn.wrappedValue ? "common.on" : "common.off"),
                options: .init(tintColor: tint),
            )]
        case let .link(value, _):
            return (value.map { [UICellAccessory.label(text: $0, options: .init(tintColor: tint))] } ?? [])
                + [.disclosureIndicator(options: .init(tintColor: tint))]
        case let .choice(isSelected, _):
            return isSelected ? [.checkmark()] : []
        case let .adjust(value, _):
            return [.customView(configuration: .init(
                customView: Self.adjustValue(value, tint: tint, showsArrows: focused),
                placement: .trailing(),
                reservedLayoutWidth: .actual,
                maintainsFixedSize: true,
            ))]
        case let .info(value):
            return value.map { [.label(text: $0, options: .init(tintColor: .secondaryLabel))] } ?? []
        case let .text(text, field):
            let value = text.wrappedValue
            guard !value.isEmpty else {
                return field.placeholder.map { [.label(
                    text: $0,
                    options: .init(tintColor: tint.withAlphaComponent(0.5)),
                )] } ?? []
            }
            return [.label(
                text: field.isSecure ? String(repeating: "•", count: value.count) : value,
                options: .init(tintColor: tint),
            )]
        case .action, .content:
            return []
        }
    }

    private static func adjustValue(_ value: String, tint: UIColor, showsArrows: Bool) -> UIView {
        let label = UILabel()
        label.text = value
        label.font = .monospacedDigitSystemFont(
            ofSize: UIFont.preferredFont(forTextStyle: .body).pointSize, weight: .regular,
        )
        label.textColor = tint
        let symbol = UIImage.SymbolConfiguration(textStyle: .callout, scale: .small)
        let arrows = ["chevron.left", "chevron.right"].map { name in
            let view = UIImageView(image: UIImage(systemName: name, withConfiguration: symbol))
            view.tintColor = tint
            view.alpha = showsArrows ? 1 : 0
            return view
        }
        label.textAlignment = .center
        label.widthAnchor.constraint(greaterThanOrEqualToConstant: 130).isActive = true
        let stack = UIStackView(arrangedSubviews: [arrows[0], label, arrows[1]])
        stack.spacing = 14
        stack.alignment = .center
        stack.frame.size = stack.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        return stack
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
