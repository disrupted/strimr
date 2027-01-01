import SwiftUI
import UIKit

/// A score with the logo of its source, below the title of an item.
final class HeroRatingView: UIStackView {
    /// Between two ratings.
    static let spacing: CGFloat = 22
    private static let font = UIFont.systemFont(ofSize: 20, weight: .semibold)
    private static let percentFont = UIFont.systemFont(ofSize: 17, weight: .semibold)
    private static let logoHeight: CGFloat = 15
    /// As wide as the IMDb logo.
    private static let tmdbLogoHeight: CGFloat = 12.75
    /// The tomato and the popcorn look smaller than the wide logos at the same height.
    private static let symbolHeight: CGFloat = 19

    init(_ rating: MediaRating) {
        super.init(frame: .zero)
        let height = switch rating.source {
        case .imdb: Self.logoHeight
        case .tmdb: Self.tmdbLogoHeight
        default: Self.symbolHeight
        }
        let label = UILabel()
        label.textColor = UIColor(white: 1, alpha: 0.65)
        label.attributedText = Self.text(rating.formattedValue)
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

    private static func icon(_ icon: MediaRatingIcon, height: CGFloat) -> UIImageView {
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
    private static func text(_ value: String) -> NSAttributedString {
        let text = NSMutableAttributedString(string: value, attributes: [.font: font])
        let string = value as NSString
        let percent = string.range(of: "%"), point = string.range(of: ".")
        if percent.location != NSNotFound, percent.location > 0 {
            text.addAttribute(.font, value: percentFont, range: percent)
            text.addAttribute(.kern, value: 1, range: NSRange(location: percent.location - 1, length: 1))
        } else if point.location != NSNotFound, point.location > 0 {
            text.addAttribute(.kern, value: 0.8, range: NSRange(location: point.location - 1, length: 2))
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
