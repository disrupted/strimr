import SwiftUI
import UIKit

struct StatusBadge: Hashable {
    var symbol: String
    var color: UIColor
    var text: String
}

final class StatusBadgeView: UIView {
    private static let font = UIFont.systemFont(ofSize: 20, weight: .semibold)

    private let icon = UIImageView()
    private let label = UILabel()

    init(_ badge: StatusBadge? = nil) {
        super.init(frame: .zero)
        backgroundColor = UIColor(Color.badgeBackground)
        layer.cornerCurve = .continuous
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(font: Self.font)
        icon.setContentHuggingPriority(.required, for: .horizontal)
        label.font = Self.font
        label.textColor = .white
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [icon, label])
        row.spacing = 6
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            row.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
        ])
        isAccessibilityElement = true
        setContentCompressionResistancePriority(.required, for: .horizontal)
        badge.map(show)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(_ badge: StatusBadge) {
        icon.image = UIImage(systemName: badge.symbol)
        icon.tintColor = badge.color
        label.text = badge.text
        accessibilityLabel = badge.text
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }
}
