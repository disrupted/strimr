import CoreGraphics
import Foundation

/// A picture's colours as sums per hue. Those of several pictures can be added up and compared.
nonisolated struct ArtworkFingerprint: Equatable {
    nonisolated enum Measure: Int, CaseIterable {
        /// How much a hue stands out, and its colour, both in lit areas only.
        case prominence, litChroma
        /// Everywhere: the OKLab axes, the colour, and the colour weighted towards the right edge.
        case a, b, chroma, rightwardChroma
    }

    nonisolated struct Lab: Equatable {
        var lightness: Double
        var a: Double
        var b: Double
    }

    static let hueCount = 24
    private static let sampleSize = (width: 64, height: 36)
    private static let cornersStart = hueCount * Measure.allCases.count
    private static let valueCount = cornersStart + 6

    private var values: [Float]

    init(sum fingerprints: [ArtworkFingerprint]) {
        values = [Float](repeating: 0, count: Self.valueCount)
        for fingerprint in fingerprints {
            for index in values.indices {
                values[index] += fingerprint.values[index]
            }
        }
    }

    init?(data: Data) {
        guard data.count == Self.valueCount * MemoryLayout<Float>.size else { return nil }
        values = [Float](unsafeUninitializedCapacity: Self.valueCount) { buffer, count in
            _ = data.copyBytes(to: buffer)
            count = Self.valueCount
        }
    }

    var data: Data {
        values.withUnsafeBytes { Data($0) }
    }

    @concurrent
    static func make(from image: CGImage) async -> ArtworkFingerprint? {
        ArtworkFingerprint(image: image)
    }

    init?(image: CGImage) {
        let (width, height) = Self.sampleSize
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
        ) else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        values = [Float](repeating: 0, count: Self.valueCount)
        var cornerPixels: [Float] = [0, 0]
        let pixelShare = 1 / Float(width * height)
        for index in 0 ..< width * height {
            let (lightness, a, b) = Self.lab(
                red: Self.linear[Int(bytes[index * 4])],
                green: Self.linear[Int(bytes[index * 4 + 1])],
                blue: Self.linear[Int(bytes[index * 4 + 2])],
            )
            let x = Float(index % width) / Float(width - 1), y = Float(index / width) / Float(height - 1)
            let chroma = (a * a + b * b).squareRoot()
            let angle = (atan2(b, a) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
            let hue = Int(angle / 360 * Float(Self.hueCount)) % Self.hueCount
            let part = chroma * pixelShare
            if lightness > 0.12 {
                add(chroma * part * Self.weight(angle: angle, chroma: chroma), to: .prominence, hue: hue)
                add(part, to: .litChroma, hue: hue)
            }
            add(a * part, to: .a, hue: hue)
            add(b * part, to: .b, hue: hue)
            add(part, to: .chroma, hue: hue)
            add(part * x, to: .rightwardChroma, hue: hue)
            if y < 0.6, x < 0.35 || x > 0.65 {
                let side = x < 0.35 ? 0 : 1
                let start = Self.cornersStart + side * 3
                values[start] += lightness
                values[start + 1] += a
                values[start + 2] += b
                cornerPixels[side] += 1
            }
        }
        for index in 0 ..< 6 {
            values[Self.cornersStart + index] /= max(cornerPixels[index / 3], 1)
        }
    }

    /// Skin and foliage fill many pictures without being what one remembers of them.
    private static func weight(angle: Float, chroma: Float) -> Float {
        var weight: Float = 1
        if angle >= 35, angle <= 80, chroma < 0.08 {
            weight *= 0.35
        }
        if angle >= 80, angle <= 160 {
            weight *= 0.4
        }
        return weight
    }

    private mutating func add(_ value: Float, to measure: Measure, hue: Int) {
        values[measure.rawValue * Self.hueCount + hue] += value
    }

    private static let linear: [Float] = (0 ..< 256).map {
        let value = Float($0) / 255
        return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }

    private static func lab(red: Float, green: Float, blue: Float) -> (Float, Float, Float) {
        let l = cbrt(0.4122214708 * red + 0.5363325363 * green + 0.0514459929 * blue)
        let m = cbrt(0.2119034982 * red + 0.6806995451 * green + 0.1073969566 * blue)
        let s = cbrt(0.0883024619 * red + 0.2817188376 * green + 0.6299787005 * blue)
        return (
            0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
        )
    }

    // MARK: Reading

    /// The sum over a hue and its two neighbours.
    func value(_ measure: Measure, around hue: Int) -> Double {
        (-1 ... 1).map { value(measure, hue + $0) }.reduce(0, +)
    }

    /// Per hue, with some of its neighbours, so a colour on the border of two hues counts as one.
    var prominences: [Double] {
        (0 ..< Self.hueCount).map {
            value(.prominence, $0) + 0.6 * (value(.prominence, $0 + 1) + value(.prominence, $0 - 1))
        }
    }

    var topLeft: Lab {
        corner(0)
    }

    var topRight: Lab {
        corner(1)
    }

    /// How much of their colour two fingerprints share, by hue: 0 is nothing, 1 is all.
    func similarity(to other: ArtworkFingerprint) -> Double {
        zip(hueShares, other.hueShares).map(min).reduce(0, +)
    }

    private var hueShares: [Double] {
        let smooth = (0 ..< Self.hueCount).map { hue in
            value(.litChroma, hue)
                + 0.7 * (value(.litChroma, hue + 1) + value(.litChroma, hue - 1))
                + 0.3 * (value(.litChroma, hue + 2) + value(.litChroma, hue - 2))
        }
        let sum = max(smooth.reduce(0, +), 1e-9)
        return smooth.map { $0 / sum }
    }

    private func value(_ measure: Measure, _ hue: Int) -> Double {
        Double(values[measure.rawValue * Self.hueCount + (hue + Self.hueCount) % Self.hueCount])
    }

    private func corner(_ side: Int) -> Lab {
        let start = Self.cornersStart + side * 3
        return Lab(
            lightness: Double(values[start]), a: Double(values[start + 1]), b: Double(values[start + 2]),
        )
    }
}
