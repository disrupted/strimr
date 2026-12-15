import UIKit

/// Blending the backdrop's gradients, artwork, overlay and masks live on every frame dropped frames on an Apple TV 4K.
nonisolated enum HeroBackdropRenderer {
    /// Share of the screen the artwork takes, from the top trailing corner.
    static let artworkShare: CGFloat = 0.66
    private static let artworkDimming: CGFloat = 0.2
    private static let maxGlowBrightness: CGFloat = 0.45
    private static let brightArtworkDimming: CGFloat = 0.35
    /// The glows and fades are smooth enough to be drawn small and stretched over the screen.
    private static let coverWidth: CGFloat = 480

    /// Everything drawn over the artwork as one full-screen image: the corner glows, with a soft hole over the
    /// artwork that carries its fades and its dimming. The artwork below can then change size on its own.
    @concurrent
    static func cover(
        glowColors: [UIColor]?,
        background: UIColor,
        aspectRatio: CGFloat,
        isRightToLeft: Bool,
    ) async -> UIImage {
        let size = CGSize(width: coverWidth, height: (coverWidth / max(aspectRatio, 0.1)).rounded())
        let rect = CGRect(origin: .zero, size: size)
        let visibility = artworkVisibility(size: size, isRightToLeft: isRightToLeft)
        return UIGraphicsImageRenderer(size: size, format: format(opaque: false)).image { context in
            background.setFill()
            context.fill(rect)
            var dimming = artworkDimming
            if let glowColors {
                drawGlows(glowColors.map(toned), in: context.cgContext, size: size)
                let excess = glowColors.map { max(0, brightness(of: $0) - maxGlowBrightness) }.reduce(0, +)
                    / CGFloat(max(glowColors.count, 1))
                dimming += brightArtworkDimming * min(1, excess / (1 - maxGlowBrightness))
            }
            visibility.draw(in: rect, blendMode: .destinationOut, alpha: 1)
            // Adds opacity without color where the artwork shows, which dims it.
            visibility.draw(in: rect, blendMode: .plusLighter, alpha: dimming)
        }
    }

    /// Black where the artwork is fully visible, fading out towards its leading and bottom edges.
    private static func artworkVisibility(size: CGSize, isRightToLeft: Bool) -> UIImage {
        UIGraphicsImageRenderer(size: size, format: format(opaque: false)).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: size))

            let cgContext = context.cgContext
            cgContext.setBlendMode(.destinationIn)
            fade(in: cgContext, from: .zero, to: CGPoint(x: 0, y: size.height * artworkShare))
            let trailing = CGPoint(x: isRightToLeft ? 0 : size.width, y: 0)
            let leading = CGPoint(
                x: isRightToLeft ? size.width * artworkShare : size.width * (1 - artworkShare),
                y: 0,
            )
            fade(in: cgContext, from: trailing, to: leading)
        }
    }

    /// The cover's color at the leading edge about half way down, where a page header sits. Only the two leading
    /// glows reach there.
    static func headerColor(glowColors: [UIColor], background: UIColor, isRightToLeft: Bool) -> UIColor {
        guard glowColors.count == 4 else { return background }
        let top = toned(glowColors[isRightToLeft ? 1 : 0])
        let bottom = toned(glowColors[isRightToLeft ? 2 : 3])
        return mix([(bottom, 0.6), (top, 0.25), (background, 0.15)])
    }

    private static func mix(_ parts: [(color: UIColor, share: CGFloat)]) -> UIColor {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        for part in parts {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
            part.color.getRed(&r, green: &g, blue: &b, alpha: nil)
            red += r * part.share
            green += g * part.share
            blue += b * part.share
        }
        return UIColor(red: red, green: green, blue: blue, alpha: 1)
    }

    private static func brightness(of color: UIColor) -> CGFloat {
        var brightness: CGFloat = 0
        color.getHue(nil, saturation: nil, brightness: &brightness, alpha: nil)
        return brightness
    }

    /// Bright artwork would otherwise light up the whole screen behind white text.
    private static func toned(_ color: UIColor) -> UIColor {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        guard color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha),
              brightness > maxGlowBrightness
        else { return color }
        return UIColor(hue: hue, saturation: saturation, brightness: maxGlowBrightness, alpha: alpha)
    }

    private static func format(opaque: Bool) -> UIGraphicsImageRendererFormat {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = opaque
        format.preferredRange = .standard
        return format
    }

    private static func drawGlows(_ colors: [UIColor], in context: CGContext, size: CGSize) {
        let corners = [
            CGPoint.zero,
            CGPoint(x: size.width, y: 0),
            CGPoint(x: size.width, y: size.height),
            CGPoint(x: 0, y: size.height),
        ]
        let radius = max(size.width, size.height) * 0.75
        for (color, corner) in zip(colors, corners) {
            let stops = [color.cgColor, color.withAlphaComponent(0).cgColor] as CFArray
            guard let glow = CGGradient(colorsSpace: nil, colors: stops, locations: [0, 1]) else { continue }
            context.drawRadialGradient(
                glow,
                startCenter: corner,
                startRadius: 0,
                endCenter: corner,
                endRadius: radius,
                options: [],
            )
        }
    }

    private static func fade(in context: CGContext, from start: CGPoint, to end: CGPoint) {
        let stops = [
            UIColor.black.cgColor,
            UIColor.black.cgColor,
            UIColor.black.withAlphaComponent(0).cgColor,
        ] as CFArray
        guard let gradient = CGGradient(colorsSpace: nil, colors: stops, locations: [0, 0.25, 1]) else { return }
        context.drawLinearGradient(
            gradient,
            start: start,
            end: end,
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation],
        )
    }
}
