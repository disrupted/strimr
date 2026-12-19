import UIKit

/// Opens before the server reports what the deletion removes, and offers Delete once it did.
enum MediaDeletionAlert {
    static func make(
        viewModel: MediaDeletionViewModel,
        toasts: ToastCenter?,
        onDeleted: (() -> Void)?,
        dismissed: @escaping () -> Void,
    ) -> UIAlertController {
        let title = viewModel.item.title
        let alert = UIAlertController(
            title: String(localized: "media.manage.delete.confirmation.title \(title)"),
            message: String(localized: "common.loading"),
            preferredStyle: .alert,
        )
        let delete = UIAlertAction(title: String(localized: "media.manage.delete.confirm"), style: .destructive) { _ in
            dismissed()
            Task {
                await viewModel.delete()
                switch viewModel.state {
                case .deleted:
                    toasts?.show(Toast(style: .success, title: String(localized: "media.manage.delete.done \(title)")))
                    onDeleted?()
                case let .failed(message):
                    toasts?.show(Toast(style: .failure, title: message))
                default:
                    break
                }
            }
        }
        delete.isEnabled = false
        alert.addAction(delete)
        alert.addAction(UIAlertAction(title: String(localized: "common.actions.cancel"), style: .cancel) { _ in
            dismissed()
        })
        Task { [weak alert, weak delete] in
            await viewModel.load()
            switch viewModel.state {
            case let .ready(impact):
                alert?.message = String(localized: "media.manage.delete.confirmation.message \(impact.summary)")
                delete?.isEnabled = true
            case let .failed(message):
                alert?.message = message
            default:
                break
            }
        }
        return alert
    }
}
