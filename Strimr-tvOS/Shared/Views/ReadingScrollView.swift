import UIKit

/// Text has nothing to move the focus to, so the scroll view holds it: a swipe pans, a click on up or down moves on.
/// Base class for text that shares the screen with controls.
class ReadingScrollView: UIScrollView {
    private let step: CGFloat?

    /// - Parameter step: how far a click moves; most of the visible height when nil.
    init(step: CGFloat? = nil) {
        self.step = step
        super.init(frame: .zero)
        panGestureRecognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
        contentInsetAdjustmentBehavior = .never
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var canBecomeFocused: Bool {
        true
    }

    private static func direction(of presses: Set<UIPress>) -> CGFloat? {
        switch presses.first?.type {
        case .downArrow: 1
        case .upArrow: -1
        default: nil
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard let direction = Self.direction(of: presses) else {
            super.pressesBegan(presses, with: event)
            return
        }
        let bottom = max(0, contentSize.height - bounds.height)
        let y = min(max(contentOffset.y + direction * (step ?? bounds.height * 0.8), 0), bottom)
        UIView.animate(springDuration: 0.35, bounce: 0) {
            self.contentOffset.y = y
        }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if Self.direction(of: presses) == nil {
            super.pressesEnded(presses, with: event)
        }
    }
}
