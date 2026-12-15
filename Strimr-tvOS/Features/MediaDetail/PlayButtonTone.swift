import Foundation

nonisolated enum PlayButtonTone {
    struct RGB: Equatable {
        var red: Double
        var green: Double
        var blue: Double

        var luma: Double {
            0.299 * red + 0.587 * green + 0.114 * blue
        }

        func mixed(with other: RGB, share: Double) -> RGB {
            RGB(
                red: red * (1 - share) + other.red * share,
                green: green * (1 - share) + other.green * share,
                blue: blue * (1 - share) + other.blue * share,
            )
        }
    }

    static let opacity = 0.85
    private static let darkerContrast = 0.07
    private static let lighterContrast = 0.16
    private static let darkestFill = 0.14
    private static let liftedSaturation = 0.6

    static func fill(over backdrop: RGB) -> RGB {
        let (hue, saturation, brightness) = hsb(backdrop)
        // Grey artwork has no hue worth amplifying.
        let floor = 0.35 * min(max((saturation - 0.05) / 0.15, 0), 1)
        let tone = min(max(saturation * 1.3, floor), 0.75)
        func contrast(_ fill: RGB) -> Double {
            fill.mixed(with: backdrop, share: 1 - opacity).luma - backdrop.luma
        }
        var darker = min(max(brightness * 0.65, 0.2), 0.38)
        while darker > darkestFill, contrast(rgb(hue: hue, saturation: tone, brightness: darker)) > -darkerContrast {
            darker -= 0.02
        }
        let dark = rgb(hue: hue, saturation: tone, brightness: darker)
        if contrast(dark) <= -darkerContrast {
            return dark
        }
        // A dark backdrop leaves no room below it, so the fill is lifted above it instead.
        var lighter = brightness
        var lifted = dark
        repeat {
            lighter += 0.02
            lifted = rgb(hue: hue, saturation: tone * liftedSaturation, brightness: lighter)
        } while lighter < 0.6 && contrast(lifted) < lighterContrast
        return lifted
    }

    static func hsb(_ color: RGB) -> (hue: Double, saturation: Double, brightness: Double) {
        let high = max(color.red, color.green, color.blue)
        let low = min(color.red, color.green, color.blue)
        let range = high - low
        guard range > 0 else { return (0, 0, high) }
        var hue: Double = if high == color.red {
            (color.green - color.blue) / range
        } else if high == color.green {
            2 + (color.blue - color.red) / range
        } else {
            4 + (color.red - color.green) / range
        }
        hue = (hue / 6).truncatingRemainder(dividingBy: 1)
        return (hue < 0 ? hue + 1 : hue, range / high, high)
    }

    static func rgb(hue: Double, saturation: Double, brightness: Double) -> RGB {
        let sector = hue * 6
        let index = Int(sector) % 6
        let fraction = sector - sector.rounded(.down)
        let low = brightness * (1 - saturation)
        let falling = brightness * (1 - saturation * fraction)
        let rising = brightness * (1 - saturation * (1 - fraction))
        return switch index {
        case 0: RGB(red: brightness, green: rising, blue: low)
        case 1: RGB(red: falling, green: brightness, blue: low)
        case 2: RGB(red: low, green: brightness, blue: rising)
        case 3: RGB(red: low, green: falling, blue: brightness)
        case 4: RGB(red: rising, green: low, blue: brightness)
        default: RGB(red: brightness, green: low, blue: falling)
        }
    }
}
