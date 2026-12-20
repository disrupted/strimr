import SwiftUI

/// Play glyph of the play button, ringed by the resume progress when there is some.
struct PlayProgressIcon: View {
    let progress: Double?

    var body: some View {
        ZStack {
            if let progress {
                Circle()
                    .stroke(.tertiary, lineWidth: lineWidth)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(.primary, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }

            Image(systemName: "play.fill")
                .font(glyphFont)
        }
        .frame(width: size, height: size)
    }

    private var lineWidth: CGFloat {
        4
    }

    private var size: CGFloat {
        30
    }

    private var glyphFont: Font {
        .title3.weight(.semibold)
    }
}
