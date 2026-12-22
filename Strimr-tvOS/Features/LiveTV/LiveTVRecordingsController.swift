import SwiftUI
import UIKit

final class LiveTVRecordingsController: UIViewController, LiveTVSectionController, FocusRowsProviding {
    var environment = EnvironmentValues() {
        didSet { setNeedsUpdateProperties() }
    }

    private let store: LiveTVStore
    private let actions: LiveTVScreenActions
    private let rails = LiveTVRailsController()

    init(store: LiveTVStore, actions: LiveTVScreenActions) {
        self.store = store
        self.actions = actions
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    var focusRows: [FocusRow] {
        rails.focusRows
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [rails]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(rails)
        rails.view.frame = view.bounds
        rails.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(rails.view)
        rails.didMove(toParent: self)
    }

    private var canManage: Bool {
        store.dvr?.canManageRecordings == true
    }

    override func updateProperties() {
        super.updateProperties()
        rails.services = environment[MediaServices.self]
        rails.posterScale = environment[SettingsManager.self]?.interface.posterSize.scale ?? 1
        let inProgress = store.upcomingRecordings.filter { $0.status == .recording }
        let upcoming = store.upcomingRecordings
            .filter { $0.status != .recording }
            .sorted { ($0.startDate ?? .distantFuture) < ($1.startDate ?? .distantFuture) }
        var content: [LiveTVRail] = []
        if store.dvr?.canManageRecordings == false {
            content.append(LiveTVRail(id: "permission", kind: .message, items: [LiveTVRailItem(
                id: "permission",
                content: .init(
                    title: String(localized: "livetv.dvr.permissionDenied"),
                    accessibilityLabel: String(localized: "livetv.dvr.permissionDenied"),
                ),
            )]))
        }
        content.append(rail("inProgress", title: "livetv.dvr.inProgress", recordings: inProgress))
        content.append(rail("scheduled", title: "livetv.dvr.scheduled", recordings: upcoming))
        content.append(rail("completed", title: "livetv.dvr.completed", recordings: store.completedRecordings))
        content.append(LiveTVRail(
            id: "rules",
            title: String(localized: "livetv.dvr.rules"),
            kind: .rows,
            items: store.recordingRules.map(item(for:)),
        ))
        rails.update(content)

        let isEmpty = inProgress.isEmpty && upcoming.isEmpty && store.completedRecordings.isEmpty
            && store.recordingRules.isEmpty
        if isEmpty {
            var configuration = UIContentUnavailableConfiguration.empty()
            configuration.image = UIImage(systemName: "record.circle")
            configuration.text = String(localized: "livetv.empty.recordings")
            contentUnavailableConfiguration = configuration
        } else {
            contentUnavailableConfiguration = nil
        }
    }

    private func rail(_ id: String, title: String.LocalizationValue, recordings: [DVRRecording]) -> LiveTVRail {
        LiveTVRail(id: id, title: String(localized: title), items: recordings.map { recording in
            LiveTVRailItem(
                id: recording.id,
                content: LiveTVCardCell.Content(recording: recording, program: program(for: recording)),
                onSelect: { [weak self] in self?.open(recording) },
                menu: { [weak self] in self?.menu(for: recording) ?? [] },
            )
        })
    }

    private func item(for rule: DVRRecordingRule) -> LiveTVRailItem {
        let subtitle = [String(localized: rule.modeTitle), rule.targetLibraryTitle].compactMap(\.self)
            .joined(separator: " · ")
        return LiveTVRailItem(
            id: rule.id,
            content: .init(
                title: rule.title,
                subtitle: subtitle,
                accessibilityLabel: [rule.title, subtitle].joined(separator: ", "),
            ),
            onSelect: { [weak self] in self?.edit(rule) },
            menu: { [weak self] in self?.menu(for: rule) ?? [] },
        )
    }

    private func program(for recording: DVRRecording) -> LiveTVProgram? {
        recording.programID.flatMap { id in store.programs.first { $0.id == id } }
    }

    private func menu(for recording: DVRRecording) -> [UIMenuElement] {
        var elements: [UIMenuElement] = []
        if canManage, recording.status != .completed {
            elements.append(UIAction(
                title: String(localized: "livetv.recording.cancel"),
                image: UIImage(systemName: "xmark.circle"),
                attributes: .destructive,
            ) { [weak self] _ in self?.confirmCancellation(of: recording) })
        }
        if recording.status == .completed, store.dvr?.canDeleteRecordings == true {
            elements.append(UIAction(
                title: String(localized: "common.delete"),
                image: UIImage(systemName: "trash"),
                attributes: .destructive,
            ) { [weak self] _ in self?.confirmDeletion(of: recording) })
        }
        return elements
    }

    private func menu(for rule: DVRRecordingRule) -> [UIMenuElement] {
        var elements: [UIMenuElement] = [UIAction(
            title: String(localized: "livetv.dvr.editRule"),
            image: UIImage(systemName: "slider.horizontal.3"),
        ) { [weak self] _ in self?.edit(rule) }]
        if let libraryID = rule.targetLibraryID {
            elements.append(UIAction(
                title: String(localized: "livetv.dvr.openLibrary"),
                image: UIImage(systemName: "rectangle.stack"),
            ) { [actions] _ in actions.openLibrary(libraryID) })
        }
        if canManage {
            elements.append(UIAction(
                title: String(localized: "common.delete"),
                image: UIImage(systemName: "trash"),
                attributes: .destructive,
            ) { [weak self] _ in self?.confirmDeletion(of: rule) })
        }
        return elements
    }

    // MARK: Actions

    private var presenter: UIViewController {
        UIApplication.shared.frontController ?? self
    }

    private func open(_ recording: DVRRecording) {
        if let media = recording.playableMedia {
            actions.playRecording(media)
        } else if let program = program(for: recording) {
            actions.showDetails(program)
        } else if canManage, recording.status != .completed {
            confirmCancellation(of: recording)
        }
    }

    private func edit(_ rule: DVRRecordingRule) {
        let store = store
        let actions = actions
        presenter.present(DVROptionsPanel.make(rule: rule, store: store, onOpenLibrary: { libraryID in
            actions.openLibrary(libraryID)
        }), animated: true)
    }

    private func confirmCancellation(of recording: DVRRecording) {
        confirm(
            title: "livetv.recording.cancel.confirm",
            message: recording.title,
            action: "livetv.recording.cancel",
        ) { [store] in try await store.cancelRecording(id: recording.id) }
    }

    private func confirmDeletion(of recording: DVRRecording) {
        confirm(title: "livetv.recording.delete.confirm", message: recording.title, action: "common.delete") {
            [store] in
            guard let dvr = store.dvr else { return }
            try await dvr.deleteCompleted(recordingID: recording.id)
            await store.refreshDVR()
        }
    }

    private func confirmDeletion(of rule: DVRRecordingRule) {
        confirm(title: "livetv.recording.stopSeries.confirm", message: rule.title, action: "common.delete") {
            [store] in try await store.deleteRule(id: rule.id)
        }
    }

    private func confirm(
        title: String.LocalizationValue,
        message: String,
        action: String.LocalizationValue,
        perform: @escaping () async throws -> Void,
    ) {
        let alert = UIAlertController(title: String(localized: title), message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: action), style: .destructive) { [weak self] _ in
            Task {
                do {
                    try await perform()
                } catch {
                    guard !Task.isCancelled, !error.isCancellation else { return }
                    LiveTVErrorReporting.capture(error)
                    self?.showError(error.localizedDescription)
                }
            }
        })
        alert.addAction(UIAlertAction(title: String(localized: "common.cancel"), style: .cancel))
        presenter.present(alert, animated: true)
    }

    private func showError(_ message: String) {
        let alert = UIAlertController(
            title: String(localized: "livetv.recording.status.error"), message: message, preferredStyle: .alert,
        )
        alert.addAction(UIAlertAction(title: String(localized: "common.done"), style: .default))
        presenter.present(alert, animated: true)
    }
}
