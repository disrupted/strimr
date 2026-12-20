import SwiftUI
import UIKit

final class PlayerPauseScreenView: UIView {
    struct Content: Equatable {
        let media: MediaItem
        let position: Double
        let duration: Double?
        let playbackRate: Float
        let showsEndsAtTime: Bool
        let isLive: Bool
        let hidesSummary: Bool
    }

    private let gradient = CAGradientLayer()
    private let eyebrowLabel = UILabel()
    private let seriesLabel = UILabel()
    private let titleLabel = UILabel()
    private let metadataLabel = UILabel()
    private let summaryLabel = UILabel()
    private let timeLabel = UILabel()
    private var content: Content?
    private var clock: Timer?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = UIColor.black.withAlphaComponent(0.35)
        gradient.colors = [UIColor.black.withAlphaComponent(0.85), UIColor.black.withAlphaComponent(0.5), .clear]
            .map(\.cgColor)
        gradient.locations = [0, 0.45, 0.85]
        gradient.startPoint = CGPoint(x: 0, y: 1)
        gradient.endPoint = CGPoint(x: 1, y: 0)
        layer.addSublayer(gradient)

        let primary = UIColor(Color.textPrimary)
        let secondary = UIColor(Color.textSecondary)
        eyebrowLabel.attributedText = NSAttributedString(
            string: String(localized: "player.pauseScreen.watching").uppercased(with: .current),
            attributes: [.kern: 1.2, .font: UIFont.systemFont(ofSize: 18, weight: .semibold)],
        )
        eyebrowLabel.textColor = secondary
        seriesLabel.font = .systemFont(ofSize: 36, weight: .semibold)
        seriesLabel.textColor = primary
        titleLabel.font = .systemFont(ofSize: 56, weight: .bold)
        titleLabel.textColor = primary
        titleLabel.numberOfLines = 2
        metadataLabel.font = .systemFont(ofSize: 24)
        metadataLabel.textColor = secondary
        summaryLabel.font = .systemFont(ofSize: 26)
        summaryLabel.textColor = primary
        summaryLabel.numberOfLines = 4
        timeLabel.font = .systemFont(ofSize: 24, weight: .medium)
        timeLabel.textColor = secondary

        let stack = UIStackView(arrangedSubviews: [
            eyebrowLabel, seriesLabel, titleLabel, metadataLabel, summaryLabel, timeLabel,
        ])
        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.setCustomSpacing(16, after: metadataLabel)
        stack.setCustomSpacing(16, after: summaryLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 80),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -70),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 900),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        gradient.frame = bounds
    }

    func show(_ content: Content?) {
        if content == nil {
            clock?.invalidate()
            clock = nil
        } else if clock == nil {
            clock = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateTime() }
            }
        }
        guard let content, content != self.content else {
            self.content = content
            return
        }
        self.content = content
        let media = content.media
        seriesLabel.text = media.type == .episode ? media.grandparentTitle : nil
        titleLabel.text = media.title
        metadataLabel.text = media.playerMetadataText
        summaryLabel.text = content.hidesSummary ? nil : media.summary
        for label in [seriesLabel, metadataLabel, summaryLabel] {
            label.isHidden = label.text?.isEmpty ?? true
        }
        updateTime()
    }

    private func updateTime() {
        timeLabel.text = content.flatMap { Self.timeText($0) }
        timeLabel.isHidden = timeLabel.text == nil
    }

    private static func timeText(_ content: Content) -> String? {
        guard !content.isLive, let duration = content.duration, duration.isFinite, duration > 0,
              content.position.isFinite else { return nil }
        var items = [
            String(localized: "media.detail.timeLeft \(max(duration - content.position, 0).mediaDurationText())"),
        ]
        if content.showsEndsAtTime, let endsAt = playerEndsAtText(
            position: content.position,
            duration: duration,
            playbackRate: content.playbackRate,
            now: .now,
        ) {
            items.append(endsAt)
        }
        return items.joined(separator: " · ")
    }
}
