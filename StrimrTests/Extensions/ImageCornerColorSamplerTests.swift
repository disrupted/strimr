import CoreGraphics
import ImageIO
@testable import Strimr
import SwiftUI
import Testing
import UniformTypeIdentifiers

struct ImageCornerColorSamplerTests {
    @Test func `reads the corners from the top left clockwise`() async throws {
        let corners: [(red: UInt8, green: UInt8, blue: UInt8)] = [(255, 0, 0), (0, 255, 0), (0, 0, 255), (0, 0, 0)]

        let colors = try await ImageCornerColorSampler.colors(from: image(corners: corners))

        #expect(colors.count == 4)
        for (color, corner) in zip(colors, corners) {
            let resolved = color.resolve(in: EnvironmentValues())
            #expect((resolved.red > 0.5) == (corner.red > 0))
            #expect((resolved.green > 0.5) == (corner.green > 0))
            #expect((resolved.blue > 0.5) == (corner.blue > 0))
        }
    }

    /// A PNG of four solid quarters, given from the top left clockwise.
    private func image(corners: [(red: UInt8, green: UInt8, blue: UInt8)]) throws -> Data {
        let size = 64
        var pixels = [UInt8](repeating: 255, count: size * size * 4)
        for row in 0 ..< size {
            for column in 0 ..< size {
                let isLeft = column < size / 2
                let corner = row < size / 2 ? corners[isLeft ? 0 : 1] : corners[isLeft ? 3 : 2]
                let offset = (row * size + column) * 4
                pixels[offset] = corner.red
                pixels[offset + 1] = corner.green
                pixels[offset + 2] = corner.blue
            }
        }
        let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
        let image = try #require(CGImage(
            width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent,
        ))
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(
            data,
            UTType.png.identifier as CFString,
            1,
            nil,
        ))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }
}
