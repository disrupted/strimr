import SwiftUI
import UIKit

struct MediaSetHeaderModel {
    var eyebrow: String?
    var title: String
    var facts: String?
    var summary: String?
    var artwork: HeroArtwork?
    var canPlay: Bool
    var isBusy = false
    var menu: UIMenu?
    var environment: EnvironmentValues
    var onPlay: () -> Void
    var onShuffle: () -> Void
}

final class MediaSetHeaderController: UIViewController, FocusRowsProviding {
    static let bottomPadding: CGFloat = 28
    private static let heroWidth: CGFloat = 0.6

    var model: MediaSetHeaderModel? {
        didSet { setNeedsUpdateProperties() }
    }

    private let hero = MediaHeroTextView()
    private let playButton = UIButton(configuration: HeroButtonStyle.play)
    private let shuffleButton = HeroButtonStyle.round()
    private let moreButton = HeroButtonStyle.round()
    private lazy var actionRow = UIStackView(arrangedSubviews: [playButton, shuffleButton, moreButton])
    private let playColors = PlayButtonColorLoader()

    var focusRows: [FocusRow] {
        [FocusRow(view: hero), FocusRow(view: actionRow, alwaysStartsAtFirst: true)]
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [playButton]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        playButton.configuration?.title = String(localized: "common.actions.play")
        shuffleButton.configuration?.image = UIImage(systemName: "shuffle")
        shuffleButton.accessibilityLabel = String(localized: "common.actions.shuffle")
        moreButton.configuration?.image = UIImage(systemName: "ellipsis")
        moreButton.accessibilityLabel = String(localized: "common.actions.more")
        moreButton.showsMenuAsPrimaryAction = true
        playButton.addAction(UIAction { [weak self] _ in self?.model?.onPlay() }, for: .primaryActionTriggered)
        shuffleButton.addAction(
            UIAction { [weak self] _ in self?.model?.onShuffle() }, for: .primaryActionTriggered,
        )

        actionRow.spacing = 16
        actionRow.alignment = .center
        let stack = UIStackView(arrangedSubviews: [hero, actionRow])
        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = 32
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: view.topAnchor),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -Self.bottomPadding),
            hero.widthAnchor.constraint(equalTo: stack.widthAnchor, multiplier: Self.heroWidth),
            playButton.heightAnchor.constraint(equalToConstant: HeroButtonStyle.height),
        ])
    }

    override func updateProperties() {
        super.updateProperties()
        guard let model else { return }
        hero.show(eyebrow: model.eyebrow, title: model.title, facts: model.facts, summary: model.summary)
        playButton.isEnabled = model.canPlay
        shuffleButton.isEnabled = model.canPlay
        moreButton.isHidden = model.menu == nil
        moreButton.menu = model.menu
        moreButton.configuration?.showsActivityIndicator = model.isBusy
        if let artwork = model.artwork {
            playColors.load(
                for: artwork,
                environment: model.environment,
                isRightToLeft: view.effectiveUserInterfaceLayoutDirection == .rightToLeft,
            ) { [weak self] in
                self?.setNeedsUpdateProperties()
            }
        }
        if let color = playColors.color {
            playButton.configuration?.baseBackgroundColor = color
        }
    }
}
