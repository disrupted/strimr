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
        #if os(tvOS)
            3
        #else
            4
        #endif
    }

    private var size: CGFloat {
        #if os(tvOS)
            36
        #else
            30
        #endif
    }

    private var glyphFont: Font {
        #if os(tvOS)
            .system(size: 18, weight: .semibold)
        #else
            .title3.weight(.semibold)
        #endif
    }
}
