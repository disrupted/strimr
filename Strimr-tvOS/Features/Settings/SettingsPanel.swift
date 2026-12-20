import UIKit

enum SettingsPanel {
    static func make(_ page: SettingsPageController) -> PanelController {
        page.style = .panel
        let navigation = UINavigationController(rootViewController: page)
        navigation.setNavigationBarHidden(true, animated: false)
        return PanelController(content: navigation, placement: .side)
    }
}
