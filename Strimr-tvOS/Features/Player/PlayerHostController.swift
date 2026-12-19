import SwiftUI
import UIKit

final class PlayerHostController: UIHostingController<AnyView>, DismissReporting {
    var onDismiss: (() -> Void)?
    private let onUnhandledBack: () -> Void

    init(rootView: some View, environment: EnvironmentValues, onUnhandledBack: @escaping () -> Void) {
        self.onUnhandledBack = onUnhandledBack
        super.init(rootView: AnyView(rootView.environment(\.self, environment)))
        // SwiftUI views under the player still update their focus state, which crashes once they leave the window.
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }

    @available(*, unavailable)
    @MainActor dynamic required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed {
            onDismiss?()
        }
    }

    /// A Back press reaches the host only when nothing in the player handled it, such as when no view has focus.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard presses.contains(where: { $0.type == .menu }) else {
            super.pressesBegan(presses, with: event)
            return
        }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard presses.contains(where: { $0.type == .menu }) else {
            super.pressesEnded(presses, with: event)
            return
        }
        onUnhandledBack()
    }
}
