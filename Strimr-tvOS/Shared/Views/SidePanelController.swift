import UIKit

final class SidePanelController: UIViewController {
    static let screenInset: CGFloat = 40
    static let maxWidth: CGFloat = 720
    static let widthFraction: CGFloat = 0.44

    private let content: UIViewController
    private let transition = SidePanelTransition()

    init(content: UIViewController) {
        self.content = content
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .custom
        transitioningDelegate = transition
        overrideUserInterfaceStyle = .dark
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [content]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let shape = UIView()
        shape.frame = view.bounds
        shape.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        shape.layer.cornerRadius = LayoutMetrics.overlayCornerRadius
        shape.layer.cornerCurve = .continuous
        shape.clipsToBounds = true
        view.addSubview(shape)
        view.layer.shadowColor = UIColor.black.cgColor
        view.layer.shadowOpacity = 0.35
        view.layer.shadowRadius = 30
        view.layer.shadowOffset = CGSize(width: 0, height: 8)

        let surface: UIView
        if UIAccessibility.isReduceTransparencyEnabled {
            surface = UIView()
            surface.backgroundColor = UIColor.black.withAlphaComponent(0.88)
        } else {
            let glass = UIGlassEffect()
            glass.tintColor = UIColor.black.withAlphaComponent(0.5)
            surface = UIVisualEffectView(effect: glass)
        }
        surface.frame = shape.bounds
        surface.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        shape.addSubview(surface)

        addChild(content)
        content.view.frame = shape.bounds
        content.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        content.view.backgroundColor = .clear
        shape.addSubview(content.view)
        content.didMove(toParent: self)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        view.layer.shadowPath = UIBezierPath(
            roundedRect: view.bounds, cornerRadius: LayoutMetrics.overlayCornerRadius,
        ).cgPath
    }
}

private final class SidePanelTransition: NSObject, UIViewControllerTransitioningDelegate {
    func presentationController(
        forPresented presented: UIViewController,
        presenting: UIViewController?,
        source _: UIViewController,
    ) -> UIPresentationController? {
        SidePanelPresentationController(presentedViewController: presented, presenting: presenting)
    }

    func animationController(
        forPresented _: UIViewController,
        presenting _: UIViewController,
        source _: UIViewController,
    ) -> (any UIViewControllerAnimatedTransitioning)? {
        SidePanelAnimator(isPresenting: true)
    }

    func animationController(forDismissed _: UIViewController) -> (any UIViewControllerAnimatedTransitioning)? {
        SidePanelAnimator(isPresenting: false)
    }
}

private final class SidePanelPresentationController: UIPresentationController {
    override var frameOfPresentedViewInContainerView: CGRect {
        guard let bounds = containerView?.bounds else { return .zero }
        let inset = SidePanelController.screenInset
        let width = min(SidePanelController.maxWidth, bounds.width * SidePanelController.widthFraction)
        return CGRect(x: bounds.maxX - inset - width, y: inset, width: width, height: bounds.height - inset * 2)
    }

    override func containerViewWillLayoutSubviews() {
        super.containerViewWillLayoutSubviews()
        presentedView?.frame = frameOfPresentedViewInContainerView
    }
}

private final class SidePanelAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    private let isPresenting: Bool

    init(isPresenting: Bool) {
        self.isPresenting = isPresenting
    }

    func transitionDuration(using _: (any UIViewControllerContextTransitioning)?) -> TimeInterval {
        isPresenting ? 0.4 : 0.3
    }

    func animateTransition(using context: any UIViewControllerContextTransitioning) {
        let key: UITransitionContextViewControllerKey = isPresenting ? .to : .from
        guard let controller = context.viewController(forKey: key) else {
            context.completeTransition(false)
            return
        }
        let panel = controller.view!
        if isPresenting {
            panel.frame = context.finalFrame(for: controller)
            context.containerView.addSubview(panel)
        }
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        let offscreen = reduceMotion
            ? .identity
            : CGAffineTransform(translationX: panel.frame.width + SidePanelController.screenInset, y: 0)
        let hidden = {
            panel.transform = offscreen
            panel.alpha = reduceMotion ? 0 : 1
        }
        let shown = {
            panel.transform = .identity
            panel.alpha = 1
        }
        if isPresenting {
            hidden()
        }
        UIView.animate(
            springDuration: transitionDuration(using: context),
            bounce: 0,
            options: [.allowUserInteraction],
            animations: isPresenting ? shown : hidden,
        ) { _ in
            let finished = !context.transitionWasCancelled
            if !self.isPresenting, finished {
                panel.removeFromSuperview()
            }
            context.completeTransition(finished)
        }
    }
}
