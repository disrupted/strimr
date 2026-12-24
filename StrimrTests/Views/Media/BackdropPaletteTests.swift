import CoreGraphics
import Foundation
@testable import Strimr
import Testing

struct BackdropPaletteTests {
    private let red = (UInt8(200), UInt8(30), UInt8(30))
    private let blue = (UInt8(30), UInt8(60), UInt8(200))
    private let grey = (UInt8(90), UInt8(90), UInt8(90))

    @Test func `a picture shares all of its colour with itself and none with an opposite one`() throws {
        let first = try fingerprint(left: red, right: red)
        let second = try fingerprint(left: blue, right: blue)

        #expect(abs(first.similarity(to: first) - 1) < 0.001)
        #expect(first.similarity(to: second) < 0.1)
    }

    @Test func `the stored data gives the same fingerprint back`() throws {
        let original = try fingerprint(left: red, right: blue)

        #expect(ArtworkFingerprint(data: original.data) == original)
        #expect(ArtworkFingerprint(data: Data([1, 2, 3])) == nil)
    }

    @Test func `the bottom shows each strong colour on its own side`() throws {
        let palette = try BackdropPalette(fingerprint(left: red, right: blue))

        #expect(palette.bottomLeft.red > palette.bottomLeft.blue)
        #expect(palette.bottomRight.blue > palette.bottomRight.red)
    }

    @Test func `episodes that differ colour the bottom of a show's page`() throws {
        let background = try fingerprint(left: blue, right: blue)
        let episodes = try fingerprint(left: red, right: red)

        let page = BackdropPalette(background: background, episodes: episodes)

        let alone = BackdropPalette(background), below = BackdropPalette(episodes)
        #expect(page.topLeft == alone.topLeft)
        #expect(page.topRight == alone.topRight)
        #expect(page.bottomLeft == below.bottomLeft)
        #expect(page.bottomRight == below.bottomRight)
    }

    @Test func `episodes that match change nothing`() throws {
        let background = try fingerprint(left: blue, right: blue)

        #expect(BackdropPalette(background: background, episodes: background) == BackdropPalette(background))
        #expect(BackdropPalette(background: background, episodes: nil) == BackdropPalette(background))
    }

    @Test(arguments: [(0.0, 1.0), (0.3, 1.0), (0.575, 0.5), (0.85, 0.0), (1.0, 0.0)])
    func `the episodes' share falls with the similarity`(similarity: Double, share: Double) {
        #expect(abs(BackdropPalette.episodeShare(similarity: similarity) - share) < 0.001)
    }

    @Test func `a grey picture stays dark`() throws {
        let palette = try BackdropPalette(fingerprint(left: grey, right: grey))

        for color in [palette.topLeft, palette.topRight, palette.bottomRight, palette.bottomLeft] {
            #expect(max(color.red, color.green, color.blue) < 0.45)
        }
    }

    private func fingerprint(
        left: (UInt8, UInt8, UInt8),
        right: (UInt8, UInt8, UInt8),
    ) throws -> ArtworkFingerprint {
        let (width, height) = (128, 72)
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for index in 0 ..< width * height {
            let color = index % width < width / 2 ? left : right
            pixels[index * 4] = color.0
            pixels[index * 4 + 1] = color.1
            pixels[index * 4 + 2] = color.2
        }
        let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let image = try #require(CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent,
        ))
        return try #require(ArtworkFingerprint(image: image))
    }
}
