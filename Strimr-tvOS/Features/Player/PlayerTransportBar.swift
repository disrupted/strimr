import UIKit

struct PlayerTransportState {
    var position: Double
    var duration: Double?
    var upperBound: Double
    var bufferedEnd: Double
    var chapters: [MediaChapter]
    var skipSegments: [SkipSegment]
    var scrubOrigin: Double?
    var isPaused: Bool
    var jumpDirection: Bool?
    var autoScroll: PlayerAutoScroll?
    var showsEndsAtTime: Bool
    var playbackRate: Float
    var preview: CGImage?
    var seekBackwardSymbol: String
    var seekForwardSymbol: String
}

/// The timeline of the system player: a thin segmented bar, the playhead with the elapsed time under it, and the
/// remaining time on the right. A scrub shows its target over a thumbnail, with a mark where it started.
final class PlayerTransportBar: UIView {
    var onArrowPress: ((_ forward: Bool) -> Void)?
    var onArrowRelease: (() -> Void)?
    var onSelect: (() -> Void)?
    var onPan: ((_ fraction: Double) -> Void)?
    var onPanEnded: (() -> Void)?
    var onFocusChange: ((_ isFocused: Bool) -> Void)?
    var onStep: ((_ forward: Bool) -> Void)?
    var isFocusEnabled = true

    private let rail = PlayerTimelineRailView()
    private let originMark = UIView()
    private let playhead = UIView()
    private let elapsedLabel = UILabel()
    private let remainingLabel = UILabel()
    private let endsAtLabel = UILabel()
    private let thumbnail = UIImageView()
    private var state: PlayerTransportState?
    private var endsAtTimer: Timer?

    private static let railHeight: CGFloat = 12
    private static let barAreaHeight: CGFloat = 24
    private static let labelsTop: CGFloat = 30
    private static let labelsHeight: CGFloat = 34
    private static let previewHeight: CGFloat = 200
    private static let previewGap: CGFloat = 18
    private static let font = UIFont.monospacedDigitSystemFont(ofSize: 24, weight: .semibold)
    private static let secondary = UIColor.white.withAlphaComponent(0.65)

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false

        originMark.backgroundColor = Self.secondary
        originMark.layer.cornerRadius = 1.5
        originMark.isHidden = true

        playhead.backgroundColor = .white
        playhead.layer.cornerRadius = 2
        playhead.layer.shadowColor = UIColor.black.cgColor
        playhead.layer.shadowOpacity = 0.35
        playhead.layer.shadowRadius = 4
        playhead.layer.shadowOffset = .zero

        for label in [elapsedLabel, remainingLabel, endsAtLabel] {
            label.font = Self.font
            label.textColor = .white
            label.layer.shadowColor = UIColor.black.cgColor
            label.layer.shadowOpacity = 0.3
            label.layer.shadowRadius = 4
            label.layer.shadowOffset = CGSize(width: 0, height: 2)
        }
        endsAtLabel.textColor = Self.secondary

        thumbnail.contentMode = .scaleAspectFill
        thumbnail.clipsToBounds = true
        thumbnail.layer.cornerRadius = 20
        thumbnail.layer.cornerCurve = .continuous
        thumbnail.layer.borderColor = UIColor.white.withAlphaComponent(0.18).cgColor
        thumbnail.layer.borderWidth = 1
        thumbnail.alpha = 0

        [rail, originMark, playhead, elapsedLabel, remainingLabel, endsAtLabel, thumbnail].forEach(addSubview)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
        // Clickpad presses must reach the bar right away, even while a finger rests on the surface.
        pan.allowedPressTypes = []
        pan.cancelsTouchesInView = false
        addGestureRecognizer(pan)

        isAccessibilityElement = true
        accessibilityTraits = .adjustable
        accessibilityLabel = String(localized: "player.timeline.accessibilityLabel")
        updateFocusAppearance()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: Self.labelsTop + Self.labelsHeight)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        endsAtTimer?.invalidate()
        guard window != nil else { return }
        endsAtTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateLabels() }
        }
    }

    func apply(_ state: PlayerTransportState) {
        self.state = state
        rail.rail = PlayerSegmentedTimelineRail(
            chapters: state.chapters,
            skipSegments: state.skipSegments,
            duration: state.duration,
            position: state.position,
            bufferedEnd: state.bufferedEnd,
            horizontalInset: 0,
            trackHeight: Self.railHeight,
            preferredGap: 4,
        )
        updateLabels()
        updatePreview()
        setNeedsLayout()
    }

    // MARK: Layout

    private func x(for time: Double) -> CGFloat {
        guard let state else { return 0 }
        return bounds.width * CGFloat(min(max(time / state.upperBound, 0), 1))
    }

    private func clamped(_ x: CGFloat, width: CGFloat) -> CGFloat {
        min(max(x, 0), max(bounds.width - width, 0))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let barMid = Self.barAreaHeight / 2
        rail.frame = CGRect(x: 0, y: barMid - Self.railHeight / 2, width: bounds.width, height: Self.railHeight)
        guard let state else { return }

        let playheadX = x(for: state.position)
        playhead.frame = CGRect(x: playheadX - 2, y: barMid - 13, width: 4, height: 26)
        if let origin = state.scrubOrigin {
            originMark.isHidden = false
            originMark.frame = CGRect(x: x(for: origin) - 1.5, y: barMid - 11, width: 3, height: 22)
        } else {
            originMark.isHidden = true
        }

        let elapsedSize = elapsedLabel.sizeThatFits(.zero)
        let elapsedX = clamped(playheadX - elapsedSize.width / 2, width: elapsedSize.width)
        elapsedLabel.frame = CGRect(
            origin: CGPoint(x: elapsedX, y: Self.labelsTop),
            size: CGSize(width: elapsedSize.width, height: Self.labelsHeight),
        )

        // As in the system player, the labels on the right step aside when the elapsed time reaches them near the
        // end: the end time first, then the remaining time.
        let elapsedReach = elapsedLabel.frame.maxX + 24
        let remainingSize = remainingLabel.sizeThatFits(.zero)
        let endsAtSize = endsAtLabel.text == nil ? .zero : endsAtLabel.sizeThatFits(.zero)
        let spacing: CGFloat = endsAtLabel.text == nil ? 0 : 6
        let endsAtX = bounds.width - endsAtSize.width
        let remainingX = endsAtX - spacing - remainingSize.width
        let isEndsAtHidden = endsAtLabel.text == nil || elapsedReach > remainingX
        let rightEdge = isEndsAtHidden ? bounds.width : remainingX + remainingSize.width
        remainingLabel.frame = CGRect(
            x: rightEdge - remainingSize.width,
            y: Self.labelsTop,
            width: remainingSize.width,
            height: Self.labelsHeight,
        )
        endsAtLabel.frame = CGRect(x: endsAtX, y: Self.labelsTop, width: endsAtSize.width, height: Self.labelsHeight)
        endsAtLabel.alpha = isEndsAtHidden ? 0 : 1
        remainingLabel.alpha = elapsedReach > remainingLabel.frame.minX ? 0 : 1

        if let image = thumbnail.image {
            let aspect = image.size.height > 0 ? image.size.width / image.size.height : 16 / 9
            let width = min(Self.previewHeight * aspect, 420)
            let size = CGSize(width: width, height: width / aspect)
            thumbnail.frame = CGRect(
                x: clamped(playheadX - size.width / 2, width: size.width),
                y: -size.height - Self.previewGap,
                width: size.width,
                height: size.height,
            )
        }
    }

    private func updateLabels() {
        guard let state else { return }
        elapsedLabel.attributedText = elapsedText(state)
        remainingLabel.text = state.duration.map { "-\(playerTimestampText(max($0 - state.position, 0)))" } ?? "--:--"
        if state.showsEndsAtTime, state.scrubOrigin == nil, let endsAt = playerEndsAtText(
            position: state.position,
            duration: state.duration,
            playbackRate: state.playbackRate,
            now: .now,
        ) {
            endsAtLabel.text = "· \(endsAt)"
        } else {
            endsAtLabel.text = nil
        }
        accessibilityValue = [elapsedLabel.text, remainingLabel.text].compactMap(\.self).joined(separator: ", ")
        setNeedsLayout()
    }

    private func elapsedText(_ state: PlayerTransportState) -> NSAttributedString {
        let text = NSMutableAttributedString()
        func symbol(_ name: String) {
            guard let image = UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(font: Self.font))
            else { return }
            text.append(NSAttributedString(attachment: NSTextAttachment(image: image.withTintColor(
                elapsedLabel.textColor ?? .white,
                renderingMode: .alwaysOriginal,
            ))))
        }
        func plain(_ string: String) {
            text.append(NSAttributedString(string: string))
        }

        if let autoScroll = state.autoScroll {
            // The speed sits on the outer side of the symbol, and only shows past the slowest speed.
            let speed = autoScroll.speed > 1 ? "\(autoScroll.speed)" : nil
            if !autoScroll.isForward {
                if let speed {
                    plain("\(speed) ")
                }
                symbol("backward.circle")
                plain("  ")
            }
            plain(playerTimestampText(state.position))
            if autoScroll.isForward {
                plain("  ")
                symbol("forward.circle")
                if let speed {
                    plain(" \(speed)")
                }
            }
        } else {
            if state.jumpDirection == false {
                symbol(state.seekBackwardSymbol)
                plain("  ")
            }
            plain(playerTimestampText(state.position))
            if state.isPaused {
                plain("  ")
                symbol("pause.circle")
            } else if state.jumpDirection == true {
                plain("  ")
                symbol(state.seekForwardSymbol)
            }
        }
        text.addAttributes(
            [.font: Self.font, .foregroundColor: elapsedLabel.textColor ?? .white],
            range: NSRange(location: 0, length: text.length),
        )
        return text
    }

    private func updatePreview() {
        let image = state.flatMap { $0.scrubOrigin != nil ? $0.preview : nil }
        if let image, thumbnail.image?.cgImage !== image {
            thumbnail.image = UIImage(cgImage: image)
        }
        let alpha: CGFloat = image == nil ? 0 : 1
        guard thumbnail.alpha != alpha else { return }
        UIView.animate(withDuration: 0.2) {
            self.thumbnail.alpha = alpha
        } completion: { _ in
            if self.thumbnail.alpha == 0 {
                self.thumbnail.image = nil
            }
        }
    }

    // MARK: Focus

    override var canBecomeFocused: Bool {
        isFocusEnabled
    }

    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        // A swipe sideways on the bar scrubs; it must not move the focus to a button above it.
        if context.previouslyFocusedItem === self,
           context.focusHeading.contains(.left) || context.focusHeading.contains(.right)
        {
            return false
        }
        return super.shouldUpdateFocus(in: context)
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        guard context.nextFocusedItem === self || context.previouslyFocusedItem === self else { return }
        coordinator.addCoordinatedAnimations { self.updateFocusAppearance() }
        onFocusChange?(isFocused)
    }

    private func updateFocusAppearance() {
        // The system bar keeps its size when focus leaves it and only fades.
        rail.alpha = isFocused ? 1 : 0.55
        let color = isFocused ? UIColor.white : Self.secondary
        elapsedLabel.textColor = color
        remainingLabel.textColor = color
        updateLabels()
    }

    // MARK: Input

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var unhandled = Set<UIPress>()
        for press in presses {
            switch press.type {
            case .leftArrow, .rightArrow:
                onArrowPress?(press.type == .rightArrow)
            case .select:
                break
            default:
                unhandled.insert(press)
            }
        }
        if !unhandled.isEmpty {
            super.pressesBegan(unhandled, with: event)
        }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var unhandled = Set<UIPress>()
        for press in presses {
            switch press.type {
            case .leftArrow, .rightArrow:
                onArrowRelease?()
            case .select:
                onSelect?()
            default:
                unhandled.insert(press)
            }
        }
        if !unhandled.isEmpty {
            super.pressesEnded(unhandled, with: event)
        }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if presses.contains(where: { $0.type == .leftArrow || $0.type == .rightArrow }) {
            onArrowRelease?()
        }
        super.pressesCancelled(presses, with: event)
    }

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        switch recognizer.state {
        case .began, .changed:
            guard isFocused else { return }
            let width = window?.bounds.width ?? 1920
            onPan?(Double(recognizer.translation(in: self).x / width))
        case .ended, .cancelled, .failed:
            onPanEnded?()
        default:
            break
        }
    }

    override func accessibilityIncrement() {
        onStep?(true)
    }

    override func accessibilityDecrement() {
        onStep?(false)
    }
}

/// Draws the segmented bar, its chapters, the loaded part and the skip segments.
final class PlayerTimelineRailView: UIView {
    var rail: PlayerSegmentedTimelineRail? {
        didSet { setNeedsDisplay() }
    }

    private static let track = UIColor.white.withAlphaComponent(0.25)
    private static let buffered = UIColor.white.withAlphaComponent(0.55)
    private static let segment = UIColor(red: 1, green: 0.76, blue: 0.28, alpha: 0.7)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        contentMode = .redraw
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_: CGRect) {
        guard let rail, let context = UIGraphicsGetCurrentContext() else { return }
        let width = bounds.width
        let duration = rail.effectiveDuration
        let playedX = rail.timelineX(for: rail.position, width: width, duration: duration)
        let bufferedX = rail.timelineX(for: rail.bufferedEnd, width: width, duration: duration)
        let spans = rail.skipSegmentSpans(width: width)

        for rect in rail.segmentRects(width: width, duration: duration) {
            let frame = CGRect(x: rect.minX, y: 0, width: rect.width, height: bounds.height)
            context.saveGState()
            UIBezierPath(roundedRect: frame, cornerRadius: frame.height / 2).addClip()
            Self.track.setFill()
            context.fill(frame)
            Self.buffered.setFill()
            context.fill(CGRect(
                x: frame.minX,
                y: 0,
                width: min(max(bufferedX - frame.minX, 0), frame.width),
                height: frame.height,
            ))
            UIColor.white.setFill()
            context.fill(CGRect(
                x: frame.minX,
                y: 0,
                width: min(max(playedX - frame.minX, 0), frame.width),
                height: frame.height,
            ))
            Self.segment.setFill()
            for span in spans {
                let minX = max(span.lowerBound, frame.minX)
                let maxX = min(span.upperBound, frame.maxX)
                if maxX > minX {
                    context.fill(CGRect(x: minX, y: 0, width: maxX - minX, height: frame.height))
                }
            }
            context.restoreGState()
        }
    }
}
