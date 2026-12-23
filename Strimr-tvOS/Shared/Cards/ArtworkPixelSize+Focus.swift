import CoreGraphics

extension ArtworkPixelSize {
    /// Room for the system's focus lift, so lifted artwork is not scaled up and softened.
    nonisolated static let focusScale: CGFloat = 1.15

    init?(liftedSize size: CGSize, scale: CGFloat) {
        self.init(displaySize: size, scale: scale * Self.focusScale)
    }
}
