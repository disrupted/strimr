import SwiftUI
import UIKit

enum SubtitleAppearancePanel {
    /// Width the panel covers on the trailing side of the screen, so the sample subtitle stays beside it.
    static var coveredWidth: CGFloat {
        PanelController.sideMaxWidth + PanelController.sideInset * 2
    }

    static func make(settings: SettingsManager, availability: SubtitleAppearanceAvailability) -> PanelController {
        let controller = SubtitleAppearanceController(settings: settings, availability: availability)
        return PanelController(content: controller, placement: .side)
    }
}

/// Left and right change the focused setting in place, so the subtitles beside the panel update without a submenu.
private final class SubtitleAppearanceController: UIViewController, UICollectionViewDelegate {
    private nonisolated enum Row: Hashable {
        case fontSize
        case color
        case weight
        case background
        case edge
        case position
        case bottomMargin
        case brightness
        case reset
    }

    private struct Stepper {
        let title: String
        let value: () -> String
        let step: (_ delta: Int, _ wraps: Bool) -> Void
        let isEnabled: Bool
    }

    private let settings: SettingsManager
    private let availability: SubtitleAppearanceAvailability
    private let collectionView = PanelList.makeCollectionView(footers: true)
    private lazy var dataSource = makeDataSource()
    private var steppers: [Row: Stepper] = [:]

    init(settings: SettingsManager, availability: SubtitleAppearanceAvailability) {
        self.settings = settings
        self.availability = availability
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [collectionView]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.delegate = self
        collectionView.remembersLastFocusedIndexPath = false
        PanelList.install(collectionView, in: self)
    }

    override func updateProperties() {
        super.updateProperties()
        let viewModel = SettingsViewModel(settingsManager: settings)
        let styling = availability.allowsTextStyling
        var steppers: [Row: Stepper] = [
            .fontSize: Self.stepper(
                "settings.playback.subtitleFontSize",
                viewModel.subtitleFontSizeBinding,
                viewModel.subtitleFontSizeOptions,
                isEnabled: styling,
            ) { String(localized: "settings.playback.fontSize \($0)") },
            .color: Self.stepper(
                "settings.playback.subtitles.color",
                viewModel.subtitleTextColorBinding,
                viewModel.subtitleTextColorOptions,
                isEnabled: styling,
            ) { String(localized: $0.localizedName) },
            .weight: Self.stepper(
                "settings.playback.subtitles.weight",
                viewModel.subtitleFontWeightBinding,
                viewModel.subtitleFontWeightOptions,
                isEnabled: styling,
            ) { String(localized: $0.localizedName) },
            .background: Self.stepper(
                "settings.playback.subtitles.background",
                viewModel.subtitleBackgroundStrengthBinding,
                viewModel.subtitleBackgroundStrengthOptions,
                isEnabled: styling,
            ) { String(localized: $0.localizedName) },
            .edge: Self.stepper(
                "settings.playback.subtitles.edge",
                viewModel.subtitleEdgeStyleBinding,
                viewModel.subtitleEdgeStyleOptions,
                isEnabled: styling,
            ) { String(localized: $0.localizedName) },
            .position: Self.stepper(
                "settings.playback.subtitles.position",
                viewModel.subtitleVerticalPositionBinding,
                viewModel.subtitleVerticalPositionOptions,
                isEnabled: styling,
            ) { String(localized: $0.localizedName) },
            .brightness: Self.stepper(
                "settings.playback.subtitles.brightness",
                viewModel.subtitleBrightnessBinding,
                viewModel.subtitleBrightnessOptions,
            ) { String(localized: $0.localizedName) },
        ]
        var rows: [Row] = [.fontSize, .color, .weight, .background, .edge, .position]
        if viewModel.showsSubtitleBottomMargin {
            steppers[.bottomMargin] = Self.stepper(
                "settings.playback.subtitles.bottomMargin",
                viewModel.subtitleBottomMarginBinding,
                viewModel.subtitleBottomMarginOptions,
            ) { String(localized: $0.localizedName) }
            rows.append(.bottomMargin)
        }
        rows += [.brightness, .reset]
        self.steppers = steppers

        var snapshot = NSDiffableDataSourceSnapshot<Int, Row>()
        snapshot.appendSections([0])
        snapshot.appendItems(rows)
        snapshot.reconfigureItems(rows.filter { dataSource.indexPath(for: $0) != nil })
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    private static func stepper<Value: Hashable>(
        _ title: String.LocalizationValue,
        _ selection: Binding<Value>,
        _ options: [Value],
        isEnabled: Bool = true,
        text: @escaping (Value) -> String,
    ) -> Stepper {
        Stepper(
            title: String(localized: title),
            value: { text(selection.wrappedValue) },
            step: { delta, wraps in
                guard let index = options.firstIndex(of: selection.wrappedValue) else { return }
                let next = index + delta
                if options.indices.contains(next) {
                    selection.wrappedValue = options[next]
                } else if wraps, let first = options.first {
                    selection.wrappedValue = first
                }
            },
            isEnabled: isEnabled,
        )
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<Int, Row> {
        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, Row> { [weak self] cell, _, row in
            guard let self else { return }
            guard let stepper = steppers[row] else {
                var configuration = UIListContentConfiguration.cell()
                configuration.image = UIImage(systemName: "arrow.counterclockwise")
                configuration.text = String(localized: "settings.playback.subtitles.reset")
                cell.contentConfiguration = configuration
                cell.configurationUpdateHandler = nil
                return
            }
            cell.configurationUpdateHandler = { cell, state in
                var configuration = UIListContentConfiguration.valueCell().updated(for: state)
                configuration.text = stepper.title
                configuration.secondaryText = stepper.value()
                if state.isFocused, stepper.isEnabled {
                    configuration.secondaryAttributedText = Self.adjustable(
                        stepper.value(),
                        font: configuration.secondaryTextProperties.font,
                    )
                }
                if !stepper.isEnabled {
                    configuration.textProperties.color = .tertiaryLabel
                    configuration.secondaryTextProperties.color = .tertiaryLabel
                }
                cell.contentConfiguration = configuration
            }
            cell.accessibilityTraits.insert(.adjustable)
        }
        let header = PanelList.header { _ in String(localized: "player.settings.subtitles.appearance") }
        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter,
        ) { [availability] footer, _, _ in
            var content = UIListContentConfiguration.groupedFooter()
            content.text = availability
                .allowsTextStyling ? nil : String(localized: "settings.playback.subtitles.footer")
            footer.contentConfiguration = content
        }
        let dataSource = UICollectionViewDiffableDataSource<Int, Row>(collectionView: collectionView) {
            collectionView, indexPath, row in
            collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: row)
        }
        dataSource.supplementaryViewProvider = { collectionView, kind, indexPath in
            kind == UICollectionView.elementKindSectionFooter
                ? collectionView.dequeueConfiguredReusableSupplementary(using: footer, for: indexPath)
                : collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
        return dataSource
    }

    /// The value between arrows, as left and right change it.
    private static func adjustable(_ value: String, font: UIFont) -> NSAttributedString {
        let symbol = UIImage.SymbolConfiguration(font: font, scale: .small)
        func arrow(_ name: String) -> NSAttributedString {
            NSAttributedString(attachment: NSTextAttachment(
                image: UIImage(systemName: name, withConfiguration: symbol)?
                    .withRenderingMode(.alwaysTemplate) ?? UIImage(),
            ))
        }
        let text = NSMutableAttributedString(attributedString: arrow("chevron.left"))
        text.append(NSAttributedString(string: "  \(value)  "))
        text.append(arrow("chevron.right"))
        return text
    }

    func collectionView(_: UICollectionView, canFocusItemAt indexPath: IndexPath) -> Bool {
        guard let row = dataSource.itemIdentifier(for: indexPath) else { return false }
        return steppers[row]?.isEnabled ?? true
    }

    func indexPathForPreferredFocusedView(in _: UICollectionView) -> IndexPath? {
        let first: Row = availability.allowsTextStyling ? .fontSize : .brightness
        return dataSource.indexPath(for: first)
    }

    func collectionView(_: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let row = dataSource.itemIdentifier(for: indexPath) else { return }
        if let stepper = steppers[row] {
            stepper.step(1, true)
        } else {
            SettingsViewModel(settingsManager: settings).resetSubtitleAppearance()
        }
    }

    private var focusedStepper: Stepper? {
        guard let cell = UIFocusSystem.focusSystem(for: self)?.focusedItem as? UICollectionViewCell,
              let indexPath = collectionView.indexPath(for: cell),
              let row = dataSource.itemIdentifier(for: indexPath)
        else { return nil }
        return steppers[row]
    }

    private static func delta(of presses: Set<UIPress>) -> Int? {
        switch presses.first?.type {
        case .leftArrow: -1
        case .rightArrow: 1
        default: nil
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard let delta = Self.delta(of: presses), let stepper = focusedStepper else {
            super.pressesBegan(presses, with: event)
            return
        }
        stepper.step(delta, false)
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard Self.delta(of: presses) != nil, focusedStepper != nil else {
            super.pressesEnded(presses, with: event)
            return
        }
    }
}
