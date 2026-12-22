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
        case button(value: String?, disclosure: Bool, perform: @MainActor () -> Void)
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

    struct MenuAction {
        var title: String
        var symbol: String?
        var isDestructive = false
        var perform: @MainActor () -> Void
    }

    var id: String
    var title: String
    var subtitle: String?
    var footnote: String?
    var symbol: String?
    var tint: UIColor?
    var image: UIImage?
    var valueTint: UIColor?
    var isChecked = false
    var isEnabled = true
    var isLoading = false
    var kind: Kind
    /// Moves the row by an offset among the movable rows of its section.
    var move: (@MainActor (Int) -> Void)?
    var menuActions: [MenuAction] = []

    static func toggle(
        _ id: String,
        title: String,
        subtitle: String? = nil,
        footnote: String? = nil,
        isOn: Binding<Bool>,
    ) -> SettingsRow {
        SettingsRow(id: id, title: title, subtitle: subtitle, footnote: footnote, kind: .toggle(isOn))
    }

    static func link(
        _ id: String,
        title: String,
        subtitle: String? = nil,
        footnote: String? = nil,
        value: String? = nil,
        destination: @escaping @MainActor () -> UIViewController,
    ) -> SettingsRow {
        SettingsRow(
            id: id,
            title: title,
            subtitle: subtitle,
            footnote: footnote,
            kind: .link(value: value, destination: destination),
        )
    }

    static func button(
        _ id: String,
        title: String,
        subtitle: String? = nil,
        footnote: String? = nil,
        value: String? = nil,
        disclosure: Bool = true,
        perform: @escaping @MainActor () -> Void,
    ) -> SettingsRow {
        SettingsRow(
            id: id, title: title, subtitle: subtitle, footnote: footnote,
            kind: .button(value: value, disclosure: disclosure, perform: perform),
        )
    }

    static func action(
        _ id: String,
        title: String,
        subtitle: String? = nil,
        footnote: String? = nil,
        destructive: Bool = false,
        perform: @escaping @MainActor () -> Void,
    ) -> SettingsRow {
        SettingsRow(
            id: id,
            title: title,
            subtitle: subtitle,
            footnote: footnote,
            kind: .action(destructive: destructive, perform: perform),
        )
    }

    static func adjust(
        _ id: String,
        title: String,
        subtitle: String? = nil,
        footnote: String? = nil,
        value: String,
        step: @escaping @MainActor (Int) -> Void,
    ) -> SettingsRow {
        SettingsRow(
            id: id,
            title: title,
            subtitle: subtitle,
            footnote: footnote,
            kind: .adjust(value: value, step: step),
        )
    }

    static func text(
        _ id: String,
        title: String,
        subtitle: String? = nil,
        footnote: String? = nil,
        text: Binding<String>,
        field: TextField = TextField(),
    ) -> SettingsRow {
        SettingsRow(id: id, title: title, subtitle: subtitle, footnote: footnote, kind: .text(text, field: field))
    }

    static func info(
        _ id: String,
        title: String,
        subtitle: String? = nil,
        footnote: String? = nil,
        value: String? = nil,
    ) -> SettingsRow {
        SettingsRow(id: id, title: title, subtitle: subtitle, footnote: footnote, kind: .info(value: value))
    }

    static func note(_ id: String, text: String) -> SettingsRow {
        .content(id) {
            Text(verbatim: text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, contentInset)
        }
    }

    /// Lines content rows up with the text of the other rows and the section headers.
    static let contentInset: CGFloat = 30

    static func content(_ id: String, @ViewBuilder content: () -> some View) -> SettingsRow {
        SettingsRow(id: id, title: "", kind: .content(AnyView(content())))
    }

    static func picker<Value: Hashable>(
        _ id: String,
        title: String,
        subtitle: String? = nil,
        footnote: String? = nil,
        selection: Binding<Value>,
        options: [Value],
        optionTitle: @escaping (Value) -> String,
    ) -> SettingsRow {
        .link(id, title: title, subtitle: subtitle, footnote: footnote, value: optionTitle(selection.wrappedValue)) {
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

    func movable(_ move: (@MainActor (Int) -> Void)?) -> SettingsRow {
        var row = self
        row.move = move
        return row
    }

    func menu(_ actions: [MenuAction]) -> SettingsRow {
        var row = self
        row.menuActions = actions
        return row
    }

    func image(_ image: UIImage?) -> SettingsRow {
        var row = self
        row.image = image
        return row
    }

    func valueTint(_ tint: UIColor?) -> SettingsRow {
        var row = self
        row.valueTint = tint
        return row
    }

    func checked(_ isChecked: Bool) -> SettingsRow {
        var row = self
        row.isChecked = isChecked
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
        case .info: isEnabled && move != nil
        case .content: false
        default: isEnabled
        }
    }
}

final class SettingsPageController: UIViewController, UICollectionViewDelegate, UITextFieldDelegate,
    UIGestureRecognizerDelegate
{
    private nonisolated struct ItemID: Hashable {
        let section: String
        let row: String
    }

    enum Style {
        case page
        case panel
    }

    var style = Style.page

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
    var onDidAppear: (@MainActor () -> Void)?
    private var appearTask: Task<Void, Never>?
    private var moving: (id: ItemID, origin: Int)?
    private var titleLabel: UILabel?

    override var title: String? {
        didSet {
            titleLabel?.text = title
            if style == .panel, isViewLoaded, title != oldValue {
                setNeedsUpdateProperties()
            }
        }
    }

    var isMoving: Bool {
        moving != nil
    }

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

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        onDidAppear?()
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

    func confirm(
        _ title: String?,
        message: String? = nil,
        style: UIAlertController.Style = .alert,
        actions: [(title: String, isDestructive: Bool, perform: @MainActor () -> Void)],
    ) {
        guard presentedViewController == nil else { return }
        let alert = UIAlertController(title: title, message: message, preferredStyle: style)
        for action in actions {
            alert.addAction(UIAlertAction(
                title: action.title,
                style: action.isDestructive ? .destructive : .default,
            ) { [weak self] _ in
                self?.whenFocusReturns(action.perform)
            })
        }
        alert.addAction(UIAlertAction(title: String(localized: "common.actions.cancel"), style: .cancel))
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
        if let root = navigationController?.viewControllers.first as? SettingsPageController, root.style == .panel {
            style = .panel
        }
        switch style {
        case .page:
            titleLabel = SettingsListLayout.install(collectionView, in: self, column: .secondary)
        case .panel:
            collectionView.contentInset = UIEdgeInsets(top: 8, left: 28, bottom: 32, right: 28)
            PanelList.install(collectionView, in: self)
        }
        for (press, direction) in [(UIPress.PressType.leftArrow, -1), (.rightArrow, 1)] {
            let recognizer = UITapGestureRecognizer(
                target: self,
                action: direction < 0 ? #selector(stepDown) : #selector(stepUp),
            )
            recognizer.allowedPressTypes = [NSNumber(value: press.rawValue)]
            collectionView.addGestureRecognizer(recognizer)
        }
        var moveControls = [(UIPress.PressType.upArrow, #selector(moveUp)), (.downArrow, #selector(moveDown))]
        if style == .panel {
            moveControls.append((.menu, #selector(cancelMove)))
        }
        for (press, action) in moveControls {
            let recognizer = UITapGestureRecognizer(target: self, action: action)
            recognizer.allowedPressTypes = [NSNumber(value: press.rawValue)]
            recognizer.delegate = self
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
        var sections = content(self).flatMap(splitAtFootnotes).map(withMoveHint)
        if style == .panel, !sections.isEmpty, sections[0].header == nil {
            sections[0].header = title
        }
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
        if let moving, rows[moving.id] == nil {
            self.moving = nil
        }
        dataSource.apply(snapshot, animatingDifferences: isMoving)
        if footersChanged {
            refreshSupplementaryViews()
        }
    }

    private func refreshSupplementaryViews() {
        for kind in [UICollectionView.elementKindSectionHeader, UICollectionView.elementKindSectionFooter] {
            for indexPath in collectionView.indexPathsForVisibleSupplementaryElements(ofKind: kind) {
                guard let view = collectionView.supplementaryView(forElementKind: kind, at: indexPath)
                    as? UICollectionViewListCell,
                    var content = view.contentConfiguration as? UIListContentConfiguration else { continue }
                let section = sections[safe: indexPath.section]
                content.text = kind == UICollectionView.elementKindSectionHeader ? section?.header : section?.footer
                view.contentConfiguration = content
            }
        }
        collectionView.collectionViewLayout.invalidateLayout()
    }

    private func splitAtFootnotes(_ section: SettingsSection) -> [SettingsSection] {
        guard section.rows.contains(where: { $0.footnote != nil }) else { return [section] }
        var parts: [SettingsSection] = []
        var rows: [SettingsRow] = []
        let close = { (footer: String?) in
            guard let first = rows.first else { return }
            let id = parts.isEmpty ? section.id : "\(section.id)#\(first.id)"
            parts.append(SettingsSection(id, header: parts.isEmpty ? section.header : nil, footer: footer, rows: rows))
            rows = []
        }
        for row in section.rows {
            rows.append(row)
            if let footnote = row.footnote {
                close(footnote)
            }
        }
        if rows.isEmpty, let footer = section.footer, let last = parts.indices.last {
            parts[last].footer = [parts[last].footer, footer].compactMap(\.self).joined(separator: "\n")
        } else {
            close(section.footer)
        }
        return parts
    }

    private func withMoveHint(_ section: SettingsSection) -> SettingsSection {
        guard section.rows.contains(where: { $0.move != nil }) else { return section }
        var section = section
        let hint = moving?.id.section == section.id
            ? String(localized: "settings.reorder.moving") : String(localized: "settings.reorder.hint")
        section.footer = [section.footer, hint].compactMap(\.self).joined(separator: "\n")
        return section
    }

    private func movableIDs(in section: String) -> [ItemID] {
        (sections.first { $0.id == section }?.rows ?? [])
            .filter { $0.move != nil }
            .map { ItemID(section: section, row: $0.id) }
    }

    func collectionView(
        _: UICollectionView,
        contextMenuConfigurationForItemsAt indexPaths: [IndexPath],
        point _: CGPoint,
    ) -> UIContextMenuConfiguration? {
        guard !isMoving, indexPaths.count == 1, let id = dataSource.itemIdentifier(for: indexPaths[0]),
              let row = rows[id], row.isEnabled, row.move != nil || !row.menuActions.isEmpty
        else { return nil }
        return UIContextMenuConfiguration(actionProvider: { [weak self] _ in
            self?.menu(for: id, row: row)
        })
    }

    private func menu(for id: ItemID, row: SettingsRow) -> UIMenu {
        let action = { [weak self] (
            title: String,
            symbol: String?,
            isDestructive: Bool,
            perform: @escaping @MainActor () -> Void,
        ) in
            UIAction(
                title: title,
                image: symbol.flatMap { UIImage(systemName: $0) },
                attributes: isDestructive ? .destructive : [],
            ) { _ in
                self?.whenFocusReturns(perform)
            }
        }
        var moves: [UIAction] = []
        if let move = row.move {
            let ids = movableIDs(in: id.section)
            let index = ids.firstIndex(of: id) ?? 0
            if ids.count > 1 {
                moves.append(action(String(localized: "settings.reorder.move"), "arrow.up.arrow.down", false) {
                    [weak self] in self?.beginMove(id)
                })
            }
            if index > 0 {
                moves.append(action(String(localized: "settings.reorder.moveToTop"), "arrow.up.to.line", false) {
                    move(-index)
                })
            }
            if index < ids.count - 1 {
                moves.append(action(String(localized: "settings.reorder.moveToBottom"), "arrow.down.to.line", false) {
                    move(ids.count - 1 - index)
                })
            }
        }
        let others = row.menuActions.map { action($0.title, $0.symbol, $0.isDestructive, $0.perform) }
        return UIMenu(children: [
            UIMenu(options: .displayInline, children: moves),
            UIMenu(options: .displayInline, children: others),
        ])
    }

    private func beginMove(_ id: ItemID) {
        guard rows[id]?.move != nil, let origin = movableIDs(in: id.section).firstIndex(of: id) else { return }
        moving = (id, origin)
        setNeedsUpdateProperties()
    }

    @objc private func moveUp() {
        step(-1)
    }

    @objc private func moveDown() {
        step(1)
    }

    private func step(_ offset: Int) {
        guard let moving, let move = rows[moving.id]?.move else { return }
        let ids = movableIDs(in: moving.id.section)
        guard let index = ids.firstIndex(of: moving.id), ids.indices.contains(index + offset) else { return }
        move(offset)
    }

    private func drop() {
        moving = nil
        setNeedsUpdateProperties()
    }

    @objc func cancelMove() {
        guard let moving else { return }
        if let index = movableIDs(in: moving.id.section).firstIndex(of: moving.id), index != moving.origin {
            rows[moving.id]?.move?(moving.origin - index)
        }
        drop()
    }

    func gestureRecognizerShouldBegin(_: UIGestureRecognizer) -> Bool {
        isMoving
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
        guard !isMoving else { return false }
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
        let focusable = items.first { rows[$0]?.isFocusable == true } ?? items.first
        return (selected ?? focusable).flatMap { dataSource.indexPath(for: $0) }
    }

    /// A page with only messages still takes focus, so Back can leave it.
    func collectionView(_: UICollectionView, canFocusItemAt indexPath: IndexPath) -> Bool {
        guard let row = dataSource.itemIdentifier(for: indexPath).flatMap({ rows[$0] }) else { return false }
        return row.isFocusable || !rows.values.contains(where: \.isFocusable)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        guard let id = dataSource.itemIdentifier(for: indexPath), let row = rows[id], row.isEnabled else { return }
        guard !isMoving else {
            drop()
            return
        }
        switch row.kind {
        case let .toggle(isOn):
            isOn.wrappedValue.toggle()
        case let .link(_, destination):
            navigationController?.pushViewController(destination(), animated: true)
        case let .button(_, _, perform):
            perform()
        case let .choice(_, select):
            select()
        case let .action(_, perform):
            perform()
        case let .text(text, field):
            edit(text, title: row.title, field: field)
        case .info:
            beginMove(id)
        case .adjust, .content:
            break
        }
    }

    private func moveState(of id: ItemID) -> SettingsRowCell.MoveState {
        guard let moving else { return .none }
        guard moving.id == id else { return .dimmed }
        let ids = movableIDs(in: id.section)
        return .lifted(canMoveUp: ids.first != id, canMoveDown: ids.last != id)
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
            let layoutSection = NSCollectionLayoutSection.list(
                using: configuration, layoutEnvironment: environment,
            )
            if index == 0, self?.style == .page {
                layoutSection.contentInsets.top = 0
            }
            return layoutSection
        }
        let collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.backgroundColor = .clear
        collectionView.remembersLastFocusedIndexPath = true
        collectionView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 48, right: 0)
        return collectionView
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<String, ItemID> {
        let cell = UICollectionView.CellRegistration<SettingsRowCell, ItemID> { [weak self] cell, _, id in
            guard let self, let row = rows[id] else { return }
            cell.configure(row, moveState: moveState(of: id))
            cell.accessibilityCustomActions = row.move.map { move in
                let ids = self.movableIDs(in: id.section)
                let index = ids.firstIndex(of: id) ?? 0
                return [
                    index > 0 ? UIAccessibilityCustomAction(
                        name: String(localized: "settings.interface.homeRows.moveUp"),
                    ) { _ in move(-1)
                        return true
                    } : nil,
                    index < ids.count - 1 ? UIAccessibilityCustomAction(
                        name: String(localized: "settings.interface.homeRows.moveDown"),
                    ) { _ in move(1)
                        return true
                    } : nil,
                ].compactMap(\.self)
            }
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
    enum MoveState: Equatable {
        case none
        case lifted(canMoveUp: Bool, canMoveDown: Bool)
        case dimmed
    }

    private var row: SettingsRow?
    private var moveState = MoveState.none
    private lazy var moveArrows = ["chevron.compact.up", "chevron.compact.down"].map { name in
        let view = UIImageView(image: UIImage(
            systemName: name,
            withConfiguration: UIImage.SymbolConfiguration(textStyle: .title2, scale: .large),
        ))
        view.tintColor = .label
        view.alpha = 0
        addSubview(view)
        return view
    }

    private var isLifted: Bool {
        if case .lifted = moveState {
            true
        } else {
            false
        }
    }

    func configure(_ row: SettingsRow, moveState: MoveState) {
        self.row = row
        let changed = moveState != self.moveState
        self.moveState = moveState
        setNeedsUpdateConfiguration()
        guard changed else { return }
        let (up, down) = if case let .lifted(up, down) = moveState {
            (up, down)
        } else {
            (false, false)
        }
        if isLifted {
            moveArrows.forEach { bringSubviewToFront($0) }
        }
        layer.zPosition = isLifted ? 1 : 0
        UIView.animate(withDuration: 0.2) { [self] in
            transform = isLifted ? Self.lift : .identity
            contentView.alpha = moveState == .dimmed ? 0.4 : 1
            moveArrows[0].alpha = up ? 1 : 0
            moveArrows[1].alpha = down ? 1 : 0
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard isLifted else { return }
        let gap = moveArrows[0].bounds.height / 2 + 8
        moveArrows[0].center = CGPoint(x: bounds.midX, y: -gap)
        moveArrows[1].center = CGPoint(x: bounds.midX, y: bounds.maxY + gap)
    }

    override func apply(_ layoutAttributes: UICollectionViewLayoutAttributes) {
        super.apply(layoutAttributes)
        layer.zPosition = isLifted ? 1 : CGFloat(layoutAttributes.zIndex)
        if isLifted {
            transform = Self.lift
        }
    }

    private static let lift = CGAffineTransform(scaleX: 1.03, y: 1.03)

    override func updateConfiguration(using state: UICellConfigurationState) {
        guard let row else { return }
        if case let .content(view) = row.kind {
            let isFocused = state.isFocused
            contentConfiguration = UIHostingConfiguration {
                view.environment(\.colorScheme, isFocused ? .light : .dark)
            }
            .margins(.vertical, isFocused ? 16 : 0)
            .margins(.horizontal, 0)
            ignoreSafeArea()
            backgroundConfiguration = isFocused ? .listGroupedCell().updated(for: state) : .clear()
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
        if let image = row.image {
            content.image = image
            content.imageProperties.maximumSize = CGSize(width: 60, height: 60)
            content.imageProperties.reservedLayoutSize = CGSize(width: 60, height: 60)
            content.imageProperties.cornerRadius = 10
        }
        content.secondaryTextProperties.numberOfLines = 0
        content.textToSecondaryTextVerticalPadding = 6
        if !row.isEnabled {
            content.textProperties.color = .tertiaryLabel
            content.secondaryTextProperties.color = .tertiaryLabel
        }
        accessories = accessories(for: row, focused: state.isFocused)
        if row.isChecked {
            accessories.insert(.checkmark(), at: 0)
        }
        if row.isLoading {
            let spinner = UIActivityIndicatorView(style: .medium)
            spinner.color = state.isFocused ? .black : .secondaryLabel
            spinner.startAnimating()
            accessories.insert(.customView(configuration: .init(customView: spinner, placement: .trailing())), at: 0)
        }
        if case let .action(destructive, _) = row.kind, destructive, !state.isFocused {
            content.textProperties.color = .systemRed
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
        case let .button(value, disclosure, _):
            return (value.map { [UICellAccessory.label(text: $0, options: .init(tintColor: tint))] } ?? [])
                + (disclosure ? [.disclosureIndicator(options: .init(tintColor: tint))] : [])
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
            return value.map { [.label(text: $0, options: .init(tintColor: row.valueTint ?? tint))] } ?? []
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
