import UIKit

extension UIImage {
    /// A template image, so it takes the colour of the button it sits in.
    static func progressRing(
        _ progress: Double,
        diameter: CGFloat,
        lineWidth: CGFloat,
        symbol: UIImage? = nil,
    ) -> UIImage {
        let size = CGSize(width: diameter, height: diameter)
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            let center = CGPoint(x: diameter / 2, y: diameter / 2)
            let radius = (diameter - lineWidth) / 2
            let track = UIBezierPath(
                arcCenter: center, radius: radius, startAngle: 0, endAngle: 2 * .pi, clockwise: true,
            )
            track.lineWidth = lineWidth
            UIColor.black.withAlphaComponent(0.3).setStroke()
            track.stroke()

            let start = -CGFloat.pi / 2
            let arc = UIBezierPath(
                arcCenter: center,
                radius: radius,
                startAngle: start,
                endAngle: start + 2 * .pi * min(max(progress, 0), 1),
                clockwise: true,
            )
            arc.lineWidth = lineWidth
            arc.lineCapStyle = .round
            UIColor.black.setStroke()
            arc.stroke()

            if let glyph = symbol?.withTintColor(.black, renderingMode: .alwaysOriginal) {
                glyph.draw(at: CGPoint(x: center.x - glyph.size.width / 2, y: center.y - glyph.size.height / 2))
            }
        }
        return image.withRenderingMode(.alwaysTemplate)
    }
}
