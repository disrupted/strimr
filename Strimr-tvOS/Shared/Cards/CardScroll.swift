import SwiftUI
import UIKit

/// How far a card collection has scrolled, for a SwiftUI header drawn over it. Hosted inside the collection view,
/// SwiftUI loses track of which header button has focus and stops drawing it. Read the offset through
/// `followsScroll(of:)` only, so a scrolling frame does not update the header itself.
@Observable
final class CardScroll {
    var offset: CGFloat = 0

    /// Scrolls done inside a UIKit animation report their end offset once, so the header animates along.
    func update(from scrollView: UIScrollView) {
        let offset = scrollView.contentOffset.y + scrollView.adjustedContentInset.top
        let duration = UIView.inheritedAnimationDuration
        if duration > 0 {
            withAnimation(.easeInOut(duration: duration)) { self.offset = offset }
        } else {
            self.offset = offset
        }
    }

    /// The header is outside the scroll view, so focus moving up into it would not scroll it back into view.
    static func revealTop(of scrollView: UIScrollView) {
        let top = -scrollView.adjustedContentInset.top
        guard scrollView.contentOffset.y != top else { return }
        UIView.animate(withDuration: 0.3) {
            scrollView.contentOffset.y = top
            scrollView.layoutIfNeeded()
        }
    }

    /// A sideways move from the header with nothing beside it would otherwise fall into the cards below. Moves from
    /// beside the collection, such as a sidebar, still enter it.
    static func isSidewaysMoveFromHeader(_ context: UIFocusUpdateContext, into scrollView: UIScrollView) -> Bool {
        guard !context.focusHeading.isDisjoint(with: [.left, .right]),
              let previous = context.previouslyFocusedItem,
              let container = previous.focusItemContainer
        else { return false }
        let frame = container.coordinateSpace.convert(previous.frame, to: scrollView)
        return frame.midX > scrollView.bounds.minX && frame.midX < scrollView.bounds.maxX
    }
}

extension View {
    func followsScroll(of scroll: CardScroll) -> some View {
        modifier(CardScrollFollower(scroll: scroll))
    }
}

private struct CardScrollFollower: ViewModifier {
    let scroll: CardScroll

    func body(content: Content) -> some View {
        content.offset(y: -scroll.offset)
    }
}
