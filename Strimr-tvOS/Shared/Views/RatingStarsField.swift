import UIKit

/// The user's stars within a page: a swipe or the arrow keys change them, Select saves, leaving discards.
final class RatingStarsField: UIControl {
    static let starSize: CGFloat = 46
    private static let spacing: CGFloat = 12
    private static let platterInset = CGSize(width: 24, height: 19)
    static let width = starSize * CGFloat(RatingStarsLayout.starCount)
        + spacing * CGFloat(RatingStarsLayout.starCount - 1)

    var onSave: ((Int) -> Void)?

    var saved = 0 {
        didSet {
            guard saved != oldValue else { return }
            draft = saved
        }
    }

    private var draft = 0 {
        didSet { update() }
    }

    private let platter = UIView()
    private let hint = UILabel()
    private let stars = (0 ..< RatingStarsLayout.starCount).map { _ in UIImageView() }

    override init(frame: CGRect) {
        super.init(frame: frame)
        platter.backgroundColor = UIColor(white: 1, alpha: 0.12)
        platter.layer.cornerRadius = 20
        platter.layer.cornerCurve = .continuous
        platter.alpha = 0
        let title = UILabel()
        title.text = String(localized: "media.rating.title")
        title.font = .systemFont(ofSize: 24, weight: .semibold)
        title.textColor = .white
        hint.font = .systemFont(ofSize: 22)
        hint.textColor = UIColor(white: 1, alpha: 0.65)
        for star in stars {
            star.contentMode = .center
            star.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 40, weight: .semibold)
            NSLayoutConstraint.activate([
                star.widthAnchor.constraint(equalToConstant: Self.starSize),
                star.heightAnchor.constraint(equalToConstant: Self.starSize),
            ])
        }
        let row = UIStackView(arrangedSubviews: stars)
        row.spacing = Self.spacing
        let column = UIStackView(arrangedSubviews: [title, row, hint])
        column.axis = .vertical
        column.alignment = .leading
        column.spacing = 10
        column.setCustomSpacing(18, after: title)
        for view in [platter, column] {
            view.isUserInteractionEnabled = false
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.width),
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
            platter.leadingAnchor.constraint(equalTo: leadingAnchor, constant: -Self.platterInset.width),
            platter.trailingAnchor.constraint(equalTo: trailingAnchor, constant: Self.platterInset.width),
            platter.topAnchor.constraint(equalTo: topAnchor, constant: -Self.platterInset.height),
            platter.bottomAnchor.constraint(equalTo: bottomAnchor, constant: Self.platterInset.height),
        ])
        addGestureRecognizer(StepPanGestureRecognizer { [weak self] in self?.step($0) })
        isAccessibilityElement = true
        accessibilityLabel = title.text
        accessibilityTraits = .adjustable
        update()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var canBecomeFocused: Bool {
        true
    }

    private var hintText: String {
        if draft != saved {
            return String(localized: "media.rating.hint.save")
        }
        if isFocused {
            return saved == 0
                ? String(localized: "media.rating.hint.rate") : String(localized: "media.rating.hint.change")
        }
        // A space keeps the height of the line.
        return saved == 0 ? String(localized: "media.rating.unrated") : " "
    }

    private func update() {
        for (index, star) in stars.enumerated() {
            let fill = RatingStarsLayout.fill(ofStar: index, value: draft)
            star.image = UIImage(systemName: fill.systemImage)
            star.tintColor = fill == .empty ? UIColor(white: 1, alpha: 0.4) : draft == saved ? .white : .brandPrimary
        }
        hint.text = hintText
        accessibilityValue = UserRating.accessibilityValue(draft)
        accessibilityHint = draft == saved ? nil : hint.text
    }

    private func step(_ change: Int) {
        draft = min(max(draft + change, 0), UserRating.range.upperBound)
    }

    private func save() {
        guard draft != saved else { return }
        saved = draft
        update()
        onSave?(saved)
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        if isFocused {
            update()
        } else {
            draft = saved
        }
        coordinator.addCoordinatedAnimations { self.platter.alpha = self.isFocused ? 1 : 0 }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        switch presses.first?.type {
        case .leftArrow: step(-1)
        case .rightArrow: step(1)
        case .select: save()
        default: super.pressesBegan(presses, with: event)
        }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        switch presses.first?.type {
        case .leftArrow, .rightArrow, .select: break
        default: super.pressesEnded(presses, with: event)
        }
    }

    override func accessibilityIncrement() {
        step(1)
    }

    override func accessibilityDecrement() {
        step(-1)
    }

    override func accessibilityActivate() -> Bool {
        save()
        return true
    }
}
