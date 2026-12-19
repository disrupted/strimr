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

private struct UIKitPresenter<Item: Identifiable>: UIViewControllerRepresentable {
    @Binding var item: Item?
    let onDismiss: ((Item) -> Void)?
    let make: (Item, EnvironmentValues) -> any DismissReporting

    final class Coordinator {
        var presented: (id: Item.ID, controller: UIViewController)?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIViewController(context _: Context) -> UIViewController {
        UIViewController()
    }

    func updateUIViewController(_ presenter: UIViewController, context: Context) {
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
        presenter.frontmostPresenter.present(controller, animated: true)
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

private struct UIKitAlertPresenter<Item: Identifiable>: UIViewControllerRepresentable {
    @Binding var item: Item?
    let make: (Item, EnvironmentValues, @escaping () -> Void) -> UIAlertController

    final class Coordinator {
        var presentedID: Item.ID?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIViewController(context _: Context) -> UIViewController {
        UIViewController()
    }

    func updateUIViewController(_ presenter: UIViewController, context: Context) {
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
        presenter.frontmostPresenter.present(alert, animated: true)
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
}
