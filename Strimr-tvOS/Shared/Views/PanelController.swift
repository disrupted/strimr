import UIKit

final class PanelController: UIViewController, DismissReporting {
    enum Placement {
        case side
        case center
    }

    static let sideInset: CGFloat = 40
    static let sideMaxWidth: CGFloat = 720
    static let sideWidthFraction: CGFloat = 0.44
    static let centerInset: CGFloat = 48
    static let centerMaxWidth: CGFloat = 1640

    let placement: Placement
    var onDismiss: (() -> Void)?

    private let content: UIViewController
    private let contentInset: CGFloat
    private let transition = PanelTransition()

    init(content: UIViewController, placement: Placement, contentInset: CGFloat = 0) {
        self.content = content
        self.placement = placement
        self.contentInset = contentInset
        super.init(nibName: nil, bundle: nil)
        preferredContentSize = content.preferredContentSize
        modalPresentationStyle = .custom
        transitioningDelegate = transition
        overrideUserInterfaceStyle = .dark
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private lazy var focusCoordinator = FocusCoordinator(self) { [weak self] in
        let page = (self?.content as? UINavigationController)?.topViewController ?? self?.content
        return (page as? any FocusRowsProviding)?.focusRows ?? []
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        if let target = focusCoordinator.target {
            return [target]
        }
        return [content]
    }

    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        focusCoordinator.allows(context) && super.shouldUpdateFocus(in: context)
    }

    override func loadView() {
        view = focusCoordinator.makePageView()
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
        content.view.backgroundColor = .clear
        shape.addSubview(content.view)
        content.didMove(toParent: self)
    }

    override func preferredContentSizeDidChange(forChildContentContainer container: any UIContentContainer) {
        super.preferredContentSizeDidChange(forChildContentContainer: container)
        preferredContentSize = container.preferredContentSize
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed {
            onDismiss?()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        content.view.frame = view.bounds.insetBy(dx: contentInset, dy: contentInset)
        view.layer.shadowPath = UIBezierPath(
            roundedRect: view.bounds, cornerRadius: LayoutMetrics.overlayCornerRadius,
        ).cgPath
    }
}

private final class PanelTransition: NSObject, UIViewControllerTransitioningDelegate {
    func presentationController(
        forPresented presented: UIViewController,
        presenting: UIViewController?,
        source _: UIViewController,
    ) -> UIPresentationController? {
        PanelPresentationController(presentedViewController: presented, presenting: presenting)
    }

    func animationController(
        forPresented _: UIViewController,
        presenting _: UIViewController,
        source _: UIViewController,
    ) -> (any UIViewControllerAnimatedTransitioning)? {
        PanelAnimator(isPresenting: true)
    }

    func animationController(forDismissed _: UIViewController) -> (any UIViewControllerAnimatedTransitioning)? {
        PanelAnimator(isPresenting: false)
    }
}

private final class PanelPresentationController: UIPresentationController {
    private let dimming = UIView()

    private var placement: PanelController.Placement {
        (presentedViewController as? PanelController)?.placement ?? .side
    }

    override var frameOfPresentedViewInContainerView: CGRect {
        guard let bounds = containerView?.bounds else { return .zero }
        switch placement {
        case .side:
            let inset = PanelController.sideInset
            let width = min(PanelController.sideMaxWidth, bounds.width * PanelController.sideWidthFraction)
            return CGRect(x: bounds.maxX - inset - width, y: inset, width: width, height: bounds.height - inset * 2)
        case .center:
            let inset = PanelController.centerInset
            let width = min(PanelController.centerMaxWidth, bounds.width - inset * 2)
            let maxHeight = bounds.height - inset * 2
            let fitting = presentedViewController.preferredContentSize.height
            let height = fitting > 0 ? min(fitting, maxHeight) : maxHeight
            return CGRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2, width: width, height: height)
        }
    }

    override func presentationTransitionWillBegin() {
        guard placement == .center, let containerView else { return }
        dimming.backgroundColor = UIColor.black.withAlphaComponent(0.6)
        dimming.frame = containerView.bounds
        dimming.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        dimming.alpha = 0
        containerView.insertSubview(dimming, at: 0)
        animateDimming(to: 1)
    }

    override func dismissalTransitionWillBegin() {
        animateDimming(to: 0)
    }

    override func containerViewWillLayoutSubviews() {
        super.containerViewWillLayoutSubviews()
        presentedView?.frame = frameOfPresentedViewInContainerView
    }

    override func preferredContentSizeDidChange(forChildContentContainer container: any UIContentContainer) {
        super.preferredContentSizeDidChange(forChildContentContainer: container)
        guard let containerView, let presentedView, presentedView.frame != frameOfPresentedViewInContainerView else {
            return
        }
        containerView.setNeedsLayout()
        UIView.animate(springDuration: 0.35, bounce: 0) {
            containerView.layoutIfNeeded()
            presentedView.layoutIfNeeded()
        }
    }

    private func animateDimming(to alpha: CGFloat) {
        guard dimming.superview != nil else { return }
        guard let coordinator = presentedViewController.transitionCoordinator else {
            dimming.alpha = alpha
            return
        }
        coordinator.animate { [dimming] _ in dimming.alpha = alpha }
    }
}

private final class PanelAnimator: NSObject, UIViewControllerAnimatedTransitioning {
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
        let placement = (controller as? PanelController)?.placement ?? .side
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        let offscreen: CGAffineTransform = switch placement {
        case _ where reduceMotion: .identity
        case .side: CGAffineTransform(translationX: panel.frame.width + PanelController.sideInset, y: 0)
        case .center: CGAffineTransform(scaleX: 0.94, y: 0.94)
        }
        let fades = reduceMotion || placement == .center
        let hidden = {
            panel.transform = offscreen
            panel.alpha = fades ? 0 : 1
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
