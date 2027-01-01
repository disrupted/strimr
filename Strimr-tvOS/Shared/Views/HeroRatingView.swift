import SwiftUI
import UIKit

/// A score with the logo of its source, below the title of an item.
final class HeroRatingView: UIStackView {
    /// Between two ratings.
    static let spacing: CGFloat = 22
    private static let logoHeight: CGFloat = 15
    private static let tmdbLogoHeight: CGFloat = 16
    private static let symbolSide: CGFloat = 17.5

    init(_ rating: MediaRating) {
        super.init(frame: .zero)
        let height = switch rating.source {
        case .imdb: Self.logoHeight
        case .tmdb: Self.tmdbLogoHeight
        default: Self.symbolHeight(rating.icon, side: Self.symbolSide)
        }
        let label = UILabel()
        label.textColor = UIColor(white: 1, alpha: 0.65)
        label.attributedText = Self.text(rating.formattedValue, size: 20)
        addArrangedSubview(Self.icon(rating.icon, height: height))
        addArrangedSubview(label)
        spacing = 6
        alignment = .center
        isAccessibilityElement = true
        accessibilityLabel = rating.accessibilityLabel
    }

    @available(*, unavailable)
    required init(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// The tomato and the popcorn have different shapes. They look equally large when they cover the same area.
    static func symbolHeight(_ icon: MediaRatingIcon, side: CGFloat) -> CGFloat {
        guard case let .asset(name) = icon, let size = UIImage(named: name)?.size, size.width > 0 else { return side }
        return side * (size.height / size.width).squareRoot()
    }

    static func icon(_ icon: MediaRatingIcon, height: CGFloat) -> UIImageView {
        let view = UIImageView()
        switch icon {
        case let .asset(name):
            let image = UIImage(named: name)
            view.image = image
            view.contentMode = .scaleAspectFit
            let ratio = image.map { $0.size.width / max($0.size.height, 1) } ?? 1
            view.heightAnchor.constraint(equalToConstant: height).isActive = true
            view.widthAnchor.constraint(equalToConstant: height * ratio).isActive = true
        case let .system(name):
            view.image = UIImage(
                systemName: name,
                withConfiguration: UIImage.SymbolConfiguration(pointSize: height),
            )
            view.tintColor = .systemYellow
        }
        return view
    }

    /// A smaller percent sign, and some air around it or the decimal point.
    static func text(_ value: String, size: CGFloat) -> NSAttributedString {
        let font = UIFont.systemFont(ofSize: size, weight: .semibold)
        let percentFont = UIFont.systemFont(ofSize: size * 0.85, weight: .semibold)
        let text = NSMutableAttributedString(string: value, attributes: [.font: font])
        let string = value as NSString
        let percent = string.range(of: "%"), point = string.range(of: ".")
        if percent.location != NSNotFound, percent.location > 0 {
            text.addAttribute(.font, value: percentFont, range: percent)
            text.addAttribute(.kern, value: size * 0.05, range: NSRange(location: percent.location - 1, length: 1))
        } else if point.location != NSNotFound, point.location > 0 {
            text.addAttribute(.kern, value: size * 0.04, range: NSRange(location: point.location - 1, length: 2))
        }
        return text
    }
}

struct HeroRatings: UIViewRepresentable {
    let ratings: [MediaRating]

    func makeUIView(context _: Context) -> UIStackView {
        let row = UIStackView()
        row.spacing = HeroRatingView.spacing
        row.alignment = .center
        return row
    }

    func updateUIView(_ row: UIStackView, context _: Context) {
        row.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for rating in ratings {
            row.addArrangedSubview(HeroRatingView(rating))
        }
    }
}
