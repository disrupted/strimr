import SwiftUI

/// Changes the parental PIN after checking the current one.
struct ParentalPINChangeView: View {
    let onFinished: () -> Void

    @State private var isVerified = false

    var body: some View {
        if isVerified {
            ParentalPINDefinitionView(onDefined: onFinished, onCancel: onFinished)
        } else {
            ParentalPINPrompt(onUnlock: { isVerified = true }, onCancel: onFinished)
        }
    }
}
