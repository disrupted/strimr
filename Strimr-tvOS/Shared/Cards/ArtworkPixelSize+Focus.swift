import CoreGraphics

extension ArtworkPixelSize {
    /// Room for the system's focus lift, so lifted artwork is not scaled up and softened.
    nonisolated static let focusScale: CGFloat = 1.15

    init?(liftedSize size: CGSize, scale: CGFloat) {
        self.init(displaySize: size, scale: scale * Self.focusScale)
    }

    /// tvOS adds this many points to the longer side of a focused picture, whatever its size.
    private nonisolated static let focusGrowth: CGFloat = 42

    nonisolated static func exactFocusScale(for size: CGSize) -> CGFloat {
        1 + focusGrowth / max(size.width, size.height)
    }
}
