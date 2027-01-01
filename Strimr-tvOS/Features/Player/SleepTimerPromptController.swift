import SwiftUI
import UIKit

/// Asks over the running picture whether someone is still watching.
final class SleepTimerPromptController: UIViewController, PlayerPromptScreen {
    let prompt = PlayerPrompt.sleepTimer

    private let chrome: PlayerChrome
    private let shade = CAGradientLayer()
    private let textView = MediaHeroTextView()
    private let continueButton = UIButton(configuration: HeroButtonStyle.play)
    private let pauseButton = UIButton(configuration: HeroButtonStyle.muted(symbol: "pause.fill"))
    private var timer: Timer?

    init(chrome: PlayerChrome) {
        self.chrome = chrome
        super.init(nibName: nil, bundle: nil)
        overrideUserInterfaceStyle = .dark
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    isolated deinit {
        timer?.invalidate()
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [continueButton]
    }

    private var sleepTimer: SleepTimer {
        chrome.session.sleepTimer
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        shade.colors = [0.9, 0.75, 0.35, 0].map { UIColor.black.withAlphaComponent($0).cgColor }
        shade.locations = [0, 0.3, 0.6, 1]
        shade.startPoint = CGPoint(x: 0.5, y: 1)
        shade.endPoint = CGPoint(x: 0.5, y: 0.1)
        view.layer.addSublayer(shade)

        PlayerPromptStyle.configure(continueButton, title: String(localized: "player.sleepTimer.prompt.continue"))
        PlayerPromptStyle.configure(pauseButton, title: String(localized: "player.sleepTimer.prompt.pause"))
        continueButton.addAction(
            UIAction { [weak self] _ in self?.sleepTimer.continueAfterPrompt() }, for: .primaryActionTriggered,
        )
        pauseButton.addAction(UIAction { [weak self] _ in self?.sleepTimer.pauseNow() }, for: .primaryActionTriggered)

        textView.keepsFocusRoom = false
        textView.widthAnchor.constraint(equalToConstant: 1200).isActive = true
        let column = PlayerPromptStyle.column(text: textView, buttons: [continueButton, pauseButton])
        column.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 80),
            column.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -80),
        ])

        updateText()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateText() }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        shade.frame = view.bounds
    }

    private func updateText() {
        guard let deadline = sleepTimer.promptDeadline else { return }
        let remaining = max(Int(deadline.timeIntervalSinceNow.rounded(.up)), 0)
        textView.show(
            eyebrow: String(localized: "player.sleepTimer.title"),
            title: String(localized: "player.sleepTimer.prompt.title"),
            facts: String(localized: "player.sleepTimer.prompt.pausingIn \(remaining)"),
            summary: nil,
        )
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }
}
