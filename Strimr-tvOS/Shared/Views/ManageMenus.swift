import UIKit

extension MediaManageController {
    func menu(
        for item: MediaItem,
        quickActions: MediaQuickActions,
        onAccepted: (() -> Void)? = nil,
        beforePerform: @escaping () -> Void = {},
    ) -> UIMenu? {
        let actions = quickActions.manageActions(for: item)
        guard !actions.isEmpty else { return nil }
        let disabled: UIMenuElement.Attributes = isPerforming ? .disabled : []
        return UIMenu(
            title: MediaQuickAction.manage.title,
            image: UIImage(systemName: MediaQuickAction.manage.systemImage),
            children: actions.map { action in
                UIAction(
                    title: action.title,
                    image: UIImage(systemName: action.systemImage),
                    attributes: [.delete, .unmatch].contains(action) ? disabled.union(.destructive) : disabled,
                ) { [weak self] _ in
                    beforePerform()
                    self?.perform(action, on: item, quickActions: quickActions, onAccepted: onAccepted)
                }
            },
        )
    }
}
