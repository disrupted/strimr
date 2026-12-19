import SwiftUI

struct PlayerWrapper: View {
    let session: PlayerSession

    var body: some View {
        PlayerView(session: session)
            .suppressesThemeMusic()
    }
}
