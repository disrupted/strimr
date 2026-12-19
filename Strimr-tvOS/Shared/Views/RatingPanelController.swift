import UIKit

final class RatingPanelController: UIViewController {
    private let editor: RatingEditor
    private let stars = RatingStarsControl()
    private let valueLabel = UILabel()
    private let clearButton = UIButton(configuration: .bordered())
    private var prefersStars = true

    static func panel(for editor: RatingEditor) -> PanelController {
        PanelController(content: RatingPanelController(editor: editor), placement: .side, contentInset: 32)
    }

    init(editor: RatingEditor) {
        self.editor = editor
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        prefersStars ? [stars] : [clearButton]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let title = UILabel()
        title.text = String(localized: "media.rating.title")
        title.font = .systemFont(ofSize: 36, weight: .semibold)
        title.textColor = .white
        title.accessibilityTraits = .header
        let itemTitle = UILabel()
        itemTitle.text = editor.item.title
        itemTitle.font = .systemFont(ofSize: 24)
        itemTitle.textColor = UIColor(white: 1, alpha: 0.65)
        itemTitle.numberOfLines = 2
        let header = UIStackView(arrangedSubviews: [title, itemTitle])
        header.axis = .vertical
        header.alignment = .leading
        header.spacing = 8

        valueLabel.font = .systemFont(ofSize: 24)
        valueLabel.textColor = UIColor(white: 1, alpha: 0.65)

        stars.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .primaryActionTriggered)
        stars.onStep = { [weak self] step in
            if step > 0 {
                self?.editor.increment()
            } else {
                self?.editor.decrement()
            }
        }

        clearButton.configuration?.title = String(localized: "media.rating.clear")
        clearButton.configuration?.cornerStyle = .capsule
        clearButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            editor.clear()
            prefersStars = true
            setNeedsFocusUpdate()
        }, for: .primaryActionTriggered)

        let column = UIStackView(arrangedSubviews: [header, stars, valueLabel, clearButton])
        column.axis = .vertical
        column.alignment = .leading
        column.spacing = 32
        column.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            column.topAnchor.constraint(equalTo: view.topAnchor),
            column.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor),
        ])
    }

    override func updateProperties() {
        super.updateProperties()
        let value = editor.value
        stars.value = value
        valueLabel.text = UserRating.accessibilityValue(value)
        clearButton.isEnabled = value > 0
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        prefersStars = context.nextFocusedView !== clearButton
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if parent?.isBeingDismissed == true {
            editor.finish()
        }
    }
}

/// Five stars in half-star steps: left and right, by press or swipe, change the value while it has focus.
private final class RatingStarsControl: UIControl {
    private static let starSize: CGFloat = 64
    private static let spacing: CGFloat = 20
    private static let padding: CGFloat = 24
    private static let accent = UIColor(resource: .brandPrimary)
    private static let empty = UIColor(white: 1, alpha: 0.45)

    var onStep: ((Int) -> Void)?
    var value = 0 {
        didSet {
            if value != oldValue {
                updateStars()
            }
        }
    }

    private let platter = UIView()
    private let images = (0 ..< RatingStarsLayout.starCount).map { _ in UIImageView() }

    override init(frame: CGRect) {
        super.init(frame: frame)
        platter.backgroundColor = UIColor(white: 1, alpha: 0.12)
        platter.layer.cornerRadius = LayoutMetrics.cardCornerRadius
        platter.layer.cornerCurve = .continuous
        platter.alpha = 0
        platter.isUserInteractionEnabled = false
        platter.translatesAutoresizingMaskIntoConstraints = false
        addSubview(platter)

        let row = UIStackView(arrangedSubviews: images)
        row.spacing = Self.spacing
        row.isUserInteractionEnabled = false
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        for image in images {
            image.contentMode = .center
            image.preferredSymbolConfiguration = UIImage.SymbolConfiguration(
                pointSize: Self.starSize * 0.9, weight: .semibold,
            )
            NSLayoutConstraint.activate([
                image.widthAnchor.constraint(equalToConstant: Self.starSize),
                image.heightAnchor.constraint(equalToConstant: Self.starSize),
            ])
        }
        NSLayoutConstraint.activate([
            platter.leadingAnchor.constraint(equalTo: leadingAnchor),
            platter.trailingAnchor.constraint(equalTo: trailingAnchor),
            platter.topAnchor.constraint(equalTo: topAnchor),
            platter.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.padding),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.padding),
            row.topAnchor.constraint(equalTo: topAnchor, constant: Self.padding),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Self.padding),
        ])

        for direction in [UISwipeGestureRecognizer.Direction.left, .right] {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swiped(_:)))
            swipe.direction = direction
            addGestureRecognizer(swipe)
        }

        isAccessibilityElement = true
        accessibilityLabel = String(localized: "media.rating.title")
        accessibilityTraits = .adjustable
        updateStars()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var canBecomeFocused: Bool {
        true
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        let isFocused = context.nextFocusedView === self
        coordinator.addCoordinatedAnimations {
            self.platter.alpha = isFocused ? 1 : 0
            self.transform = isFocused ? CGAffineTransform(scaleX: 1.04, y: 1.04) : .identity
        }
    }

    override func accessibilityIncrement() {
        onStep?(1)
    }

    override func accessibilityDecrement() {
        onStep?(-1)
    }

    private static func step(of presses: Set<UIPress>) -> Int? {
        switch presses.first?.type {
        case .leftArrow: -1
        case .rightArrow: 1
        default: nil
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if let step = Self.step(of: presses) {
            onStep?(step)
        } else if presses.first?.type == .select {
            sendActions(for: .primaryActionTriggered)
        } else {
            super.pressesBegan(presses, with: event)
        }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if Self.step(of: presses) == nil, presses.first?.type != .select {
            super.pressesEnded(presses, with: event)
        }
    }

    @objc private func swiped(_ gesture: UISwipeGestureRecognizer) {
        onStep?(gesture.direction == .left ? -1 : 1)
    }

    private func updateStars() {
        for (index, image) in images.enumerated() {
            let fill = RatingStarsLayout.fill(ofStar: index, value: value)
            image.image = UIImage(systemName: fill.systemImage)
            switch fill {
            case .empty:
                image.preferredSymbolConfiguration = image.preferredSymbolConfiguration?
                    .applying(UIImage.SymbolConfiguration(paletteColors: [Self.empty]))
            case .half:
                image.preferredSymbolConfiguration = image.preferredSymbolConfiguration?
                    .applying(UIImage.SymbolConfiguration(paletteColors: [Self.accent, Self.empty]))
            case .full:
                image.preferredSymbolConfiguration = image.preferredSymbolConfiguration?
                    .applying(UIImage.SymbolConfiguration(paletteColors: [Self.accent]))
            }
        }
        accessibilityValue = UserRating.accessibilityValue(value)
    }
}
