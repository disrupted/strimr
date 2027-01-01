import SwiftUI
import UIKit

/// The whole summary of a title, opened from the cut-off one in the hero.
final class DetailSummaryController: HeroOverlayController {
    private static let maxWidth: CGFloat = 1200

    private let summary: String
    private let showHero: (MediaHeroTextView) -> Void
    private let hero = MediaHeroTextView()
    private let text = ReadingScrollView(step: 240)

    /// In front of the playing video.
    convenience init(media: MediaItem, environment: EnvironmentValues) {
        let interface = environment[SettingsManager.self]?.interface
        self.init(summary: media.summary ?? "", backdrop: nil) { hero in
            hero.show(
                MediaHeroTextContent(
                    media: media,
                    logoPath: media.preferredLogoPath,
                    badges: [],
                    reservesLines: false,
                    namesStandardEdition: false,
                    detail: .full,
                    spoilerProtection: .off,
                    showsTitleLogo: interface?.showsTitleLogo ?? true,
                ),
                services: environment[ServerRegistry.self]?.services(
                    for: .playable(media), scoped: environment[MediaServices.self],
                ),
                animated: false,
            )
        }
    }

    convenience init(catalog: CatalogHeroTextContent, backdrop: some View, environment: EnvironmentValues) {
        self.init(
            summary: catalog.summary ?? "",
            backdrop: UIHostingController(rootView: backdrop.environment(\.self, environment)),
        ) { hero in
            hero.show(catalog: catalog)
        }
    }

    private init(summary: String, backdrop: UIViewController?, showHero: @escaping (MediaHeroTextView) -> Void) {
        self.summary = summary
        self.showHero = showHero
        super.init(backdrop: backdrop)
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [text]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        hero.hidesSummary = true
        installSummary()
        let column = UIStackView(arrangedSubviews: [hero, text])
        column.axis = .vertical
        column.alignment = .fill
        column.spacing = 32
        column.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(column)

        let fitsText = text.heightAnchor.constraint(equalTo: text.contentLayoutGuide.heightAnchor)
        fitsText.priority = .defaultLow
        let width = column.widthAnchor.constraint(equalToConstant: Self.maxWidth)
        width.priority = .defaultHigh
        NSLayoutConstraint.activate([
            width,
            fitsText,
            column.widthAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.widthAnchor),
            column.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            column.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            column.topAnchor.constraint(greaterThanOrEqualTo: view.topAnchor, constant: Self.verticalInset),
            column.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor, constant: -Self.verticalInset),
        ])

        showHero(hero)
    }

    private func installSummary() {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 6
        let label = UILabel()
        label.numberOfLines = 0
        label.attributedText = NSAttributedString(string: summary, attributes: [
            .font: UIFont.systemFont(ofSize: 26),
            .foregroundColor: UIColor(white: 1, alpha: 0.85),
            .paragraphStyle: paragraph,
        ])
        label.translatesAutoresizingMaskIntoConstraints = false
        text.clipsToBounds = true
        text.showsVerticalScrollIndicator = false
        text.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: text.contentLayoutGuide.leadingAnchor),
            label.trailingAnchor.constraint(equalTo: text.contentLayoutGuide.trailingAnchor),
            label.topAnchor.constraint(equalTo: text.contentLayoutGuide.topAnchor),
            label.bottomAnchor.constraint(equalTo: text.contentLayoutGuide.bottomAnchor),
            label.widthAnchor.constraint(equalTo: text.frameLayoutGuide.widthAnchor),
        ])
    }
}
