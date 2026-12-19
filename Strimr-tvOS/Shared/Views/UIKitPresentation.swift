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
        // A custom presentation restores focus only within its presenter, which must hold the focused view.
        var source = presenter.view.window?.rootViewController ?? presenter
        while let presented = source.presentedViewController, !presented.isBeingDismissed {
            source = presented
        }
        source.present(controller, animated: true)
    }
}
