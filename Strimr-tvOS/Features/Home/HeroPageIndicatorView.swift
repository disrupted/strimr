import UIKit

/// Page dots of a hero; the dot of the current page fills up until the next auto-advance.
final class HeroPageIndicatorView: UIView {
    private static let dotSize: CGFloat = 12
    private static let currentWidth: CGFloat = 48
    private static let tertiary = UIColor(white: 1, alpha: 0.45)

    private struct Pages: Equatable {
        var index: Int
        var count: Int
        var startedAt: Date?
        var interval: TimeInterval
    }

    private let stack = UIStackView()
    private let fill = UIView()
    private var pages: Pages?

    override init(frame: CGRect) {
        super.init(frame: frame)
        stack.spacing = Self.dotSize
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        fill.backgroundColor = .white
        fill.layer.cornerRadius = Self.dotSize / 2
        isAccessibilityElement = true
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// `startedAt` is when the auto-advance of the current page started; nil shows its dot full.
    func show(index: Int, count: Int, autoAdvanceStartedAt startedAt: Date?, interval: TimeInterval) {
        let pages = Pages(index: index, count: count, startedAt: startedAt, interval: interval)
        guard pages != self.pages else { return }
        let old = self.pages
        self.pages = pages
        if old?.index != index || old?.count != count {
            rebuild(pages)
        }
        animateFill()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        animateFill()
    }

    private func rebuild(_ pages: Pages) {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for page in 0 ..< pages.count {
            let dot = UIView()
            dot.backgroundColor = Self.tertiary
            dot.layer.cornerRadius = Self.dotSize / 2
            dot.clipsToBounds = true
            let width = page == pages.index ? Self.currentWidth : Self.dotSize
            dot.widthAnchor.constraint(equalToConstant: width).isActive = true
            dot.heightAnchor.constraint(equalToConstant: Self.dotSize).isActive = true
            if page == pages.index {
                dot.addSubview(fill)
            }
            stack.addArrangedSubview(dot)
        }
        accessibilityLabel = String(localized: "home.hero.page \(pages.index + 1) \(pages.count)")
    }

    private func animateFill() {
        fill.layer.removeAllAnimations()
        guard let pages else { return }
        guard let startedAt = pages.startedAt, window != nil, pages.interval > 0 else {
            fill.frame = fillFrame(progress: 1)
            return
        }
        let progress = min(max(Date().timeIntervalSince(startedAt) / pages.interval, 0), 1)
        fill.frame = fillFrame(progress: progress)
        UIView.animate(withDuration: pages.interval * (1 - progress), delay: 0, options: .curveLinear) {
            self.fill.frame = self.fillFrame(progress: 1)
        }
    }

    private func fillFrame(progress: Double) -> CGRect {
        let width = max(Self.dotSize, Self.currentWidth * progress)
        let isRightToLeft = effectiveUserInterfaceLayoutDirection == .rightToLeft
        return CGRect(x: isRightToLeft ? Self.currentWidth - width : 0, y: 0, width: width, height: Self.dotSize)
    }
}
