import SwiftUI
import UIKit

/// Calls `onDismiss` from `viewDidDisappear` once `isBeingDismissed`.
protocol DismissReporting: UIViewController {
    var onDismiss: (() -> Void)? { get set }
}

extension View {
    func uiKitPresentation<Item: Identifiable>(
        item: Binding<Item?>,
        onDismiss: ((Item) -> Void)? = nil,
        make: @escaping (Item, EnvironmentValues) -> any DismissReporting,
    ) -> some View {
        background(UIKitPresenter(item: item, onDismiss: onDismiss, make: make).frame(width: 0, height: 0))
    }
}

extension View {
    func uiKitPresentation(
        isPresented: Binding<Bool>,
        onDismiss: (() -> Void)? = nil,
        make: @escaping (EnvironmentValues) -> any DismissReporting,
    ) -> some View {
        uiKitPresentation(
            item: Binding {
                isPresented.wrappedValue ? PresentedFlag() : nil
            } set: {
                isPresented.wrappedValue = $0 != nil
            },
            onDismiss: { _ in onDismiss?() },
            make: { _, environment in make(environment) },
        )
    }
}

private struct PresentedFlag: Identifiable {
    var id: Int {
        0
    }
}

private struct UIKitPresenter<Item: Identifiable>: UIViewRepresentable {
    @Binding var item: Item?
    let onDismiss: ((Item) -> Void)?
    let make: (Item, EnvironmentValues) -> any DismissReporting

    final class Coordinator {
        var presented: (id: Item.ID, controller: UIViewController)?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context _: Context) -> PresentationAnchor {
        PresentationAnchor()
    }

    func updateUIView(_ presenter: PresentationAnchor, context: Context) {
        let coordinator = context.coordinator
        if let presented = coordinator.presented, presented.id != item?.id {
            coordinator.presented = nil
            if presented.controller.presentingViewController != nil {
                presented.controller.dismiss(animated: true)
            }
        }
        guard let item, coordinator.presented == nil else { return }
        let controller = make(item, context.environment)
        let id = item.id
        controller.onDismiss = { [binding = $item, onDismiss] in
            guard coordinator.presented?.id == id else { return }
            coordinator.presented = nil
            binding.wrappedValue = nil
            onDismiss?(item)
        }
        coordinator.presented = (id, controller)
        presenter.whenInWindow { [weak presenter] in
            presenter?.root?.presentFromFront(controller) { [weak presenter] in
                presenter?.window != nil && coordinator.presented?.id == id
            }
        }
    }
}

extension View {
    func uiKitAlert<Item: Identifiable>(
        item: Binding<Item?>,
        make: @escaping (Item, EnvironmentValues, _ dismissed: @escaping () -> Void) -> UIAlertController,
    ) -> some View {
        background(UIKitAlertPresenter(item: item, make: make).frame(width: 0, height: 0))
    }
}

private struct UIKitAlertPresenter<Item: Identifiable>: UIViewRepresentable {
    @Binding var item: Item?
    let make: (Item, EnvironmentValues, @escaping () -> Void) -> UIAlertController

    final class Coordinator {
        var presentedID: Item.ID?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context _: Context) -> PresentationAnchor {
        PresentationAnchor()
    }

    func updateUIView(_ presenter: PresentationAnchor, context: Context) {
        let coordinator = context.coordinator
        guard let item else {
            coordinator.presentedID = nil
            return
        }
        guard coordinator.presentedID != item.id else { return }
        let id = item.id
        coordinator.presentedID = id
        let alert = make(item, context.environment) { [binding = $item] in
            guard coordinator.presentedID == id else { return }
            coordinator.presentedID = nil
            binding.wrappedValue = nil
        }
        presenter.whenInWindow { [weak presenter] in
            presenter?.root?.presentFromFront(alert) { [weak presenter] in
                presenter?.window != nil && coordinator.presentedID == id
            }
        }
    }
}

/// SwiftUI can create a presenter together with the item it presents, and updates it before it is in the window.
private final class PresentationAnchor: UIView {
    private var pending: (() -> Void)?

    var root: UIViewController? {
        window?.rootViewController
    }

    func whenInWindow(_ action: @escaping () -> Void) {
        guard window == nil else {
            action()
            return
        }
        pending = action
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, pending != nil else { return }
        Task { [weak self] in
            guard let self, window != nil else { return }
            pending?()
            pending = nil
        }
    }
}

extension UIViewController {
    /// A custom presentation restores focus only within its presenter, which must hold the focused view.
    var frontmostPresenter: UIViewController {
        var source = view.window?.rootViewController ?? self
        while let presented = source.presentedViewController, !presented.isBeingDismissed {
            source = presented
        }
        return source
    }

    /// UIKit gives the focus back to the view focused when a presentation started. One started from a menu that is
    /// still closing waits until the menu gave the focus back to its button.
    func presentFromFront(_ controller: UIViewController, while isWanted: @escaping () -> Bool) {
        guard let focused = focusedView, !focused.isDescendant(of: frontmostPresenter.view) else {
            frontmostPresenter.present(controller, animated: true)
            return
        }
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: UIFocusSystem.didUpdateNotification) {
                guard let self, isWanted() else { return }
                if let focused = focusedView, focused.isDescendant(of: frontmostPresenter.view) {
                    frontmostPresenter.present(controller, animated: true)
                    return
                }
            }
        }
    }

    private var focusedView: UIView? {
        view.window?.windowScene?.focusSystem?.focusedItem as? UIView
    }
}
