import SwiftUI
import UIKit

/// Base class for details of a title over its page, in front of its dimmed artwork or of the playing video.
class HeroOverlayController: UIViewController, DismissReporting {
    static let verticalInset: CGFloat = 60

    var onDismiss: (() -> Void)?

    private let backdrop: UIViewController?

    /// - Parameter backdrop: the artwork, or nil to blur what is behind.
    init(backdrop: UIViewController?) {
        self.backdrop = backdrop
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
        overrideUserInterfaceStyle = .dark
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        guard let backdrop else {
            addFilling(UIVisualEffectView(effect: UIBlurEffect(style: .dark)))
            return
        }
        view.backgroundColor = UIColor(resource: .background)
        backdrop.view.backgroundColor = .clear
        addChild(backdrop)
        addFilling(backdrop.view)
        backdrop.didMove(toParent: self)
        let dim = UIView()
        dim.backgroundColor = UIColor.black.withAlphaComponent(0.6)
        addFilling(dim)
    }

    private func addFilling(_ filling: UIView) {
        filling.frame = view.bounds
        filling.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(filling)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        fadeAsOneImage()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        fadeAsOneImage()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed {
            onDismiss?()
        }
    }

    /// Faded layer by layer, the backdrop shows the edges of its artwork. UIKit resets this for every transition.
    private func fadeAsOneImage() {
        guard backdrop != nil else { return }
        transitionCoordinator?.animate { [view] _ in
            view?.layer.allowsGroupOpacity = true
        }
    }
}
