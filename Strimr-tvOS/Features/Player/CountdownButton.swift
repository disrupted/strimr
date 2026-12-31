import UIKit

/// A button that fills up until its action happens on its own.
final class CountdownButton: UIButton {
    private let fill = UIView()
    private let rest = CALayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        fill.isUserInteractionEnabled = false
        fill.clipsToBounds = true
        fill.layer.cornerCurve = .continuous
        fill.isHidden = true
        rest.backgroundColor = UIColor(white: 0, alpha: 0.28).cgColor
        fill.layer.addSublayer(rest)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Below the label, but above the background, which the system replaces when the button takes focus.
    override func layoutSubviews() {
        super.layoutSubviews()
        guard let titleLabel, let content = titleLabel.superview else { return }
        if fill.superview !== content {
            content.insertSubview(fill, at: 0)
        }
        // The focused background reaches a little past the button.
        fill.frame = content.convert(bounds, from: self).insetBy(dx: -3, dy: -3)
        fill.layer.cornerRadius = fill.bounds.height / 2
        let isRightToLeft = effectiveUserInterfaceLayoutDirection == .rightToLeft
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rest.anchorPoint = CGPoint(x: isRightToLeft ? 0 : 1, y: 0.5)
        rest.bounds.size = fill.bounds.size
        rest.position = CGPoint(x: isRightToLeft ? 0 : fill.bounds.maxX, y: fill.bounds.midY)
        CATransaction.commit()
    }

    func startCountdown(seconds: Int) {
        fill.isHidden = false
        let animation = CABasicAnimation(keyPath: "transform.scale.x")
        animation.fromValue = 1
        animation.toValue = 0
        animation.duration = TimeInterval(seconds)
        animation.fillMode = .forwards
        animation.isRemovedOnCompletion = false
        rest.add(animation, forKey: "countdown")
    }

    func stopCountdown() {
        fill.alpha = 0
    }
}
