import UIKit

extension SettingsPages {
    static func licenses() -> UIViewController {
        let row = { (license: OpenSourceLicense) in
            SettingsRow.link(license.id, title: license.name, value: license.license) {
                LicenseTextController(license: license)
            }
        }
        return SettingsPageController(title: String(localized: "settings.licenses.title")) { _ in
            [
                SettingsSection("strimr", rows: [row(.strimr)]),
                SettingsSection(
                    "dependencies",
                    header: String(localized: "settings.licenses.dependencies"),
                    rows: OpenSourceLicense.dependencies.map(row),
                ),
            ]
        }
    }
}

private final class LicenseTextController: UIViewController {
    private let license: OpenSourceLicense
    private let scrollView = LicenseScrollView()

    init(license: OpenSourceLicense) {
        self.license = license
        super.init(nibName: nil, bundle: nil)
        title = license.name
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [scrollView]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let font = UIFont.monospacedSystemFont(
            ofSize: UIFont.preferredFont(forTextStyle: .caption1).pointSize, weight: .regular,
        )
        let text = NSMutableAttributedString(
            string: license.url.absoluteString + "\n\n",
            attributes: [
                .font: UIFont.preferredFont(forTextStyle: .headline),
                .foregroundColor: UIColor.secondaryLabel,
            ],
        )
        text.append(NSAttributedString(
            string: license.text.trimmingCharacters(in: .whitespacesAndNewlines),
            attributes: [.font: font, .foregroundColor: UIColor.label],
        ))
        let label = UILabel()
        label.attributedText = text
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(label)
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)
        let content = scrollView.contentLayoutGuide
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scrollView.leadingAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: SettingsListLayout.columnSpacing,
            ),
            scrollView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            label.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            label.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -60),
            label.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            label.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -32),
        ])
    }
}

/// Focusable so the remote can scroll it: a swipe pans, a click on up or down turns a page.
private final class LicenseScrollView: UIScrollView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        panGestureRecognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
        contentInsetAdjustmentBehavior = .never
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var canBecomeFocused: Bool {
        true
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard let type = presses.first?.type, type == .upArrow || type == .downArrow else {
            super.pressesBegan(presses, with: event)
            return
        }
        let page = bounds.height * 0.8 * (type == .downArrow ? 1 : -1)
        let bottom = max(0, contentSize.height - bounds.height)
        setContentOffset(CGPoint(x: 0, y: min(max(contentOffset.y + page, 0), bottom)), animated: true)
    }
}
