import UIKit

enum FileInfoPanel {
    static func make(viewModel: MediaDetailViewModel, media: MediaItem) -> PanelController {
        PanelController(content: FileInfoController(viewModel: viewModel, media: media), placement: .center)
    }
}

private final class FileInfoController: UIViewController {
    private static let margin: CGFloat = 56
    private static let loadingHeight: CGFloat = 420

    private let viewModel: MediaDetailViewModel
    private let media: MediaItem
    private let scrollView = ReadingScrollView(step: 240)
    private let stack = UIStackView()
    private let messageView = UIContentUnavailableView(configuration: .loading())
    private var shownInfo: MediaFileInfo?
    private var activeVersion: UIView?
    private var loading: Task<Void, Never>?

    init(viewModel: MediaDetailViewModel, media: MediaItem) {
        self.viewModel = viewModel
        self.media = media
        super.init(nibName: nil, bundle: nil)
        preferredContentSize.height = Self.loadingHeight
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        loading?.cancel()
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        scrollView.isHidden ? [messageView] : [scrollView]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        stack.axis = .vertical
        stack.spacing = 48
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.isHidden = true
        scrollView.addSubview(stack)
        for subview in [scrollView, messageView] {
            subview.frame = view.bounds
            subview.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(subview)
        }
        let content = scrollView.contentLayoutGuide
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: Self.margin),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -Self.margin),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: Self.margin),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -Self.margin),
            stack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -Self.margin * 2),
        ])
        load()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard shownInfo != nil else { return }
        scrollView.layoutIfNeeded()
        preferredContentSize.height = scrollView.contentSize.height
        if let activeVersion {
            self.activeVersion = nil
            let bottom = max(0, scrollView.contentSize.height - scrollView.bounds.height)
            let y = activeVersion.convert(activeVersion.bounds, to: scrollView).minY - Self.margin
            scrollView.contentOffset.y = min(max(y, 0), bottom)
        }
    }

    private func load(force: Bool = false) {
        loading?.cancel()
        loading = Task { [viewModel, media] in await viewModel.loadFileInfo(for: media, forceReload: force) }
    }

    override func updateProperties() {
        super.updateProperties()
        let info = viewModel.isLoadingFileInfo ? nil : viewModel.fileInfo.flatMap { $0.versions.isEmpty ? nil : $0 }
        if let info, info != shownInfo {
            show(info)
        }
        shownInfo = info
        scrollView.isHidden = info == nil
        messageView.isHidden = info != nil
        if info == nil {
            messageView.configuration = message
        }
    }

    private var message: UIContentUnavailableConfiguration {
        if viewModel.isLoadingFileInfo {
            return .loading()
        }
        var configuration = UIContentUnavailableConfiguration.empty()
        configuration.image = UIImage(systemName: "doc.text.magnifyingglass")
        configuration.text = viewModel.fileInfoErrorMessage == nil
            ? String(localized: "media.fileInfo.unavailable") : String(localized: "media.fileInfo.error")
        configuration.secondaryText = viewModel.fileInfoErrorMessage
        var button = UIButton.Configuration.bordered()
        button.title = String(localized: "common.actions.retry")
        configuration.button = button
        configuration.buttonProperties.primaryAction = UIAction { [weak self] _ in self?.load(force: true) }
        return configuration
    }

    private func show(_ info: MediaFileInfo) {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let title = [media.tertiaryLabel, media.title].compactMap(\.self).joined(separator: " · ")
        let labels = MediaFileVersion.displayLabels(for: info.versions)
        let activeID = viewModel.showsVersionSelection ? viewModel.activeVersionID(for: media) : nil
        for (index, version) in info.versions.enumerated() {
            let isActive = activeID.map(version.matchesVersionID) ?? false
            let view = FileInfoVersionView(
                version: version,
                title: info.versions.count == 1 ? nil : labels[index],
                isActive: isActive,
            )
            if index == 0 {
                let heading = FileInfoStyle.label(title, font: .systemFont(ofSize: 38, weight: .bold))
                let isMissing = info.versions.count == 1 && FileInfoVersionView.isMissing(version)
                let top = UIStackView(arrangedSubviews: [
                    isMissing ? FileInfoStyle.row([heading, FileInfoStyle.missingBadge()]) : heading, view,
                ])
                top.axis = .vertical
                top.spacing = info.versions.count == 1 ? 8 : 32
                stack.addArrangedSubview(top)
            } else {
                stack.addArrangedSubview(view)
            }
            if isActive, index > 0 {
                activeVersion = view
            }
        }
        view.setNeedsLayout()
    }
}

private enum FileInfoStyle {
    static let secondary = UIColor(white: 1, alpha: 0.65)

    static func label(_ text: String, font: UIFont, color: UIColor = .white) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = font
        label.textColor = color
        label.numberOfLines = 0
        return label
    }

    static func missingBadge() -> UIView {
        let badge = StatusBadgeView(StatusBadge(
            symbol: "exclamationmark.triangle.fill",
            color: .white,
            text: String(localized: "media.versions.unavailable"),
        ))
        badge.backgroundColor = .systemRed
        badge.setContentHuggingPriority(.required, for: .horizontal)
        return badge
    }

    static func row(_ views: [UIView]) -> UIView {
        let spacer = UIView()
        spacer.setContentHuggingPriority(.fittingSizeLevel, for: .horizontal)
        let row = UIStackView(arrangedSubviews: views + [spacer])
        row.spacing = 18
        row.alignment = .center
        return row
    }
}

/// The file's path across the whole width, with its details in columns below.
private final class FileInfoVersionView: UIStackView {
    init(version: MediaFileVersion, title: String?, isActive: Bool) {
        super.init(frame: .zero)
        axis = .vertical
        spacing = 8
        if let title {
            addArrangedSubview(heading(title, isActive: isActive, isMissing: Self.isMissing(version)))
        }
        for path in version.parts.compactMap(\.path) {
            addArrangedSubview(FileInfoStyle.label(path, font: .systemFont(ofSize: 24), color: FileInfoStyle.secondary))
        }
        let columns = UIStackView(arrangedSubviews: FileInfoSection.columns(of: version).map(FileInfoColumnView.init))
        columns.alignment = .top
        columns.distribution = .fillEqually
        columns.spacing = 56
        if let last = arrangedSubviews.last {
            setCustomSpacing(36, after: last)
        }
        addArrangedSubview(columns)
    }

    @available(*, unavailable)
    required init(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    static func isMissing(_ version: MediaFileVersion) -> Bool {
        !version.isAvailable || version.parts.contains { $0.exists == false || $0.accessible == false }
    }

    private func heading(_ title: String, isActive: Bool, isMissing: Bool) -> UIView {
        let label = FileInfoStyle.label(title, font: .systemFont(ofSize: 30, weight: .semibold))
        let badges = isMissing ? [FileInfoStyle.missingBadge()] : []
        guard isActive else { return FileInfoStyle.row([label] + badges) }
        let checkmark = UIImageView(image: UIImage(
            systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 24, weight: .semibold),
        ))
        checkmark.tintColor = .white
        checkmark.setContentHuggingPriority(.required, for: .horizontal)
        label.accessibilityTraits.insert(.selected)
        return FileInfoStyle.row([checkmark, label] + badges)
    }
}

private final class FileInfoColumnView: UIStackView {
    init(sections: [FileInfoSection]) {
        super.init(frame: .zero)
        axis = .vertical
        spacing = 6
        var names: [UILabel] = []
        for section in sections {
            if let last = arrangedSubviews.last {
                setCustomSpacing(24, after: last)
            }
            let header = header(section.title)
            addArrangedSubview(header)
            setCustomSpacing(12, after: header)
            for row in section.rows {
                let name = FileInfoStyle.label(row.name, font: .systemFont(ofSize: 24), color: FileInfoStyle.secondary)
                name.numberOfLines = 1
                name.setContentHuggingPriority(.defaultHigh, for: .horizontal)
                name.setContentCompressionResistancePriority(.required, for: .horizontal)
                names.append(name)
                let value = FileInfoStyle.label(
                    row.value,
                    font: .monospacedDigitSystemFont(ofSize: 24, weight: .medium),
                )
                let line = UIStackView(arrangedSubviews: [name, value])
                line.spacing = 20
                line.alignment = .firstBaseline
                addArrangedSubview(line)
            }
        }
        for name in names.dropFirst() {
            name.widthAnchor.constraint(equalTo: names[0].widthAnchor).isActive = true
        }
    }

    @available(*, unavailable)
    required init(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func header(_ title: String) -> UIView {
        let label = FileInfoStyle.label(title, font: .systemFont(ofSize: 24, weight: .semibold))
        label.accessibilityTraits.insert(.header)
        label.setContentHuggingPriority(.required, for: .horizontal)
        let line = UIView()
        line.backgroundColor = UIColor(white: 1, alpha: 0.2)
        line.heightAnchor.constraint(equalToConstant: 1).isActive = true
        let row = UIStackView(arrangedSubviews: [label, line])
        row.spacing = 14
        row.alignment = .center
        return row
    }
}

struct FileInfoSection {
    struct Row {
        let name: String
        let value: String

        init?(_ name: String?, _ value: String?) {
            guard let name, let value, !value.isEmpty else { return nil }
            self.name = name
            self.value = value
        }
    }

    let title: String
    let rows: [Row]

    static func columns(of version: MediaFileVersion) -> [[FileInfoSection]] {
        let streams = version.parts.first?.streams ?? []
        return [
            [file(version)],
            [video(version)],
            [
                tracks(String(localized: "media.fileInfo.audio"), streams.filter { $0.kind == .audio }, audioValue),
                tracks(
                    String(localized: "media.fileInfo.subtitles"),
                    streams.filter { $0.kind == .subtitle },
                    subtitleValue,
                ),
            ],
        ].map { $0.filter { !$0.rows.isEmpty } }.filter { !$0.isEmpty }
    }

    private static func file(_ version: MediaFileVersion) -> FileInfoSection {
        FileInfoSection(title: String(localized: "media.fileInfo.file"), rows: [
            Row(String(localized: "media.fileInfo.container"), version.container?.uppercased()),
            Row(String(localized: "media.fileInfo.size"), version.totalSizeText),
            Row(String(localized: "media.fileInfo.duration"), version.durationText),
            Row(String(localized: "media.fileInfo.bitrate"), version.bitrateText),
            Row(
                String(localized: "media.fileInfo.attachments"),
                version.attachments.isEmpty ? nil : version.attachments.count.formatted(),
            ),
        ].compactMap(\.self))
    }

    private static func video(_ version: MediaFileVersion) -> FileInfoSection {
        let stream = version.primaryVideoStream
        let codec = (stream?.codec ?? version.videoCodec).map(CodecLabel.video)
        let profile = (stream?.profile ?? version.videoProfile)?.capitalized
        return FileInfoSection(title: String(localized: "media.fileInfo.video"), rows: [
            Row(String(localized: "media.fileInfo.codec"), joined([codec, profile])),
            Row(String(localized: "media.fileInfo.resolution"), stream?.resolutionText ?? version.resolutionLabel),
            Row(String(localized: "media.fileInfo.aspectRatio"), version.aspectRatio),
            Row(String(localized: "media.fileInfo.frameRate"), stream?.frameRateText ?? version.videoFrameRate),
            Row(String(localized: "media.fileInfo.dynamicRange"), stream?.dynamicRange),
            Row(String(localized: "media.fileInfo.bitDepth"), stream?.bitDepth.map { "\($0)-bit" }),
            Row(
                String(localized: "media.fileInfo.colorSpace"),
                joined([
                    stream?.colorSpace.map(CodecLabel.colorSpace),
                    stream?.colorTransfer.map(CodecLabel.colorTransfer),
                ]),
            ),
            Row(String(localized: "media.fileInfo.bitrate"), stream?.bitrateText),
        ].compactMap(\.self))
    }

    private static func tracks(
        _ title: String, _ streams: [MediaFileStream], _ value: (MediaFileStream) -> String,
    ) -> FileInfoSection {
        FileInfoSection(title: title, rows: streams.compactMap { stream in
            Row(stream.language ?? String(localized: "media.fileInfo.track"), value(stream))
        })
    }

    static func audioValue(_ stream: MediaFileStream) -> String {
        joined([
            stream.codec.map(CodecLabel.audio), stream.channelLayout ?? stream.channelsText, stream.spatialFormat,
            stream.bitrateText, stream.title,
        ])
    }

    static func subtitleValue(_ stream: MediaFileStream) -> String {
        let format = (stream.codec ?? stream.subtitleFormat).map(CodecLabel.subtitle)
        let isForced = stream.isForced == true
        let isHearingImpaired = stream.isHearingImpaired == true
        let repeatsFlag = stream.title.map { title in
            isForced && title.localizedCaseInsensitiveContains("forced")
                || isHearingImpaired && title.localizedCaseInsensitiveContains("sdh")
        } ?? false
        return joined([
            format,
            isForced ? String(localized: "media.fileInfo.forced") : nil,
            isHearingImpaired ? String(localized: "media.fileInfo.hearingImpaired") : nil,
            stream.isExternal == true ? String(localized: "media.fileInfo.external") : nil,
            repeatsFlag ? nil : stream.title,
        ])
    }

    private static func joined(_ parts: [String?]) -> String {
        parts.compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
