import SwiftUI
import UIKit

enum ArtworkPickerPanel {
    static func make(viewModel: ArtworkPickerViewModel) -> PanelController {
        PanelController(content: ArtworkPickerController(viewModel: viewModel), placement: .center)
    }
}

private final class ArtworkPickerController: UIViewController, UICollectionViewDelegate, FocusRowsProviding {
    private nonisolated struct Tile: Hashable {
        let kind: EditableArtworkKind
        let id: String
    }

    private static let margin: CGFloat = 48
    private static let spacing: CGFloat = 40

    private let viewModel: ArtworkPickerViewModel
    private let titleLabel = UILabel()
    private let languagesButton = UIButton(configuration: .bordered())
    private let kindControl: UISegmentedControl
    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
    private let messageView = UIContentUnavailableView(configuration: .empty())
    private lazy var dataSource = makeDataSource()
    private var options: [Tile: ArtworkOption] = [:]
    private var applyingID: String?
    private var shownKind: EditableArtworkKind?
    private var loading: Task<Void, Never>?

    init(viewModel: ArtworkPickerViewModel) {
        self.viewModel = viewModel
        kindControl = UISegmentedControl(items: viewModel.kinds.map(\.title))
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        loading?.cancel()
    }

    var focusRows: [FocusRow] {
        [
            FocusRow(kindControl, languagesButton, entry: .selected(kindControl.selectedSegmentView)),
            .section(0, of: collectionView),
        ]
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [collectionView]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        titleLabel.text = String(localized: "media.artwork.title")
        titleLabel.font = .systemFont(ofSize: 38, weight: .bold)
        titleLabel.textColor = .label

        languagesButton.configuration?.title = String(localized: "media.artwork.allLanguages")
        languagesButton.configuration?.imagePadding = 12
        languagesButton.changesSelectionAsPrimaryAction = true
        languagesButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            viewModel.includesAllLanguages = languagesButton.isSelected
        }, for: .primaryActionTriggered)

        kindControl.selectedSegmentIndex = viewModel.kinds.firstIndex(of: viewModel.selectedKind) ?? 0
        kindControl.isHidden = viewModel.kinds.count < 2
        kindControl.addAction(UIAction { [weak self] _ in
            guard let self, viewModel.kinds.indices.contains(kindControl.selectedSegmentIndex) else { return }
            viewModel.selectedKind = viewModel.kinds[kindControl.selectedSegmentIndex]
            load()
        }, for: .valueChanged)

        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        collectionView.remembersLastFocusedIndexPath = true
        collectionView.contentInset = UIEdgeInsets(top: 40, left: 0, bottom: 48, right: 0)
        collectionView.register(ArtworkOptionCell.self, forCellWithReuseIdentifier: ArtworkOptionCell.reuseIdentifier)
        _ = dataSource

        for subview in [titleLabel, languagesButton, kindControl, collectionView, messageView] as [UIView] {
            view.addSubview(subview)
        }
        load()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let bounds = view.bounds
        let margin = Self.margin
        let titleHeight = titleLabel.font.lineHeight.rounded(.up)
        titleLabel.frame = CGRect(x: margin, y: margin, width: bounds.width - margin * 2, height: titleHeight)
        var top = titleLabel.frame.maxY + 24
        let buttonSize = languagesButton.isHidden ? .zero : languagesButton.intrinsicContentSize
        let controlSize = kindControl.isHidden ? .zero : kindControl.intrinsicContentSize
        let rowHeight = max(buttonSize.height, controlSize.height)
        if rowHeight > 0 {
            languagesButton.frame = CGRect(
                x: bounds.maxX - margin - buttonSize.width,
                y: top + (rowHeight - buttonSize.height) / 2,
                width: buttonSize.width,
                height: buttonSize.height,
            )
            kindControl.frame = CGRect(
                x: margin,
                y: top + (rowHeight - controlSize.height) / 2,
                width: min(controlSize.width, bounds.width - margin * 3 - buttonSize.width),
                height: controlSize.height,
            )
            top += rowHeight + 8
        }
        collectionView.frame = CGRect(x: 0, y: top, width: bounds.width, height: bounds.maxY - top)
        messageView.frame = collectionView.frame
    }

    private func load(force: Bool = false) {
        loading?.cancel()
        loading = Task { [viewModel] in await viewModel.load(force: force) }
    }

    override func updateProperties() {
        super.updateProperties()
        let kind = viewModel.selectedKind
        let visible = viewModel.hasLoadedOptions ? viewModel.visibleOptions : []
        var options: [Tile: ArtworkOption] = [:]
        var order: [Tile] = []
        for option in visible where options[Tile(kind: kind, id: option.id)] == nil {
            let tile = Tile(kind: kind, id: option.id)
            options[tile] = option
            order.append(tile)
        }
        let applyingID = viewModel.applyingOptionID
        let changed = order.filter { tile in
            guard let previous = self.options[tile] else { return false }
            return previous != options[tile] || (tile.id == applyingID) != (tile.id == self.applyingID)
        }
        self.options = options
        self.applyingID = applyingID
        if shownKind != kind {
            shownKind = kind
            collectionView.collectionViewLayout.invalidateLayout()
        }
        var snapshot = NSDiffableDataSourceSnapshot<Int, Tile>()
        snapshot.appendSections([0])
        snapshot.appendItems(order)
        snapshot.reconfigureItems(changed)
        dataSource.apply(snapshot, animatingDifferences: false)

        let includesAll = viewModel.includesAllLanguages
        let showsLanguages = viewModel.hasOtherLanguages || includesAll
        if languagesButton.isHidden == showsLanguages || (languagesButton.configuration?.image != nil) != includesAll {
            languagesButton.isHidden = !showsLanguages
            languagesButton.isSelected = includesAll
            languagesButton.configuration?.image = includesAll ? UIImage(systemName: "checkmark") : nil
            view.setNeedsLayout()
        }
        languagesButton.isEnabled = !viewModel.isBusy
        kindControl.isEnabled = !viewModel.isBusy

        let message = message(isEmpty: order.isEmpty)
        messageView.isHidden = message == nil
        if let message {
            messageView.configuration = message
        }

        if let failure = viewModel.failure, presentedViewController == nil {
            viewModel.failure = nil
            let alert = UIAlertController(
                title: String(localized: "media.artwork.error"),
                message: failure.message,
                preferredStyle: .alert,
            )
            alert.addAction(UIAlertAction(title: String(localized: "common.actions.done"), style: .default))
            present(alert, animated: true)
        }
    }

    private func message(isEmpty: Bool) -> UIContentUnavailableConfiguration? {
        if let error = viewModel.errorMessage {
            var configuration = UIContentUnavailableConfiguration.empty()
            configuration.image = UIImage(systemName: "exclamationmark.triangle.fill")
            configuration.text = error
            configuration.secondaryText = String(localized: "common.errors.tryAgainLater")
            var button = UIButton.Configuration.bordered()
            button.title = String(localized: "common.actions.retry")
            configuration.button = button
            configuration.buttonProperties.primaryAction = UIAction { [weak self] _ in self?.load(force: true) }
            return configuration
        }
        if !viewModel.hasLoadedOptions {
            return .loading()
        }
        guard isEmpty else { return nil }
        var configuration = UIContentUnavailableConfiguration.empty()
        configuration.image = UIImage(systemName: "photo")
        configuration.text = String(localized: "media.artwork.empty")
        return configuration
    }

    private static func minimumTileWidth(for kind: EditableArtworkKind) -> CGFloat {
        switch kind {
        case .poster: 230
        case .background, .thumb, .logo: 400
        case .banner: 680
        }
    }

    private func makeLayout() -> UICollectionViewCompositionalLayout {
        UICollectionViewCompositionalLayout { [weak self] _, environment in
            let kind = self?.viewModel.selectedKind ?? .poster
            let width = environment.container.effectiveContentSize.width - Self.margin * 2
            let spacing = Self.spacing
            let columns = max(1, Int((width + spacing) / (Self.minimumTileWidth(for: kind) + spacing)))
            let tileWidth = (width - spacing * CGFloat(columns - 1)) / CGFloat(columns)
            let height = ArtworkOptionCell.height(width: tileWidth, kind: kind)
            let item = NSCollectionLayoutItem(layoutSize: NSCollectionLayoutSize(
                widthDimension: .absolute(tileWidth), heightDimension: .absolute(height),
            ))
            let group = NSCollectionLayoutGroup.horizontal(
                layoutSize: NSCollectionLayoutSize(
                    widthDimension: .fractionalWidth(1),
                    heightDimension: .absolute(height),
                ),
                repeatingSubitem: item,
                count: columns,
            )
            group.interItemSpacing = .fixed(spacing)
            let section = NSCollectionLayoutSection(group: group)
            section.interGroupSpacing = spacing
            section.contentInsets = NSDirectionalEdgeInsets(
                top: 0,
                leading: Self.margin,
                bottom: 0,
                trailing: Self.margin,
            )
            return section
        }
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<Int, Tile> {
        UICollectionViewDiffableDataSource(collectionView: collectionView) { [
            weak self,
        ] collectionView, indexPath, tile in
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: ArtworkOptionCell.reuseIdentifier, for: indexPath,
            )
            if let cell = cell as? ArtworkOptionCell, let self, let option = options[tile] {
                cell.configure(
                    option: option,
                    kind: tile.kind,
                    isApplying: applyingID == tile.id,
                    scale: collectionView.traitCollection.displayScale,
                )
            }
            return cell
        }
    }

    func collectionView(_: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let tile = dataSource.itemIdentifier(for: indexPath), let option = options[tile], !viewModel.isBusy
        else { return }
        Task { [viewModel] in await viewModel.select(option) }
    }
}

private final class ArtworkOptionCell: UICollectionViewCell {
    static let reuseIdentifier = "ArtworkOptionCell"

    private let imageView = UIImageView()
    private let selectionBadge = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .large)
    private let caption = MediaCardCaptionView()
    private var aspectRatio: CGFloat = 2 / 3
    private var loadTask: Task<Void, Never>?
    private var loadedKey: String?

    static func height(width: CGFloat, kind: EditableArtworkKind) -> CGFloat {
        (width / kind.aspectRatio).rounded(.up) + LayoutMetrics.cardLabelSpacing + MediaCardCaptionView.Layout.media
            .height
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false
        contentView.clipsToBounds = false
        isAccessibilityElement = true
        accessibilityTraits = .button
        imageView.adjustsImageWhenAncestorFocused = true
        imageView.contentMode = .scaleAspectFill
        selectionBadge.image = UIImage(
            systemName: "checkmark.circle.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 34, weight: .semibold)
                .applying(UIImage.SymbolConfiguration(paletteColors: [.white, UIColor(Color.selectionAccent)])),
        )
        spinner.color = .white
        imageView.overlayContentView.addSubview(selectionBadge)
        imageView.overlayContentView.addSubview(spinner)
        contentView.addSubview(imageView)
        contentView.addSubview(caption)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        loadTask?.cancel()
        loadTask = nil
        loadedKey = nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = contentView.bounds.width
        let artHeight = (width / max(0.1, aspectRatio)).rounded(.up)
        imageView.frame = CGRect(x: 0, y: 0, width: width, height: artHeight)
        let badge = selectionBadge.intrinsicContentSize
        selectionBadge.frame = CGRect(x: width - badge.width - 12, y: 12, width: badge.width, height: badge.height)
        spinner.center = CGPoint(x: width / 2, y: artHeight / 2)
        let top = artHeight + LayoutMetrics.cardLabelSpacing
        caption.frame = CGRect(x: 0, y: top, width: width, height: max(0, contentView.bounds.height - top))
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        let isFocused = isFocused
        layer.zPosition = isFocused ? 1 : 0
        coordinator.addCoordinatedAnimations { [self] in
            caption.setFocused(isFocused, lift: focusedLift)
        }
    }

    private var focusedLift: CGFloat {
        let lift = (imageView.focusedFrameGuide.layoutFrame.height - imageView.bounds.height) / 2
        return lift > 0 ? lift : imageView.bounds.height * 0.06
    }

    func configure(option: ArtworkOption, kind: EditableArtworkKind, isApplying: Bool, scale: CGFloat) {
        aspectRatio = kind.aspectRatio
        setNeedsLayout()
        let provider = option.provider.map(MetadataProviderName.displayName)
        let language = option.language?.uppercased()
        caption.configure(
            layout: .media,
            title: provider ?? language ?? "",
            secondary: provider == nil ? nil : language,
            tertiary: nil,
        )
        caption.setFocused(isFocused, lift: focusedLift)
        selectionBadge.isHidden = !option.isSelected
        if isApplying {
            spinner.startAnimating()
        } else {
            spinner.stopAnimating()
        }
        accessibilityLabel = [kind.title, provider, language].compactMap(\.self).joined(separator: ", ")
        accessibilityTraits = option.isSelected ? [.button, .selected] : .button

        let width = bounds.width
        let size = CGSize(width: width, height: (width / kind.aspectRatio).rounded(.up))
        let key = "\(kind.rawValue)-\(option.previewURL.absoluteString)-\(size.width)"
        guard loadedKey != key else { return }
        loadedKey = key
        loadTask?.cancel()
        imageView.image = MediaCardCell.placeholder(size: size)
        guard let pixelSize = ArtworkPixelSize(liftedSize: size, scale: scale) else { return }
        let url = option.previewURL
        loadTask = Task { [weak self] in
            guard var image = await ArtworkResourceView.uiImage(for: .url(url), pixelSize: pixelSize),
                  !Task.isCancelled
            else { return }
            if kind == .logo {
                image = Self.fitted(image, in: size)
            }
            guard let self, loadedKey == key else { return }
            imageView.image = image
        }
    }

    /// The focus effect needs a full-size image, so a logo is drawn whole on the tile's surface instead of cropped.
    private static func fitted(_ logo: UIImage, in size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = true
        format.scale *= ArtworkPixelSize.focusScale
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            MediaCardCell.placeholder(size: size).draw(at: .zero)
            let box = CGRect(origin: .zero, size: size).insetBy(dx: size.width * 0.1, dy: size.height * 0.15)
            let scale = min(box.width / logo.size.width, box.height / logo.size.height)
            let drawn = CGSize(width: logo.size.width * scale, height: logo.size.height * scale)
            logo.draw(in: CGRect(
                x: box.midX - drawn.width / 2, y: box.midY - drawn.height / 2, width: drawn.width, height: drawn.height,
            ))
        }
    }
}
