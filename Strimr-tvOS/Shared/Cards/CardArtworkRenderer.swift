import CoreImage
import UIKit

/// Watch status drawn into the artwork bitmap, so it moves exactly with the system focus lift and tilt.
nonisolated struct CardArtworkStatus: Hashable, Sendable {
    var progress: Double?
    var remaining: String?
    var label: String?
    var watched = false
    var unwatchedCount: Int?
    var hidesSpoiler = false

    var showsRow: Bool {
        progress != nil || label != nil || watched
    }

    var isEmpty: Bool {
        !showsRow && unwatchedCount == nil && !hidesSpoiler
    }

    static func remainingText(duration: TimeInterval?, viewOffset: TimeInterval?) -> String? {
        guard let duration, let viewOffset, viewOffset > 0, duration > viewOffset else { return nil }
        let minutes = max(1, Int(((duration - viewOffset) / 60).rounded()))
        return Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }
}

nonisolated enum CardArtworkRenderer {
    struct Images: Sendable {
        let resting: UIImage
        let focused: UIImage
    }

    private static let inset: CGFloat = 16
    private static let rowFont = UIFont.systemFont(ofSize: 18, weight: .semibold)
    private static let countFont = UIFont.systemFont(ofSize: 18, weight: .bold)
    private static let blurContext = CIContext(options: [.cacheIntermediates: false])

    /// The focused image only differs when the status row brightens with focus.
    static func images(_ image: UIImage, size: CGSize, scale: CGFloat, status: CardArtworkStatus) -> Images {
        let blurred = status.showsRow ? blurred(image) : nil
        let resting = render(image, blurred: blurred, size: size, scale: scale, status: status, focused: false)
        guard status.showsRow else { return Images(resting: resting, focused: resting) }
        let focused = render(image, blurred: blurred, size: size, scale: scale, status: status, focused: true)
        return Images(resting: resting, focused: focused)
    }

    private static func render(
        _ image: UIImage,
        blurred: UIImage?,
        size: CGSize,
        scale: CGFloat,
        status: CardArtworkStatus,
        focused: Bool,
    ) -> UIImage {
        let format = UIGraphicsImageRendererFormat.preferred()
        format.scale = scale
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            let fill = max(size.width / image.size.width, size.height / image.size.height)
            let drawn = CGSize(width: image.size.width * fill, height: image.size.height * fill)
            let artRect = CGRect(
                x: (size.width - drawn.width) / 2, y: (size.height - drawn.height) / 2,
                width: drawn.width, height: drawn.height,
            )
            image.draw(in: artRect)
            if status.showsRow {
                if let blurred {
                    drawBlurBand(blurred, in: artRect, size: size, context: cg)
                }
                drawScrim(size: size, context: cg)
                drawRow(status: status, size: size, focused: focused, context: cg)
            }
            if let count = status.unwatchedCount {
                drawCount(count, size: size)
            }
            if status.hidesSpoiler {
                drawSpoilerMark()
            }
        }
    }

    /// The artwork softly blurred under the row, so text and lines in a poster don't compete with the status.
    private static func drawBlurBand(_ blurred: UIImage, in rect: CGRect, size: CGSize, context: CGContext) {
        let band = min(size.height * 0.32, 84)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        blurred.draw(in: rect)
        let alphas: [CGFloat] = [0, 0, 0.85, 1, 1]
        if let mask = gradient(alphas: alphas, locations: [0, 0.01, 0.55, 0.8, 1]) {
            context.setBlendMode(.destinationIn)
            context.drawLinearGradient(
                mask,
                start: CGPoint(x: 0, y: size.height - band),
                end: CGPoint(x: 0, y: size.height),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation],
            )
            context.setBlendMode(.normal)
        }
        context.endTransparencyLayer()
    }

    private static func drawScrim(size: CGSize, context: CGContext) {
        let height = min(size.height * 0.45, 120)
        let peak: CGFloat = 0.62
        let stops: [CGFloat] = [0, 0.3, 0.6, 0.85, 1]
        let alphas: [CGFloat] = [0, 0.12, 0.42, 0.72, 1].map { $0 * peak }
        guard let scrim = gradient(alphas: alphas, locations: stops) else { return }
        context.drawLinearGradient(
            scrim,
            start: CGPoint(x: 0, y: size.height - height),
            end: CGPoint(x: 0, y: size.height),
            options: [],
        )
    }

    private static func drawRow(status: CardArtworkStatus, size: CGSize, focused: Bool, context: CGContext) {
        let color = UIColor.white.withAlphaComponent(focused ? 1 : 0.75)
        let midY = size.height - inset - rowFont.lineHeight / 2
        var x = inset
        if let progress = status.progress {
            let track = CGRect(x: x, y: midY - 3, width: 40, height: 6)
            let shape = UIBezierPath(roundedRect: track, cornerRadius: 3)
            UIColor.white.withAlphaComponent(0.3).setFill()
            shape.fill()
            context.saveGState()
            shape.addClip()
            UIColor.white.withAlphaComponent(focused ? 1 : 0.8).setFill()
            context.fill(CGRect(
                x: track.minX, y: track.minY, width: track.width * max(progress, 0.04), height: track.height,
            ))
            context.restoreGState()
            x = track.maxX + 10
            if let remaining = status.remaining {
                drawText(remaining, x: x, midY: midY, color: color)
            }
        } else if let label = status.label {
            if let symbol = symbol("play.fill", pointSize: 15, color: color) {
                symbol.draw(at: CGPoint(x: x, y: midY - symbol.size.height / 2))
                x += symbol.size.width + 8
            }
            drawText(label, x: x, midY: midY, color: color, maxX: size.width - inset)
        } else if status.watched, let symbol = symbol("checkmark.circle.fill", pointSize: 20, color: color) {
            symbol.draw(at: CGPoint(x: x, y: midY - symbol.size.height / 2))
        }
    }

    private static func drawText(_ text: String, x: CGFloat, midY: CGFloat, color: UIColor, maxX: CGFloat? = nil) {
        let shadow = NSShadow()
        shadow.shadowColor = UIColor.black.withAlphaComponent(0.5)
        shadow.shadowBlurRadius = 4
        shadow.shadowOffset = .zero
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: rowFont, .foregroundColor: color, .shadow: shadow, .paragraphStyle: paragraph,
        ]
        let rect = CGRect(
            x: x, y: midY - rowFont.lineHeight / 2,
            width: (maxX ?? .greatestFiniteMagnitude / 2) - x, height: rowFont.lineHeight,
        )
        (text as NSString).draw(with: rect, options: .usesLineFragmentOrigin, attributes: attributes, context: nil)
    }

    private static func drawCount(_ count: Int, size: CGSize) {
        let text = NSAttributedString(
            string: count.formatted(),
            attributes: [.font: countFont, .foregroundColor: UIColor.white],
        )
        let textSize = text.size()
        let height = (textSize.height + 12).rounded()
        let width = max(height, (textSize.width + 16).rounded())
        let frame = CGRect(x: size.width - 12 - width, y: 12, width: width, height: height)
        UIColor.black.withAlphaComponent(0.55).setFill()
        UIBezierPath(roundedRect: frame, cornerRadius: height / 2).fill()
        text.draw(at: CGPoint(x: frame.midX - textSize.width / 2, y: frame.midY - textSize.height / 2))
    }

    private static func drawSpoilerMark() {
        let font = UIFont.preferredFont(forTextStyle: .caption1)
        guard let symbol = UIImage(
            systemName: "eye.slash.fill",
            withConfiguration: UIImage.SymbolConfiguration(font: font).applying(
                UIImage.SymbolConfiguration(weight: .semibold),
            ),
        )?.withTintColor(.white, renderingMode: .alwaysOriginal) else { return }
        let side = max(symbol.size.width, symbol.size.height) + 14
        let frame = CGRect(x: 12, y: 12, width: side, height: side)
        UIColor.black.withAlphaComponent(0.55).setFill()
        UIBezierPath(ovalIn: frame).fill()
        symbol.draw(at: CGPoint(x: frame.midX - symbol.size.width / 2, y: frame.midY - symbol.size.height / 2))
    }

    private static func symbol(_ name: String, pointSize: CGFloat, color: UIColor) -> UIImage? {
        UIImage(
            systemName: name,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold),
        )?
            .withTintColor(color, renderingMode: .alwaysOriginal)
    }

    private static func gradient(alphas: [CGFloat], locations: [CGFloat]) -> CGGradient? {
        CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: alphas.map { UIColor.black.withAlphaComponent($0).cgColor } as CFArray,
            locations: locations,
        )
    }

    private static func blurred(_ image: UIImage) -> UIImage? {
        guard let cgImage = image.cgImage else { return nil }
        let small = CIImage(cgImage: cgImage).transformed(by: CGAffineTransform(scaleX: 0.25, y: 0.25))
        let output = small.clampedToExtent().applyingGaussianBlur(sigma: 6).cropped(to: small.extent)
        return blurContext.createCGImage(output, from: small.extent).map { UIImage(cgImage: $0) }
    }
}
