import SwiftUI

/// The four corner colours behind a page, made from the fingerprints of the pictures on it.
nonisolated struct BackdropPalette: Equatable {
    var topLeft: BackdropColor
    var topRight: BackdropColor
    var bottomRight: BackdropColor
    var bottomLeft: BackdropColor

    /// Clockwise from the top left.
    var colors: [Color] {
        [topLeft, topRight, bottomRight, bottomLeft].map(\.color)
    }

    /// The top continues the picture's own colours into the page. The bottom shows its one or two strongest ones.
    init(_ fingerprint: ArtworkFingerprint) {
        let prominences = fingerprint.prominences
        let first = prominences.indices.max { prominences[$0] < prominences[$1] } ?? 0
        let other = prominences.indices.filter { Self.distance($0, first) > 4 }
            .max { prominences[$0] < prominences[$1] }
        let second = other.flatMap { prominences[$0] > 0.2 * prominences[first] ? $0 : nil } ?? first

        func rightwardShare(_ hue: Int) -> Double {
            fingerprint.value(.rightwardChroma, around: hue) / max(fingerprint.value(.chroma, around: hue), 1e-9)
        }
        let isFirstLeft = rightwardShare(first) <= rightwardShare(second)
        let main = Accent(fingerprint, hue: first), side = Accent(fingerprint, hue: second)

        topLeft = Self.continuing(fingerprint.topLeft, maxLightness: 0.30)
        topRight = Self.continuing(fingerprint.topRight, maxLightness: 0.42)
        // One colour leads: two strong ones would split the screen into halves.
        bottomRight = (isFirstLeft ? side : main).color(
            lightness: 0.26 ... 0.40, mixedWith: isFirstLeft && first != second ? main : nil,
        )
        bottomLeft = (isFirstLeft ? main : side).color(
            lightness: 0.21 ... 0.29, mixedWith: isFirstLeft ? nil : main,
        )
    }

    /// The page of a show: its episodes colour the bottom, fully while they differ clearly from the background.
    init(background: ArtworkFingerprint, episodes: ArtworkFingerprint?) {
        self.init(background)
        guard let episodes else { return }
        let share = Self.episodeShare(similarity: background.similarity(to: episodes))
        guard share > 0 else { return }
        let bottom = BackdropPalette(episodes)
        bottomRight = bottomRight.mixed(with: bottom.bottomRight, share: share)
        bottomLeft = bottomLeft.mixed(with: bottom.bottomLeft, share: share)
    }

    init(background: ArtworkFingerprint, card: ArtworkFingerprint) {
        self.init(background)
        let bottom = BackdropPalette(card)
        bottomRight = bottom.bottomRight
        bottomLeft = bottom.bottomLeft
    }

    static func episodeShare(similarity: Double) -> Double {
        min(1, max(0, (0.85 - similarity) / (0.85 - 0.3)))
    }

    private static func distance(_ first: Int, _ second: Int) -> Int {
        let steps = abs(first - second)
        return min(steps, ArtworkFingerprint.hueCount - steps)
    }

    private static func continuing(_ corner: ArtworkFingerprint.Lab, maxLightness: Double) -> BackdropColor {
        BackdropColor(
            lightness: min(maxLightness, 0.10 + 0.38 * corner.lightness),
            chroma: min(0.06, max(0.022, hypot(corner.a, corner.b) * 1.35)),
            hue: BackdropColor.withoutBrown(BackdropColor.angle(a: corner.a, b: corner.b)),
        )
    }

    private nonisolated struct Accent {
        let hue: Double
        let chroma: Double

        init(_ fingerprint: ArtworkFingerprint, hue: Int) {
            let a = fingerprint.value(.a, around: hue), b = fingerprint.value(.b, around: hue)
            self.hue = BackdropColor.withoutBrown(BackdropColor.angle(a: a, b: b))
            chroma = hypot(a, b) / max(fingerprint.value(.chroma, around: hue), 1e-9)
        }

        /// A greyish picture gets darker colours instead of paler ones, which would look dusty.
        func color(lightness range: ClosedRange<Double>, mixedWith main: Accent?) -> BackdropColor {
            let vividness = min(1, max(0, (chroma - 0.03) / 0.07))
            // Green, blue and violet look stronger than red at the same value.
            let calm = switch hue {
            case 120 ..< 175: 0.7
            case 245 ..< 320: 0.72
            default: 1.0
            }
            let lightness = range.lowerBound + (range.upperBound - range.lowerBound) * vividness
            let strength = (0.055 + 0.035 * vividness) * calm
            guard let main else { return BackdropColor(lightness: lightness, chroma: strength, hue: hue) }
            let own = hue * .pi / 180, other = main.hue * .pi / 180
            let a = strength * (0.55 * cos(own) + 0.45 * cos(other))
            let b = strength * (0.55 * sin(own) + 0.45 * sin(other))
            return BackdropColor(
                lightness: lightness * 0.9, chroma: hypot(a, b), hue: BackdropColor.angle(a: a, b: b),
            )
        }
    }
}

nonisolated struct BackdropColor: Equatable {
    let red: Double
    let green: Double
    let blue: Double

    var color: Color {
        Color(.sRGB, red: red, green: green, blue: blue)
    }

    /// An OKLab colour, by its hue in degrees.
    init(lightness: Double, chroma: Double, hue: Double) {
        let a = chroma * cos(hue * .pi / 180), b = chroma * sin(hue * .pi / 180)
        let l = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(lightness - 0.0894841775 * a - 1.2914855480 * b, 3)
        func encoded(_ value: Double) -> Double {
            let value = min(1, max(0, value))
            return value <= 0.0031308 ? 12.92 * value : 1.055 * pow(value, 1 / 2.4) - 0.055
        }
        red = encoded(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s)
        green = encoded(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s)
        blue = encoded(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)
    }

    /// Opposite colours would meet in grey, so the mix keeps most of the strength of its two sources.
    func mixed(with other: BackdropColor, share: Double) -> BackdropColor {
        guard share < 1 else { return other }
        let (first, second) = (lab, other.lab)
        let a = first.a + (second.a - first.a) * share, b = first.b + (second.b - first.b) * share
        let mixed = hypot(a, b)
        let wanted = 0.85 * (hypot(first.a, first.b) * (1 - share) + hypot(second.a, second.b) * share)
        return BackdropColor(
            lightness: first.lightness + (second.lightness - first.lightness) * share,
            chroma: mixed < wanted ? min(wanted, mixed * 1.8) : mixed,
            hue: Self.angle(a: a, b: b),
        )
    }

    private var lab: ArtworkFingerprint.Lab {
        func linear(_ value: Double) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let (red, green, blue) = (linear(red), linear(green), linear(blue))
        let l = cbrt(0.4122214708 * red + 0.5363325363 * green + 0.0514459929 * blue)
        let m = cbrt(0.2119034982 * red + 0.6806995451 * green + 0.1073969566 * blue)
        let s = cbrt(0.0883024619 * red + 0.2817188376 * green + 0.6299787005 * blue)
        return ArtworkFingerprint.Lab(
            lightness: 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            a: 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            b: 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
        )
    }

    static func angle(a: Double, b: Double) -> Double {
        (atan2(b, a) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    /// Dark orange and yellow look brown, so they become rust.
    static func withoutBrown(_ hue: Double) -> Double {
        switch hue {
        case 30 ..< 45: 30 + (hue - 30) * 0.55
        case 45 ..< 120: 38 + (hue - 45) * 0.1
        case 120 ..< 160: 160 + (hue - 120) * 0.1
        default: hue
        }
    }
}
