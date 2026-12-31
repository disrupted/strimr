import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

/// Watch status shown on the artwork. All but the row is drawn into the bitmap.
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
    /// tvOS enlarges a focused picture a little more than its card and cuts this share off its left and right.
    private static let focusCrop: CGFloat = 0.009
    private static let blurRadius: CGFloat = 10
    private static let rowFont = UIFont.systemFont(ofSize: 18, weight: .semibold)
    private static let countFont = UIFont.systemFont(ofSize: 18, weight: .bold)
    private static let blurContext = CIContext(options: [.cacheIntermediates: false])

    static func image(
        _ image: UIImage, size: CGSize, scale: CGFloat, status: CardArtworkStatus, isFocused: Bool,
    ) -> UIImage {
        let format = UIGraphicsImageRendererFormat.preferred()
        format.scale = scale * (isFocused ? ArtworkPixelSize.exactFocusScale(for: size) : 1)
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let fill = max(size.width / image.size.width, size.height / image.size.height)
            let drawn = CGSize(width: image.size.width * fill, height: image.size.height * fill)
            image.draw(in: CGRect(
                x: (size.width - drawn.width) / 2, y: (size.height - drawn.height) / 2,
                width: drawn.width, height: drawn.height,
            ))
            if status.showsRow {
                softenCorner(
                    beside: rowWidth(status: status, size: size), size: size, scale: scale, isFocused: isFocused,
                    context: context,
                )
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

    private static func rowWidth(status: CardArtworkStatus, size: CGSize) -> CGFloat {
        let attributes: [NSAttributedString.Key: Any] = [.font: rowFont]
        if status.progress != nil {
            let text = status.remaining.map { ($0 as NSString).size(withAttributes: attributes).width + 10 } ?? 0
            return 40 + text
        }
        let text = ((status.label ?? "") as NSString).size(withAttributes: attributes).width
        return min(size.width - inset(size).width * 2, (status.labelSymbol == nil ? 0 : 15 + 8) + text)
    }

    /// Room beside and below the row. The text's own line height leaves enough below for what tvOS cuts off.
    private static func inset(_ size: CGSize) -> CGSize {
        CGSize(width: 16 + size.width * focusCrop, height: 16)
    }

    // MARK: Corner

    /// Makes the row readable. Worked out at the resting size only, as the blur is darker at another one.
    private static func softenCorner(
        beside rowWidth: CGFloat, size: CGSize, scale: CGFloat, isFocused: Bool,
        context: UIGraphicsImageRendererContext,
    ) {
        let inset = inset(size)
        let reach = CGSize(
            width: min(inset.width + rowWidth + 64, size.width * 1.1), height: inset.height + rowFont.lineHeight + 46,
        )
        let pixels = CGRect(
            x: 0, y: (size.height - reach.height) * scale, width: min(reach.width, size.width) * scale,
            height: reach.height * scale,
        ).integral
        let area = CGRect(
            x: 0, y: pixels.minY / scale, width: pixels.width / scale, height: pixels.height / scale,
        )
        guard let sharp = resized(context.currentImage, area: area, scale: scale) else { return }
        if let blurred = blurred(sharp, size: area.size, reach: reach, scale: scale) {
            context.cgContext.saveGState()
            if isFocused, let mask = cornerMask(size: area.size, reach: reach, scale: scale, strength: 6) {
                // Core Graphics reads masks from the bottom up.
                let flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: area.minY + area.maxY)
                context.cgContext.concatenate(flip)
                context.cgContext.clip(to: area, mask: mask)
                context.cgContext.concatenate(flip)
            }
            UIImage(cgImage: blurred).draw(in: area)
            context.cgContext.restoreGState()
        }
        let row = CGRect(
            x: 0, y: size.height - inset.height - rowFont.lineHeight - area.minY,
            width: min(inset.width + rowWidth, size.width), height: inset.height + rowFont.lineHeight,
        )
        let average = averageColor(of: sharp, in: row, scale: scale)
        let tint = UIColor(
            hue: average.hue, saturation: min(average.saturation * 1.1, 0.7),
            brightness: min(average.brightness * 0.35, 0.16), alpha: 1,
        )
        // Dark artwork carries white text on its own, bright artwork needs all of the tint.
        let strength = 0.22 + 0.46 * smooth((average.brightness - 0.15) / 0.5)
        drawCorner(
            color: tint,
            strength: strength,
            at: CGPoint(x: 0, y: size.height),
            reach: reach,
            context: context.cgContext,
        )
    }

    private static func smooth(_ value: CGFloat) -> CGFloat {
        let value = min(1, max(0, value))
        return value * value * (3 - 2 * value)
    }

    /// Full strength around the row, then a soft fall to nothing at `reach`.
    private static func drawCorner(
        color: UIColor, strength: CGFloat, at corner: CGPoint, reach: CGSize, context: CGContext,
    ) {
        let locations = stride(from: CGFloat(0), through: 1, by: 0.1).map(\.self)
        let colors = locations
            .map { color.withAlphaComponent(min(1, strength * (1 - smooth(($0 - 0.3) / 0.7)))).cgColor }
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: locations,
        ) else { return }
        context.saveGState()
        context.translateBy(x: corner.x, y: corner.y)
        context.scaleBy(x: reach.width / reach.height, y: 1)
        context.drawRadialGradient(
            gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: reach.height, options: [],
        )
        context.restoreGState()
    }

    private static func resized(_ image: UIImage, area: CGRect, scale: CGFloat) -> CGImage? {
        UIGraphicsImageRenderer(size: area.size, format: opaqueFormat(scale: scale)).image { context in
            context.cgContext.interpolationQuality = .high
            image.draw(at: CGPoint(x: -area.minX, y: -area.minY))
        }.cgImage
    }

    private static func cornerMask(size: CGSize, reach: CGSize, scale: CGFloat, strength: CGFloat) -> CGImage? {
        UIGraphicsImageRenderer(size: size, format: opaqueFormat(scale: scale)).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            drawCorner(
                color: .white, strength: strength, at: CGPoint(x: 0, y: size.height), reach: reach,
                context: context.cgContext,
            )
        }.cgImage
    }

    private static func opaqueFormat(scale: CGFloat) -> UIGraphicsImageRendererFormat {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        format.preferredRange = .standard
        return format
    }

    /// The blur itself gets weaker with the distance, as fading a blurred picture over the sharp one shows both.
    private static func blurred(_ corner: CGImage, size: CGSize, reach: CGSize, scale: CGFloat) -> CGImage? {
        guard let mask = cornerMask(size: size, reach: reach, scale: scale, strength: 1) else { return nil }
        let source = CIImage(cgImage: corner)
        let filter = CIFilter.maskedVariableBlur()
        filter.inputImage = source.clampedToExtent()
        filter.mask = CIImage(cgImage: mask).clampedToExtent()
        filter.radius = Float(blurRadius * scale)
        return filter.outputImage.flatMap {
            blurContext.createCGImage($0, from: source.extent, format: .RGBA8, colorSpace: corner.colorSpace)
        }
    }

    private static func averageColor(
        of image: CGImage, in area: CGRect, scale: CGFloat,
    ) -> (hue: CGFloat, saturation: CGFloat, brightness: CGFloat) {
        let pixels = CGRect(
            x: area.minX * scale, y: area.minY * scale, width: area.width * scale, height: area.height * scale,
        )
        guard let corner = image.cropping(to: pixels) else { return (0, 0, 0) }
        let filter = CIFilter.areaAverage()
        let source = CIImage(cgImage: corner)
        filter.inputImage = source
        filter.extent = source.extent
        guard let average = filter.outputImage else { return (0, 0, 0) }
        var bytes = [UInt8](repeating: 0, count: 4)
        blurContext.render(
            average, toBitmap: &bytes, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8,
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB),
        )
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0
        UIColor(
            red: CGFloat(bytes[0]) / 255, green: CGFloat(bytes[1]) / 255, blue: CGFloat(bytes[2]) / 255, alpha: 1,
        ).getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
        return (hue, saturation, brightness)
    }

    // MARK: Row

    /// The resting image is the focused one scaled down, as text drawn at another size moves by part of a pixel.
    static func row(status: CardArtworkStatus, size: CGSize, scale: CGFloat) -> (resting: UIImage, focused: UIImage)? {
        guard status.showsRow else { return nil }
        let format = UIGraphicsImageRendererFormat.preferred()
        format.scale = scale * 2
        format.preferredRange = .standard
        let strip = CGSize(width: size.width, height: (inset(size).height + rowFont.lineHeight + 8).rounded(.up))
        let focused = UIGraphicsImageRenderer(size: strip, format: format).image { context in
            drawRow(status: status, size: strip, scale: scale, context: context.cgContext)
        }
        format.scale = scale
        let resting = UIGraphicsImageRenderer(size: strip, format: format).image { _ in
            focused.draw(at: .zero)
        }
        return (resting, focused)
    }

    /// Everything starts on a whole pixel of the resting card, or it would snap to one when the focus animation ends.
    private static func drawRow(status: CardArtworkStatus, size: CGSize, scale: CGFloat, context: CGContext) {
        func aligned(_ value: CGFloat) -> CGFloat {
            (value * scale).rounded() / scale
        }
        let color = UIColor.white
        let inset = inset(size)
        let midY = size.height - inset.height - rowFont.lineHeight / 2
        let textY = aligned(midY - rowFont.lineHeight / 2 + rowFont.ascender) - rowFont.ascender
        var x = aligned(inset.width)
        if let progress = status.progress {
            let track = CGRect(x: x, y: aligned(midY - 3), width: 40, height: 6)
            let shape = UIBezierPath(roundedRect: track, cornerRadius: 3)
            UIColor.white.withAlphaComponent(0.3).setFill()
            shape.fill()
            context.saveGState()
            shape.addClip()
            color.setFill()
            context.fill(CGRect(
                x: track.minX, y: track.minY, width: aligned(track.width * max(progress, 0.04)), height: track.height,
            ))
            context.restoreGState()
            x = track.maxX + 10
            if let remaining = status.remaining {
                drawText(remaining, x: x, y: textY, color: color)
            }
        } else if let label = status.label {
            if let name = status.labelSymbol, let symbol = symbol(name, pointSize: 15, color: color) {
                symbol.draw(at: CGPoint(x: x, y: aligned(midY - symbol.size.height / 2)))
                x = aligned(x + symbol.size.width + 8)
            }
            drawText(label, x: x, y: textY, color: color, maxX: size.width - inset.width)
        }
    }

    private static func drawText(_ text: String, x: CGFloat, y: CGFloat, color: UIColor, maxX: CGFloat? = nil) {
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
            x: x, y: y,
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
}
