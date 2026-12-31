import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

/// Draws the backdrop of the next episode into one image, as blending its fades live would drop frames.
/// All of it is worked out in floating point and rounded once, with noise: such dark fades show bands otherwise.
nonisolated enum NextEpisodeBackdropRenderer {
    private static let artworkBrightness: Float = 0.2
    private static let artworkOpacity: ClosedRange<Float> = 0.25 ... 0.8
    private static let colorStrength: Float = 0.32
    /// In steps of the finished image.
    private static let noiseStrength: Float = 1.5
    /// The fades are smooth enough to be worked out small and stretched over the screen.
    private static let gridSize = (width: 240, height: 135)
    private static let noiseSide = 256
    private static let context = CIContext(options: [.workingColorSpace: NSNull(), .cacheIntermediates: false])

    /// - Parameter colors: the corners, clockwise from the top left.
    @concurrent
    static func image(
        artwork: UIImage?, colors: [UIColor], size: CGSize, scale: CGFloat, isRightToLeft: Bool,
    ) async -> UIImage? {
        let bounds = CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale).integral
        let picture = artwork?.cgImage.map { CIImage(cgImage: $0) }
        let opacity = picture.map(opacity) ?? 0
        let (visibility, glow) = grids(corners: colors.map(components), opacity: opacity, isRightToLeft: isRightToLeft)
        var result = stretched(glow, over: bounds)
        if let picture {
            result = filling(bounds, with: picture)
                .applyingFilter("CIMultiplyCompositing", parameters: [
                    kCIInputBackgroundImageKey: stretched(visibility, over: bounds),
                ])
                .applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: result])
        }
        result = result.applyingFilter("CIAdditionCompositing", parameters: [
            kCIInputBackgroundImageKey: noise().applyingFilter("CIAffineTile").cropped(to: bounds),
        ])
        return context.createCGImage(
            result, from: bounds, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB),
        ).map { UIImage(cgImage: $0, scale: scale, orientation: .up) }
    }

    /// Dark and bright artwork end up equally visible behind the text.
    private static func opacity(of picture: CIImage) -> Float {
        let filter = CIFilter.areaAverage()
        filter.inputImage = picture
        filter.extent = CGRect(
            x: 0, y: picture.extent.height * 0.4, width: picture.extent.width, height: picture.extent.height * 0.6,
        )
        guard let average = filter.outputImage else { return artworkOpacity.lowerBound }
        var color = [Float](repeating: 0, count: 4)
        context.render(
            average, toBitmap: &color, rowBytes: 16, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBAf,
            colorSpace: nil,
        )
        let brightness = 0.299 * color[0] + 0.587 * color[1] + 0.114 * color[2]
        return min(max(artworkBrightness / max(brightness, 0.01), artworkOpacity.lowerBound), artworkOpacity.upperBound)
    }

    private static func components(_ color: UIColor) -> SIMD3<Float> {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: nil)
        return SIMD3(Float(red), Float(green), Float(blue))
    }

    // MARK: Fades

    /// How much of the artwork shows at each point, and the colour added to it.
    private static func grids(
        corners: [SIMD3<Float>], opacity: Float, isRightToLeft: Bool,
    ) -> (visibility: CIImage, glow: CIImage) {
        let (width, height) = gridSize
        var visibility: [SIMD4<Float>] = []
        var glow: [SIMD4<Float>] = []
        visibility.reserveCapacity(width * height)
        glow.reserveCapacity(width * height)
        for row in 0 ..< height {
            for column in 0 ..< width {
                let across = (Float(column) + 0.5) / Float(width), down = (Float(row) + 0.5) / Float(height)
                let point = SIMD2(isRightToLeft ? 1 - across : across, down)
                // Curved around the top right, as a straight fade shows as a line across the screen.
                let distance = ((point - SIMD2(0.64, 0.02)) / SIMD2(0.86, 0.82)).length
                let shown = opacity * fade((distance - 0.12) / 0.88)
                let light = (1 - 0.9 * fade(progress(of: point, from: SIMD2(0, 1), to: SIMD2(0.75, 0.3))))
                    * (1 - 0.45 * fade(progress(of: point, from: SIMD2(0.4, 1), to: SIMD2(0.62, 0.4))))
                visibility.append(SIMD4(repeating: shown * light).withAlpha(1))
                glow.append(SIMD4(color(at: SIMD2(across, down), corners: corners) * (1 - shown) * light, 1))
            }
        }
        return (image(visibility, width: width, height: height), image(glow, width: width, height: height))
    }

    private static func color(at point: SIMD2<Float>, corners: [SIMD3<Float>]) -> SIMD3<Float> {
        guard corners.count == 4 else { return .zero }
        let top = corners[0] * (1 - point.x) + corners[1] * point.x
        let bottom = corners[3] * (1 - point.x) + corners[2] * point.x
        return (top * (1 - point.y) + bottom * point.y) * colorStrength
    }

    private static func progress(of point: SIMD2<Float>, from start: SIMD2<Float>, to end: SIMD2<Float>) -> Float {
        let direction = end - start
        return ((point - start) * direction).sum() / (direction * direction).sum()
    }

    /// From 1 to 0 without a visible beginning or end.
    private static func fade(_ progress: Float) -> Float {
        let step = min(max(progress, 0), 1)
        return 1 - step * step * step * (step * (step * 6 - 15) + 10)
    }

    // MARK: Images

    private static func noise() -> CIImage {
        var generator = SystemRandomNumberGenerator()
        func sample() -> Float {
            (Float.random(in: 0 ... 1, using: &generator) - Float.random(in: 0 ... 1, using: &generator))
                * noiseStrength / 255
        }
        let pixels = (0 ..< noiseSide * noiseSide).map { _ in SIMD4(sample(), sample(), sample(), 0) }
        return image(pixels, width: noiseSide, height: noiseSide)
    }

    private static func image(_ pixels: [SIMD4<Float>], width: Int, height: Int) -> CIImage {
        CIImage(
            bitmapData: pixels.withUnsafeBytes { Data($0) }, bytesPerRow: width * MemoryLayout<SIMD4<Float>>.stride,
            size: CGSize(width: width, height: height), format: .RGBAf, colorSpace: nil,
        )
    }

    private static func stretched(_ image: CIImage, over bounds: CGRect) -> CIImage {
        image.clampedToExtent().transformed(by: CGAffineTransform(
            scaleX: bounds.width / image.extent.width, y: bounds.height / image.extent.height,
        )).cropped(to: bounds)
    }

    private static func filling(_ bounds: CGRect, with picture: CIImage) -> CIImage {
        let extent = picture.extent
        let fill = max(bounds.width / extent.width, bounds.height / extent.height)
        return picture.transformed(by: CGAffineTransform(scaleX: fill, y: fill).concatenating(CGAffineTransform(
            translationX: (bounds.width - extent.width * fill) / 2, y: (bounds.height - extent.height * fill) / 2,
        ))).cropped(to: bounds)
    }
}

private nonisolated extension SIMD2<Float> {
    var length: Float {
        (self * self).sum().squareRoot()
    }
}

private nonisolated extension SIMD4<Float> {
    func withAlpha(_ alpha: Float) -> SIMD4<Float> {
        SIMD4(x, y, z, alpha)
    }
}
