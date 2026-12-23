import CoreImage
import UIKit

/// Watch status drawn into the artwork bitmap, so it moves exactly with the system focus lift and tilt.
nonisolated struct CardArtworkStatus: Hashable, Sendable {
    var progress: Double?
    var remaining: String?
    var label: String?
    var labelSymbol: String? = "play.fill"
    var watched = false
    var unwatchedCount: Int?
    var hidesSpoiler = false

    var showsRow: Bool {
        progress != nil || label != nil
    }

    var isEmpty: Bool {
        !showsRow && unwatchedCount == nil && !watched && !hidesSpoiler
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

    static func images(_ image: UIImage, size: CGSize, scale: CGFloat, status: CardArtworkStatus) -> Images {
        let blurred = frosts(status) ? blurred(image) : nil
        let resting = render(image, blurred: blurred, size: size, scale: scale, status: status, focused: false)
        guard status.showsRow else { return Images(resting: resting, focused: resting) }
        let focused = render(image, blurred: blurred, size: size, scale: scale, status: status, focused: true)
        return Images(resting: resting, focused: focused)
    }

    /// The focus effect follows the transparent corners, so a round photo is drawn round rather than masked.
    static func circular(_ image: UIImage, side: CGFloat, scale: CGFloat) -> UIImage {
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        let format = UIGraphicsImageRendererFormat.preferred()
        format.scale = scale * ArtworkPixelSize.focusScale
        return UIGraphicsImageRenderer(size: bounds.size, format: format).image { _ in
            UIBezierPath(ovalIn: bounds).addClip()
            let fill = max(side / image.size.width, side / image.size.height)
            let size = CGSize(width: image.size.width * fill, height: image.size.height * fill)
            image.draw(in: CGRect(
                x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height,
            ))
        }
    }

    /// A lone checkmark needs no frost, and blurring a logo behind it only smears the logo.
    private static func frosts(_ status: CardArtworkStatus) -> Bool {
        status.progress != nil || status.label != nil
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
        format.scale = scale * ArtworkPixelSize.focusScale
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
                let spot = spotEllipse(rowWidth: rowWidth(status: status, size: size), size: size)
                if let blurred {
                    cg.beginTransparencyLayer(auxiliaryInfo: nil)
                    blurred.draw(in: artRect)
                    cg.setBlendMode(.destinationIn)
                    drawSpot(spot, color: .black, alphas: [1, 1, 0.75, 0.3, 0], context: cg)
                    cg.setBlendMode(.normal)
                    cg.endTransparencyLayer()
                }
                let tint = sampledTint(image, artRect: artRect, size: size, region: spot)
                drawSpot(spot, color: tint, alphas: [0.55, 0.48, 0.28, 0.08, 0], context: cg)
                drawRow(status: status, size: size, focused: focused, context: cg)
            }
            if let count = status.unwatchedCount {
                drawCount(count, size: size)
            } else if status.watched, status.progress == nil {
                drawWatched(size: size)
            }
            if status.hidesSpoiler {
                drawSpoilerMark()
            }
        }
    }

    private static func rowWidth(status: CardArtworkStatus, size: CGSize) -> CGFloat {
        let attributes: [NSAttributedString.Key: Any] = [.font: rowFont]
        if status.progress != nil {
            let text = status.remaining.map { ($0 as NSString).size(withAttributes: attributes).width + 10 } ?? 0
            return 40 + text
        }
        let text = ((status.label ?? "") as NSString).size(withAttributes: attributes).width
        return min(size.width - inset * 2, (status.labelSymbol == nil ? 0 : 15 + 8) + text)
    }

    private static func spotEllipse(rowWidth: CGFloat, size: CGSize) -> CGRect {
        let center = CGPoint(x: inset + rowWidth * 0.4, y: size.height - inset - rowFont.lineHeight / 2 + 6)
        let radiusX = rowWidth * 0.6 + inset + 22
        let radiusY = rowFont.lineHeight / 2 + inset + 10
        return CGRect(x: center.x - radiusX, y: center.y - radiusY, width: radiusX * 2, height: radiusY * 2)
    }

    private static func drawSpot(_ ellipse: CGRect, color: UIColor, alphas: [CGFloat], context: CGContext) {
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: alphas.map { color.withAlphaComponent($0).cgColor } as CFArray,
            locations: [0, 0.4, 0.7, 0.88, 1],
        ) else { return }
        let radius = ellipse.height / 2
        context.saveGState()
        context.translateBy(x: ellipse.midX, y: ellipse.midY)
        context.scaleBy(x: ellipse.width / ellipse.height, y: 1)
        context.drawRadialGradient(
            gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: radius,
            options: .drawsAfterEndLocation,
        )
        context.restoreGState()
    }

    /// The artwork's own colour under the row, darkened, so the spot reads as part of the poster.
    private static func sampledTint(_ image: UIImage, artRect: CGRect, size: CGSize, region: CGRect) -> UIColor {
        let region = region.intersection(CGRect(origin: .zero, size: size))
        guard let cgImage = image.cgImage, !region.isEmpty else { return .black }
        let side = 8
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let average: (CGFloat, CGFloat, CGFloat)? = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
            ) else { return nil }
            context.interpolationQuality = .medium
            let sx = CGFloat(side) / region.width
            let sy = CGFloat(side) / region.height
            context.draw(cgImage, in: CGRect(
                x: (artRect.minX - region.minX) * sx,
                y: (region.maxY - artRect.maxY) * sy,
                width: artRect.width * sx, height: artRect.height * sy,
            ))
            var sum: (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
            for index in stride(from: 0, to: buffer.count, by: 4) {
                sum.0 += CGFloat(buffer[index])
                sum.1 += CGFloat(buffer[index + 1])
                sum.2 += CGFloat(buffer[index + 2])
            }
            let count = CGFloat(side * side) * 255
            return (sum.0 / count, sum.1 / count, sum.2 / count)
        }
        guard let average else { return .black }
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        UIColor(red: average.0, green: average.1, blue: average.2, alpha: 1)
            .getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
        return UIColor(
            hue: hue,
            saturation: min(saturation * 1.1, 0.7),
            brightness: min(brightness * 0.35, 0.16),
            alpha: 1,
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
            if let name = status.labelSymbol, let symbol = symbol(name, pointSize: 15, color: color) {
                symbol.draw(at: CGPoint(x: x, y: midY - symbol.size.height / 2))
                x += symbol.size.width + 8
            }
            drawText(label, x: x, midY: midY, color: color, maxX: size.width - inset)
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

    /// Top right like the unwatched count, clear of the titles most posters carry at the bottom.
    private static func drawWatched(size: CGSize) {
        guard let symbol = UIImage(
            systemName: "checkmark.circle.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 26, weight: .semibold)
                .applying(UIImage.SymbolConfiguration(paletteColors: [.white, UIColor.black.withAlphaComponent(0.55)])),
        ) else { return }
        symbol.draw(at: CGPoint(x: size.width - 12 - symbol.size.width, y: 12))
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

    private static func blurred(_ image: UIImage) -> UIImage? {
        guard let cgImage = image.cgImage else { return nil }
        let small = CIImage(cgImage: cgImage).transformed(by: CGAffineTransform(scaleX: 0.25, y: 0.25))
        let output = small.clampedToExtent().applyingGaussianBlur(sigma: 6).cropped(to: small.extent)
        return blurContext.createCGImage(output, from: small.extent).map { UIImage(cgImage: $0) }
    }
}
