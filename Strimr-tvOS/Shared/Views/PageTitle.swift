import SwiftUI
import UIKit

/// The title of a pushed page, above its content. The system title is centered and stays behind content that scrolls.
struct PageTitle: View {
    static let uiFont = UIFont.preferredFont(forTextStyle: .title3)

    let title: String

    var body: some View {
        Text(title)
            .font(.title3)
            .foregroundStyle(.textPrimary)
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
    }
}

final class PageTitleHeader: UICollectionReusableView {
    static let spacing: CGFloat = 48

    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = PageTitle.uiFont
        label.textColor = UIColor(Color.textPrimary)
        label.accessibilityTraits = .header
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor),
            label.leadingAnchor.constraint(equalTo: leadingAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    static func layoutItem() -> NSCollectionLayoutBoundarySupplementaryItem {
        NSCollectionLayoutBoundarySupplementaryItem(
            layoutSize: NSCollectionLayoutSize(
                widthDimension: .fractionalWidth(1),
                heightDimension: .absolute(PageTitle.uiFont.lineHeight.rounded(.up) + spacing),
            ),
            elementKind: UICollectionView.elementKindSectionHeader,
            alignment: .top,
        )
    }

    static func registration(title: String) -> UICollectionView.SupplementaryRegistration<PageTitleHeader> {
        UICollectionView.SupplementaryRegistration(
            elementKind: UICollectionView.elementKindSectionHeader,
        ) { header, _, _ in
            header.label.text = title
        }
    }
}
