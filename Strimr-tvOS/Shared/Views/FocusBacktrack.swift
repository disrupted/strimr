import UIKit

/// Reversing a move returns to where it came from, however the rows line up. tvOS picks the nearest item in the
/// pressed direction instead, so up from a summary under a row of tabs lands on whichever tab is above it.
/// Controllers call `allows` from `shouldUpdateFocus(in:)` and prefer `target(in:)` in `preferredFocusEnvironments`.
/// Their own targets either win over the origin (`fixed`) or apply when no move is reversed (`otherwise`).
@MainActor
enum FocusBacktrack {
    private struct Move {
        weak var origin: UIView?
        weak var destination: UIView?
        let heading: UIFocusHeading
    }

    private static let directions: [UIFocusHeading] = [.up, .down, .left, .right]
    private static var lastMove: Move?
    private static var observer: NSObjectProtocol?
    private weak static var redirectedContext: UIFocusUpdateContext?
    private weak static var pendingTarget: UIView?

    static func allows(
        _ context: UIFocusUpdateContext,
        in controller: UIViewController,
        fixed fixedTarget: () -> UIView? = { nil },
        otherwise target: () -> UIView? = { nil },
    ) -> Bool {
        observeMoves()
        guard context !== redirectedContext else { return false }
        guard context.nextFocusedView != nil, context.previouslyFocusedView?.isDescendant(of: controller.view) == true,
              let target = fixedTarget() ?? reversedOrigin(for: context) ?? target(),
              target !== context.nextFocusedView,
              target.isDescendant(of: controller.view)
        else { return true }
        redirectedContext = context
        redirect(context, to: target, in: controller)
        return false
    }

    static func target(in controller: UIViewController) -> UIView? {
        pendingTarget.flatMap { $0.isDescendant(of: controller.view) && isAvailable($0) ? $0 : nil }
    }

    /// tvOS ignores focus requests from views that don't hold the focus, so the controller around both views asks.
    static func redirect(_ context: UIFocusUpdateContext, to target: UIView, in controller: UIViewController) {
        guard pendingTarget !== target else { return }
        pendingTarget = target
        let move = direction(of: context.focusHeading).map {
            Move(origin: context.previouslyFocusedView, destination: target, heading: $0)
        }
        DispatchQueue.main.async {
            controller.setNeedsFocusUpdate()
            controller.updateFocusIfNeeded()
            pendingTarget = nil
            if target.isFocused {
                lastMove = move
            }
        }
    }

    private static func reversedOrigin(for context: UIFocusUpdateContext) -> UIView? {
        guard let move = lastMove, let origin = move.origin, let heading = direction(of: context.focusHeading),
              heading == opposite(of: move.heading), context.previouslyFocusedView === move.destination,
              isAvailable(origin)
        else { return nil }
        return origin
    }

    private static func observeMoves() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: UIFocusSystem.didUpdateNotification,
            object: nil,
            queue: .main,
        ) { notification in
            let context = notification.userInfo?[UIFocusSystem.focusUpdateContextUserInfoKey] as? UIFocusUpdateContext
            MainActor.assumeIsolated {
                guard let context, let heading = direction(of: context.focusHeading),
                      let origin = context.previouslyFocusedView, let destination = context.nextFocusedView
                else {
                    lastMove = nil
                    return
                }
                lastMove = Move(origin: origin, destination: destination, heading: heading)
            }
        }
    }

    static func direction(of heading: UIFocusHeading) -> UIFocusHeading? {
        let matches = directions.filter { heading.contains($0) }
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

    static func isAvailable(_ view: UIView) -> Bool {
        guard view.window != nil, view.canBecomeFocused else { return false }
        var current: UIView? = view
        while let candidate = current {
            if candidate.isHidden || candidate.alpha < 0.01 || !candidate.isUserInteractionEnabled {
                return false
            }
            current = candidate.superview
        }
        return true
    }
}
