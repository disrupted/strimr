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
        tasks.current = SettingsTask(
            style: style,
            content: AnyView(content { tasks.dismiss() }),
            onDismiss: onDismiss.map { onDismiss in { [weak self] in self?.whenFocusReturns(onDismiss) } },
        )
    }

    /// A push before the focus returned from the presentation would leave the focus in the sidebar.
    private func whenFocusReturns(_ action: @escaping @MainActor () -> Void) {
        guard !isFocusInside else { return action() }
        let once = RunOnce(action)
        Task {
            try? await Task.sleep(for: .seconds(1))
            once.run()
        }
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: UIFocusSystem.didUpdateNotification) {
                guard let self, !once.hasRun else { return }
                if isFocusInside {
                    return once.run()
                }
            }
        }
    }

    private var isFocusInside: Bool {
        (view.window?.windowScene?.focusSystem?.focusedItem as? UIView)?.isDescendant(of: view) == true
    }
}

@MainActor
private final class RunOnce {
    private var action: (@MainActor () -> Void)?

    var hasRun: Bool {
        action == nil
    }

    init(_ action: @escaping @MainActor () -> Void) {
        self.action = action
    }

    func run() {
        let action = action
        self.action = nil
        action?()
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
