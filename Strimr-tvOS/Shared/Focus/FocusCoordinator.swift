import UIKit

/// Gives every screen the same focus rules. tvOS only looks straight ahead, so without them up from a card on the right
/// skips the season buttons on the left.
///
/// 1. Up and down never skip a row.
/// 2. A row with a main action or a selected item is always entered there.
/// 3. Otherwise, reversing a move returns to where it came from, unless that skips a row.
///
/// Guides beside the focused control lead tvOS there. Refusing a move is only the fallback for places guides don't
/// reach,
/// since a refused move opens the sidebar on the root page of a tab.
///
/// A controller lists its rows from top to bottom, returns `allows(_:)` from `shouldUpdateFocus(in:)` and prefers
/// `target`
/// in `preferredFocusEnvironments`.
@MainActor
final class FocusCoordinator {
    private struct Move {
        weak var origin: UIView?
        weak var destination: UIView?
        let heading: UIFocusHeading
    }

    private static var lastMove: Move?
    private weak static var refusedContext: UIFocusUpdateContext?
    private weak static var pendingTarget: UIView?
    private static var historyObserver: NSObjectProtocol?

    private weak var controller: UIViewController?
    private let rows: () -> [FocusRow]
    private let lastFocused = NSMapTable<UIView, UIView>.weakToWeakObjects()
    private var observers: [NSObjectProtocol] = []
    private var guides: [FocusCoordinatorGuide] = []
    private weak var lastFocusedInPage: UIView?
    private var lastFocusedRow: FocusRow?

    init(_ controller: UIViewController, rows: @escaping () -> [FocusRow] = { [] }) {
        self.controller = controller
        self.rows = rows
        Self.recordMoves()
        observers = [
            Self.observe(UIFocusSystem.didUpdateNotification) { [weak self] in
                if self?.returnFocus($0) != true {
                    self?.remember($0.nextFocusedView)
                }
                self?.updateGuides()
            },
            Self.observe(UIFocusSystem.movementDidFailNotification) { [weak self] in self?.recover($0) },
        ]
    }

    isolated deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    /// Where a refused move goes instead, or where the focus left the page when it comes back; an empty page's holder.
    var target: UIView? {
        guard let view = controller?.viewIfLoaded, let target = Self.pendingTarget ?? returnTarget(in: view),
              target.isDescendant(of: view), Self.isAvailable(target) else { return nil }
        return target
    }

    private func returnTarget(in view: UIView) -> UIView? {
        guard let page = view as? FocusPageView, !page.isInsidePage else { return nil }
        if page.holder.canBecomeFocused {
            return page.holder
        }
        let focused = UIFocusSystem.focusSystem(for: view)?.focusedItem as? UIView
        return focused?.isDescendant(of: view) == true ? nil : rememberedTarget
    }

    private var rememberedTarget: UIView? {
        // A reload can move the item to another cell and reuse its old one, so the row knows better than the view.
        if case let .cells(_, target) = lastFocusedRow?.content, case let .view(view) = target() {
            return view
        }
        return lastFocusedInPage
    }

    /// The control the page prefers, for its first visit.
    private static func preferredControl(of environment: any UIFocusEnvironment, depth: Int = 0) -> UIView? {
        if let view = environment as? UIView, isAvailable(view) {
            return view
        }
        guard depth < 6 else { return nil }
        return environment.preferredFocusEnvironments.lazy.compactMap {
            preferredControl(of: $0, depth: depth + 1)
        }.first
    }

    /// With the top bar, or when the card a player or menu was opened from is gone, SwiftUI doesn't ask the page and
    /// takes the first control it finds.
    private func returnFocus(_ context: UIFocusUpdateContext) -> Bool {
        guard context.previouslyFocusedItem == nil, let next = context.nextFocusedView,
              let page = controller?.viewIfLoaded as? FocusPageView, !page.isInsidePage, next.isDescendant(of: page),
              let target = rememberedTarget ?? controller.flatMap({ Self.preferredControl(of: $0) }), target !== next,
              target.isDescendant(of: page), Self.isAvailable(target)
        else { return false }
        redirect(context, to: target)
        return true
    }

    func makePageView(holdsFocusWhenEmpty: Bool = true) -> UIView {
        FocusPageView(holdsFocusWhenEmpty: holdsFocusWhenEmpty) { [weak self] in
            guard let controller = self?.controller, let view = controller.viewIfLoaded else { return [] }
            let preferred = controller.preferredFocusEnvironments.filter { $0 !== view }
            return preferred.isEmpty ? (view as? FocusPageView)?.content ?? [] : preferred
        }
    }

    func allows(_ context: UIFocusUpdateContext) -> Bool {
        guard context !== Self.refusedContext else { return false }
        guard let controller, let next = context.nextFocusedView,
              context.previouslyFocusedView?.isDescendant(of: controller.view) == true,
              let heading = Self.direction(of: context.focusHeading), let previous = context.previouslyFocusedView
        else { return true }
        let rows = rowsAhead(of: previous, heading: heading, next: next)
        guard let target = entry(of: rows) ?? reversedOrigin(of: previous, heading: heading, rows: rows)
            ?? skippedTarget(in: rows, next: next),
            target !== next, target.isDescendant(of: controller.view)
        else { return true }
        Self.refusedContext = context
        redirect(context, to: target)
        return false
    }

    /// tvOS found nothing straight ahead.
    private func recover(_ context: UIFocusUpdateContext) {
        guard controller?.viewIfLoaded?.window != nil, let previous = context.previouslyFocusedView,
              let heading = Self.direction(of: context.focusHeading) else { return }
        let rows = rowsAhead(of: previous, heading: heading, next: nil)
        guard let target = entry(of: rows) ?? skippedTarget(in: rows, next: nil) else { return }
        redirect(context, to: target)
    }

    // MARK: Rows

    /// The rows a move up or down comes to, nearest first; empty while it stays in its own row.
    private func rowsAhead(of previous: UIView, heading: UIFocusHeading, next: UIView?) -> [FocusRow] {
        guard heading == .up || heading == .down else { return [] }
        let rows = rows()
        guard let index = rows.firstIndex(where: { $0.contains(previous) }), !rows[index].keeps(previous, heading)
        else { return [] }
        if let next, rows[index].contains(next) {
            return []
        }
        return heading == .up ? rows[..<index].reversed() : rows[(index + 1)...].filter { !$0.isPassedGoingDown }
    }

    /// Where the next row is always entered.
    private func entry(of rows: [FocusRow]) -> UIView? {
        guard let row = nearest(of: rows) else { return nil }
        switch (row.entry, row.content) {
        case (.nearest, _): return nil
        case let (.first, .views(views)): return Self.firstFocusable(in: views)
        case let (.first, .cells(_, target)):
            guard case let .view(view) = target() else { return nil }
            return view
        case let (.selected(view), _): return view.flatMap { Self.isAvailable($0) ? $0 : nil }
        }
    }

    private func nearest(of rows: [FocusRow]) -> FocusRow? {
        rows.first {
            if case .empty = target(in: $0) {
                false
            } else {
                true
            }
        }
    }

    private func skippedTarget(in rows: [FocusRow], next: UIView?) -> UIView? {
        for row in rows {
            if let next, row.contains(next) {
                return nil
            }
            switch target(in: row) {
            case let .view(view): return view
            case .system: return nil
            case .empty: continue
            }
        }
        return nil
    }

    private func target(in row: FocusRow) -> FocusRow.Target {
        switch row.content {
        case let .cells(_, target):
            return target()
        case let .views(views):
            let remembered = views.first.flatMap(lastFocused.object(forKey:))
            if let remembered, row.contains(remembered), Self.isAvailable(remembered) {
                return .view(remembered)
            }
            return Self.firstFocusable(in: views).map(FocusRow.Target.view) ?? .empty
        }
    }

    private func remember(_ focused: UIView?) {
        guard let focused, let view = controller?.viewIfLoaded, !(focused is FocusHolderView),
              focused.isDescendant(of: view)
        else { return }
        lastFocusedInPage = focused
        lastFocusedRow = rows().first { $0.contains(focused) }
        guard let row = lastFocusedRow, case let .views(views) = row.content
        else { return }
        lastFocused.setObject(focused, forKey: views.first)
    }

    static func firstFocusable(in views: [UIView]) -> UIView? {
        views.lazy.compactMap { view in
            if !(view is UIScrollView) || view is ReadingScrollView, isAvailable(view) {
                return view
            }
            return firstFocusable(in: view.subviews)
        }.first
    }

    private static func isAvailable(_ view: UIView) -> Bool {
        guard view.window != nil, view.canBecomeFocused else { return false }
        return sequence(first: view, next: \.superview).allSatisfy {
            !$0.isHidden && $0.alpha >= 0.01 && $0.isUserInteractionEnabled
        }
    }

    // MARK: Guides

    private func updateGuides() {
        guard let view = controller?.viewIfLoaded, view.window != nil else { return }
        if guides.isEmpty {
            guides = [UIFocusHeading.up, .down, .left, .right].map { heading in
                FocusCoordinatorGuide { [weak self] in self?.target(from: $0, heading: heading) } edge: {
                    Self.strip(beside: $0, heading: heading, in: $1)
                }
            }
            guides.forEach(view.addLayoutGuide)
        }
        guides.forEach { $0.updateTarget() }
    }

    private static func strip(beside edge: CGRect, heading: UIFocusHeading, in bounds: CGRect) -> CGRect {
        switch heading {
        case .up: CGRect(x: bounds.minX, y: edge.minY - 3, width: bounds.width, height: 2)
        case .down: CGRect(x: bounds.minX, y: edge.maxY + 1, width: bounds.width, height: 2)
        case .left: CGRect(x: edge.minX - 3, y: bounds.minY, width: 2, height: bounds.height)
        default: CGRect(x: edge.maxX + 1, y: bounds.minY, width: 2, height: bounds.height)
        }
    }

    /// Where the next move should go; nil where tvOS gets it right.
    private func target(from focused: UIView, heading: UIFocusHeading) -> UIView? {
        guard let view = controller?.view else { return nil }
        let rows = rowsAhead(of: focused, heading: heading, next: nil)
        let target = entry(of: rows) ?? reversedOrigin(of: focused, heading: heading, rows: rows)
            ?? unreachableTarget(in: rows, from: focused.convert(focused.bounds, to: view), in: view)
        return target.flatMap { $0.isDescendant(of: view) ? $0 : nil }
    }

    /// The next row's control when nothing of that row is straight ahead.
    private func unreachableTarget(in rows: [FocusRow], from frame: CGRect, in view: UIView) -> UIView? {
        guard let target = skippedTarget(in: rows, next: nil), let row = rows.first(where: { $0.contains(target) })
        else { return nil }
        let controls = switch row.content {
        case let .views(views): Self.focusable(in: views)
        case .cells: target.superview?.subviews.filter { row.contains($0) && Self.isAvailable($0) } ?? []
        }
        let isAhead = controls.contains { control in
            let other = control.convert(control.bounds, to: view)
            return other.minX < frame.maxX && other.maxX > frame.minX
        }
        return isAhead ? nil : target
    }

    private static func focusable(in views: [UIView]) -> [UIView] {
        views.flatMap { view in
            !(view is UIScrollView) && isAvailable(view) ? [view] : focusable(in: view.subviews)
        }
    }

    // MARK: Moves

    /// tvOS ignores focus requests from views that don't hold the focus, so the controller around both views asks.
    private func redirect(_ context: UIFocusUpdateContext, to target: UIView) {
        guard Self.pendingTarget !== target else { return }
        Self.pendingTarget = target
        let move = Self.direction(of: context.focusHeading).map {
            Move(origin: context.previouslyFocusedView, destination: target, heading: $0)
        }
        DispatchQueue.main.async { [weak self, weak controller] in
            controller?.setNeedsFocusUpdate()
            controller?.updateFocusIfNeeded()
            Self.pendingTarget = nil
            if target.isFocused {
                Self.lastMove = move
                self?.updateGuides()
            }
        }
    }

    private func reversedOrigin(of previous: UIView, heading: UIFocusHeading, rows: [FocusRow]) -> UIView? {
        guard let move = Self.lastMove, let origin = move.origin, heading == Self.opposite(of: move.heading),
              previous === move.destination, Self.isAvailable(origin)
        else { return nil }
        return nearest(of: rows)?.contains(origin) == false ? nil : origin
    }

    private static func recordMoves() {
        guard historyObserver == nil else { return }
        historyObserver = observe(UIFocusSystem.didUpdateNotification) { context in
            lastMove = direction(of: context.focusHeading).flatMap { heading in
                guard let origin = context.previouslyFocusedView, let destination = context.nextFocusedView
                else { return nil }
                return Move(origin: origin, destination: destination, heading: heading)
            }
        }
    }

    private static func observe(
        _ name: Notification.Name,
        _ handler: @escaping @MainActor (UIFocusUpdateContext) -> Void,
    ) -> NSObjectProtocol {
        NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { notification in
            let context = notification.userInfo?[UIFocusSystem.focusUpdateContextUserInfoKey] as? UIFocusUpdateContext
            MainActor.assumeIsolated {
                context.map(handler)
            }
        }
    }

    private static func direction(of heading: UIFocusHeading) -> UIFocusHeading? {
        let matches = [UIFocusHeading.up, .down, .left, .right].filter(heading.contains)
        return matches.count == 1 ? matches[0] : nil
    }

    private static func opposite(of heading: UIFocusHeading) -> UIFocusHeading {
        switch heading {
        case .up: .down
        case .down: .up
        case .left: .right
        default: .left
        }
    }
}

/// SwiftUI often asks the root view of a hosted controller where the focus goes, and skips the controller.
///
/// Its holder takes the focus while the page has nothing to focus. Without any focus, left does nothing and Menu leaves
/// the app.
private final class FocusPageView: UIView {
    let holder = FocusHolderView()

    private let holdsFocusWhenEmpty: Bool
    private let entry: () -> [any UIFocusEnvironment]
    private var handover: Task<Void, Never>?

    init(holdsFocusWhenEmpty: Bool, entry: @escaping () -> [any UIFocusEnvironment]) {
        self.holdsFocusWhenEmpty = holdsFocusWhenEmpty
        self.entry = entry
        super.init(frame: .zero)
        holder.isNeeded = { [weak self] in self?.needsHolder ?? false }
        holder.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(holder)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        entry()
    }

    var content: [UIView] {
        subviews.filter { $0 !== holder }
    }

    private var needsHolder: Bool {
        holdsFocusWhenEmpty && !isInsidePage && !hasFocusableContent
    }

    var isInsidePage: Bool {
        sequence(first: self, next: \.superview).dropFirst().contains { $0 is FocusPageView }
    }

    private var hasFocusableContent: Bool {
        FocusCoordinator.firstFocusable(in: content) != nil
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        handover?.cancel()
        handover = context.nextFocusedView === holder ? Task { [weak self] in await self?.handOverFocus() } : nil
    }

    /// UIKit doesn't report when content becomes focusable.
    private func handOverFocus() async {
        while !hasFocusableContent {
            guard await (try? Task.sleep(for: .milliseconds(100))) != nil else { return }
        }
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }
}

/// Beside the content instead of around it: images that grow with a focused ancestor would all grow.
private final class FocusHolderView: UIView {
    var isNeeded: () -> Bool = { false }

    override var canBecomeFocused: Bool {
        isNeeded()
    }
}

/// A strip beside the focused control. tvOS reads its frame when it looks for the next control, so that is when the
/// strip
/// catches up with scrolling and with controls that appeared since the last move.
private final class FocusCoordinatorGuide: UIFocusGuide {
    private let findTarget: (UIView) -> UIView?
    private let strip: (_ edge: CGRect, _ bounds: CGRect) -> CGRect
    private weak var target: UIView?

    init(target: @escaping (UIView) -> UIView?, edge strip: @escaping (CGRect, CGRect) -> CGRect) {
        findTarget = target
        self.strip = strip
        super.init()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func updateTarget() {
        let newTarget = focused.flatMap(findTarget)
        guard newTarget !== target else { return }
        target = newTarget
        preferredFocusEnvironments = newTarget.map { [$0] } ?? []
    }

    override var layoutFrame: CGRect {
        updateTarget()
        guard let view = owningView, let focused, let target else { return .zero }
        // tvOS ignores guides that a scroll view covers, so the strip goes to the edge of one that ends before the
        // target.
        let scrollView = sequence(first: focused, next: \.superview).prefix { $0 !== view }
            .last { $0 is UIScrollView && !target.isDescendant(of: $0) }
        let edge = scrollView ?? focused
        return strip(edge.convert(edge.bounds, to: view), view.bounds)
    }

    private var focused: UIView? {
        guard let view = owningView, view.window != nil,
              let focused = UIFocusSystem.focusSystem(for: view)?.focusedItem as? UIView, focused.isDescendant(of: view)
        else { return nil }
        return focused
    }
}
