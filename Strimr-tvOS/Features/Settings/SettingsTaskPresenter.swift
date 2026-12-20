import SwiftUI
import UIKit

extension UIViewController {
    /// SwiftUI flows that are not rebuilt in UIKit yet, such as sign-in and PIN entry, keep their task presentation.
    func presentTask(
        in context: SettingsContext,
        style: TaskPresentationStyle = .modal,
        onDismiss: (@MainActor () -> Void)? = nil,
        @ViewBuilder content: @escaping (_ close: @escaping () -> Void) -> some View,
    ) {
        let host = children.lazy.compactMap { $0 as? SettingsTaskHostController }.first ?? {
            let host = SettingsTaskHostController(context: context)
            addChild(host)
            host.view.frame = .zero
            host.view.isUserInteractionEnabled = false
            view.addSubview(host.view)
            host.didMove(toParent: self)
            return host
        }()
        let tasks = host.tasks
        guard tasks.current == nil else { return }
        tasks.current = SettingsTask(style: style, content: AnyView(content { tasks.dismiss() }), onDismiss: onDismiss)
    }
}

private struct SettingsTask: Identifiable {
    let id = UUID()
    let style: TaskPresentationStyle
    let content: AnyView
    let onDismiss: (@MainActor () -> Void)?
}

@MainActor
@Observable
private final class SettingsTasks {
    var current: SettingsTask?
    @ObservationIgnored private var dismissed: (@MainActor () -> Void)?

    func dismiss() {
        guard let current else { return }
        dismissed = current.onDismiss
        self.current = nil
    }

    func didDismiss() {
        let dismissed = dismissed
        self.dismissed = nil
        dismissed?()
    }
}

private final class SettingsTaskHostController: UIHostingController<AnyView> {
    let tasks = SettingsTasks()

    init(context: SettingsContext) {
        super.init(rootView: AnyView(SettingsTaskHost(tasks: tasks).environment(\.self, context.environment)))
        view.backgroundColor = .clear
    }

    @available(*, unavailable)
    @MainActor dynamic required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

private struct SettingsTaskHost: View {
    let tasks: SettingsTasks

    var body: some View {
        ZStack {
            presenter(.modal)
            presenter(.compactModal)
            presenter(.dialog)
            presenter(.fullScreen)
        }
    }

    private func presenter(_ style: TaskPresentationStyle) -> some View {
        Color.clear.taskPresentation(
            item: Binding(
                get: { tasks.current?.style == style ? tasks.current : nil },
                set: { task in
                    if task == nil {
                        tasks.dismiss()
                    }
                },
            ),
            style: style,
            onDismiss: { tasks.didDismiss() },
        ) { task in
            task.content
        }
    }
}
