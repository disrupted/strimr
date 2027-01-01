import UIKit

/// Steps along with the finger on the touch surface: a long swipe moves several steps, a short flick one.
final class StepPanGestureRecognizer: UIPanGestureRecognizer, UIGestureRecognizerDelegate {
    private static let flickVelocity: CGFloat = 300
    private let stepDistance: CGFloat
    private let onStep: (Int) -> Void
    private var stepsTaken = 0

    init(stepDistance: CGFloat = 150, onStep: @escaping (Int) -> Void) {
        self.stepDistance = stepDistance
        self.onStep = onStep
        super.init(target: nil, action: nil)
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
        delegate = self
        addTarget(self, action: #selector(moved))
    }

    func gestureRecognizerShouldBegin(_: UIGestureRecognizer) -> Bool {
        let velocity = velocity(in: view)
        return abs(velocity.x) > abs(velocity.y)
    }

    @objc private func moved() {
        switch state {
        case .began:
            stepsTaken = 0
        case .changed:
            let steps = Int(translation(in: view).x / stepDistance)
            guard steps != stepsTaken else { return }
            onStep(steps - stepsTaken)
            stepsTaken = steps
        case .ended:
            let velocity = velocity(in: view).x
            if stepsTaken == 0, abs(velocity) > Self.flickVelocity {
                onStep(velocity > 0 ? 1 : -1)
            }
        default:
            break
        }
    }
}
