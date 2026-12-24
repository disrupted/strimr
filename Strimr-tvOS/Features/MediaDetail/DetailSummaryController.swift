import SwiftUI
import UIKit

/// The whole summary of a title, opened from the cut-off one in the hero.
final class DetailSummaryController: UIViewController, DismissReporting {
    private static let maxWidth: CGFloat = 1200
    private static let verticalInset: CGFloat = 80

    var onDismiss: (() -> Void)?

    private let summary: String
    private let backdrop: UIViewController?
    private let showHero: (MediaHeroTextView) -> Void
    private let hero = MediaHeroTextView()
    private let text = SummaryScrollView()

    /// - Parameter overVideo: shows the playing video, blurred, behind the text instead of the artwork.
    convenience init(
        media: MediaItem,
        logoPath: String?,
        pageColors: ShowPageColors? = nil,
        environment: EnvironmentValues,
        overVideo: Bool = false,
    ) {
        let interface = environment[SettingsManager.self]?.interface
        self.init(
            summary: media.summary ?? "",
            backdrop: overVideo ? nil : UIHostingController(
                rootView: MediaHeroBackgroundView(media: media, page: pageColors).environment(\.self, environment),
            ),
        ) { hero in
            hero.show(
                MediaHeroTextContent(
                    media: media,
                    logoPath: logoPath,
                    badges: [],
                    reservesLines: false,
                    namesStandardEdition: false,
                    userRating: nil,
                    spoilerProtection: overVideo ? .off : interface?.spoilerProtection ?? .off,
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
        self.backdrop = backdrop
        self.showHero = showHero
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
        overrideUserInterfaceStyle = .dark
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [text]
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed {
            onDismiss?()
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        fadeAsOneImage()
    }

    /// Faded layer by layer, the backdrop shows the edges of its artwork. UIKit resets this for every transition.
    private func fadeAsOneImage() {
        guard backdrop != nil else { return }
        transitionCoordinator?.animate { [view] _ in
            view?.layer.allowsGroupOpacity = true
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        fadeAsOneImage()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        if let backdrop {
            view.backgroundColor = UIColor(resource: .background)
            backdrop.view.backgroundColor = .clear
            addChild(backdrop)
            backdrop.view.frame = view.bounds
            backdrop.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(backdrop.view)
            backdrop.didMove(toParent: self)

            let dim = UIView(frame: view.bounds)
            dim.backgroundColor = UIColor.black.withAlphaComponent(0.6)
            dim.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(dim)
        } else {
            let blur = UIVisualEffectView(effect: UIBlurEffect(style: .dark))
            blur.frame = view.bounds
            blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(blur)
        }

        hero.hidesSummary = true
        text.setText(summary)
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
}

/// Plain text has nothing to move focus to, so the scroll view holds it.
private final class SummaryScrollView: UIScrollView {
    private static let step: CGFloat = 240

    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        panGestureRecognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: contentLayoutGuide.leadingAnchor),
            label.trailingAnchor.constraint(equalTo: contentLayoutGuide.trailingAnchor),
            label.topAnchor.constraint(equalTo: contentLayoutGuide.topAnchor),
            label.bottomAnchor.constraint(equalTo: contentLayoutGuide.bottomAnchor),
            label.widthAnchor.constraint(equalTo: frameLayoutGuide.widthAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setText(_ text: String) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 6
        label.attributedText = NSAttributedString(string: text, attributes: [
            .font: UIFont.systemFont(ofSize: 26),
            .foregroundColor: UIColor(white: 1, alpha: 0.85),
            .paragraphStyle: paragraph,
        ])
    }

    private var maxOffset: CGFloat {
        max(0, contentSize.height - bounds.height)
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

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if Self.direction(of: presses) == nil {
            super.pressesEnded(presses, with: event)
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard let direction = Self.direction(of: presses) else {
            super.pressesBegan(presses, with: event)
            return
        }
        let y = min(max(contentOffset.y + direction * Self.step, 0), maxOffset)
        UIView.animate(springDuration: 0.35, bounce: 0) {
            self.contentOffset.y = y
        }
    }
}
