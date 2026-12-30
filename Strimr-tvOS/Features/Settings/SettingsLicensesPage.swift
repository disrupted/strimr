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
    private let scrollView = ReadingScrollView()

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
        SettingsListLayout.install(scrollView, in: self, column: .secondary)
        let content = scrollView.contentLayoutGuide
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            label.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -60),
            label.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 30),
            label.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -30),
            label.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -60),
        ])
    }
}
