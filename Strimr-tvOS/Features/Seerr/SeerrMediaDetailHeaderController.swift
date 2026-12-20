import SwiftUI
import UIKit

struct SeerrMediaDetailHeaderModel {
    var onRequest: (SeerrMediaRequestViewModel) -> Void
    var onManageRequests: (SeerrManageRequestsViewModel) -> Void
    var onExpandSummary: (CatalogHeroTextContent) -> Void
    var onSelectCopy: (MediaItem) -> Void
}

final class SeerrMediaDetailHeaderController: UIViewController {
    private static let heroWidth: CGFloat = 0.6

    var model: SeerrMediaDetailHeaderModel? {
        didSet { setNeedsUpdateProperties() }
    }

    private let viewModel: SeerrMediaDetailViewModel
    private let explore: ExploreDetailViewModel?
    private let hero = MediaHeroTextView()
    private let requestButton = UIButton(configuration: HeroButtonStyle.play)
    private let manageButton = UIButton(configuration: HeroButtonStyle.muted(symbol: "checkmark.seal.fill"))
    private let watchlistButton: ExploreWatchlistControl?
    private let trailerButton = HeroButtonStyle.round()
    private let moreButton = HeroButtonStyle.round()
    private let statusLabel = UILabel()
    private let libraryView: ExploreLibraryCopiesView?
    private let seasonStatus = UILabel()
    private let seasonScroll = UIScrollView()
    private let seasonRow = UIStackView()
    private lazy var actionRow = UIStackView(arrangedSubviews: [
        requestButton, manageButton, watchlistButton, trailerButton, moreButton,
    ].compactMap(\.self))
    private var seasonButtons: [(number: Int, button: UIButton)] = []
    private var heroContent: CatalogHeroTextContent?
    private var focusTarget: UIView?

    init(viewModel: SeerrMediaDetailViewModel, explore: ExploreDetailViewModel?) {
        self.viewModel = viewModel
        self.explore = explore
        watchlistButton = explore.map(ExploreWatchlistControl.init)
        libraryView = explore.map { ExploreLibraryCopiesView(viewModel: $0) }
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        (focusTarget ?? firstAction).map { [$0] } ?? []
    }

    private var firstAction: UIView? {
        actionRow.arrangedSubviews.first { !$0.isHidden }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        for row in [actionRow, seasonRow] {
            row.spacing = 16
            row.alignment = .center
        }
        seasonRow.translatesAutoresizingMaskIntoConstraints = false
        seasonScroll.clipsToBounds = false
        seasonScroll.addSubview(seasonRow)
        statusLabel.numberOfLines = 0
        seasonStatus.textColor = .secondaryLabel

        let stack = UIStackView(arrangedSubviews: [
            hero, actionRow, statusLabel, libraryView, seasonStatus, seasonScroll,
        ].compactMap(\.self))
        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = DetailHeaderLayout.spacing
        stack.setCustomSpacing(DetailHeaderLayout.actionsSpacing, after: hero)
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        var constraints = [
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: view.topAnchor),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -DetailHeaderLayout.bottomSpacing),
            hero.widthAnchor.constraint(equalTo: stack.widthAnchor, multiplier: Self.heroWidth),
            requestButton.heightAnchor.constraint(equalToConstant: HeroButtonStyle.height),
            manageButton.heightAnchor.constraint(equalToConstant: HeroButtonStyle.height),
            seasonScroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
            seasonScroll.heightAnchor.constraint(equalTo: seasonRow.heightAnchor),
            seasonRow.leadingAnchor.constraint(equalTo: seasonScroll.contentLayoutGuide.leadingAnchor),
            seasonRow.trailingAnchor.constraint(equalTo: seasonScroll.contentLayoutGuide.trailingAnchor),
            seasonRow.topAnchor.constraint(equalTo: seasonScroll.contentLayoutGuide.topAnchor),
            seasonRow.bottomAnchor.constraint(equalTo: seasonScroll.contentLayoutGuide.bottomAnchor),
        ]
        if let libraryView {
            constraints.append(libraryView.widthAnchor.constraint(equalTo: stack.widthAnchor))
        }
        NSLayoutConstraint.activate(constraints)

        hero.onExpandCatalogSummary = { [weak self] in
            guard let self, let heroContent else { return }
            model?.onExpandSummary(heroContent)
        }
        libraryView?.onSelectCopy = { [weak self] media in self?.model?.onSelectCopy(media) }
        requestButton.addAction(UIAction { [weak self] _ in
            guard let self, let request = viewModel.makeRequestViewModel() else { return }
            model?.onRequest(request)
        }, for: .primaryActionTriggered)
        manageButton.addAction(UIAction { [weak self] _ in
            guard let self, let manage = viewModel.makeManageRequestsViewModel() else { return }
            model?.onManageRequests(manage)
        }, for: .primaryActionTriggered)
        trailerButton.configuration?.image = UIImage(systemName: "film")
        trailerButton.accessibilityLabel = String(localized: "seerr.detail.watchTrailer")
        trailerButton.addAction(UIAction { [weak self] _ in
            guard let url = self?.viewModel.youtubeAppTrailerURL else { return }
            UIApplication.shared.open(url)
        }, for: .primaryActionTriggered)
        moreButton.configuration?.image = UIImage(systemName: "ellipsis")
        moreButton.accessibilityLabel = String(localized: "common.actions.more")
        moreButton.showsMenuAsPrimaryAction = true
        moreButton.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] completion in
            completion(self?.moreMenuElements() ?? [])
        }])
    }

    override func updateProperties() {
        super.updateProperties()
        updateHero()
        updateActions()
        updateStatus()
        updateSeasons()
    }

    private func updateHero() {
        let media = viewModel.media
        let content = CatalogHeroTextContent(
            title: media.displayTitle,
            facts: MediaFactsFormatter.facts(for: media),
            ratings: MediaRating.ratings(from: viewModel.ratings, voteAverage: media.voteAverage),
            status: media.mediaInfo?.status.flatMap { StatusBadge(seerr: $0, isDownloading: viewModel.isDownloading) },
            summary: media.overview,
        )
        heroContent = content
        hero.show(catalog: content)
    }

    private func updateActions() {
        requestButton.isHidden = viewModel.isRequestButtonHidden || viewModel.makeRequestViewModel() == nil
        requestButton.configuration?
            .title = String(localized: String.LocalizationValue(viewModel.requestButtonTitleKey))
        requestButton.configuration?.image = UIImage(
            systemName: viewModel.pendingRequest == nil ? "paperplane.fill" : "square.and.pencil",
        )
        requestButton.configuration?.baseBackgroundColor = HeroButtonStyle.playColor(
            from: viewModel.backdropGradient.map(UIColor.init),
            isRightToLeft: view.effectiveUserInterfaceLayoutDirection == .rightToLeft,
        )

        manageButton.isHidden = !viewModel.shouldShowManageRequestsButton
        manageButton.configuration?.title = String(
            localized: "seerr.manageRequests.short \(viewModel.pendingManageRequestsCount)",
        )

        let trailerURL = viewModel.youtubeAppTrailerURL
        trailerButton.isHidden = trailerURL.map { !UIApplication.shared.canOpenURL($0) } ?? true

        moreButton.isHidden = viewModel.collectionRequestableParts.isEmpty
        moreButton.configuration?.showsActivityIndicator = viewModel.isRequestingCollection
        moreButton.isEnabled = !viewModel.isRequestingCollection
    }

    private func updateStatus() {
        if let error = viewModel.errorMessage ?? viewModel.collectionErrorMessage {
            statusLabel.attributedText = Self.notice(error, symbol: "exclamationmark.triangle.fill", color: .systemRed)
        } else if viewModel.isLoading {
            statusLabel.attributedText = Self.notice(
                String(localized: "media.detail.updating"), symbol: nil, color: .secondaryLabel,
            )
        } else {
            statusLabel.attributedText = nil
        }
        statusLabel.isHidden = statusLabel.attributedText == nil
    }

    private static func notice(_ text: String, symbol: String?, color: UIColor) -> NSAttributedString {
        let notice = NSMutableAttributedString()
        if let symbol, let image = UIImage(systemName: symbol)?.withTintColor(color, renderingMode: .alwaysOriginal) {
            notice.append(NSAttributedString(attachment: NSTextAttachment(image: image)))
            notice.append(NSAttributedString(string: "  "))
        }
        notice.append(NSAttributedString(string: text))
        notice.addAttributes(
            [.font: UIFont.systemFont(ofSize: 26), .foregroundColor: color],
            range: NSRange(location: 0, length: notice.length),
        )
        return notice
    }

    private func updateSeasons() {
        let showsSeasons = viewModel.media.mediaType == .tv
        let seasons = viewModel.seasons.compactMap { season in season.seasonNumber.map { ($0, season) } }
        if let error = viewModel.seasonsErrorMessage {
            seasonStatus.text = error
        } else if seasons.isEmpty, viewModel.isLoadingSeasons || viewModel.isLoading {
            seasonStatus.text = String(localized: "media.detail.loadingSeasons")
        } else if seasons.isEmpty {
            seasonStatus.text = String(localized: "media.detail.noSeasons")
        } else {
            seasonStatus.text = nil
        }
        seasonStatus.isHidden = !showsSeasons || seasonStatus.text == nil
        seasonScroll.isHidden = !showsSeasons || seasonStatus.text != nil

        if seasons.map(\.0) != seasonButtons.map(\.number) {
            seasonButtons.forEach { $0.button.removeFromSuperview() }
            seasonButtons = seasons.map { number, _ in
                let button = UIButton(configuration: .bordered())
                button.addAction(UIAction { [weak self] _ in
                    guard let viewModel = self?.viewModel else { return }
                    Task { await viewModel.selectSeason(number: number) }
                }, for: .primaryActionTriggered)
                seasonRow.addArrangedSubview(button)
                return (number, button)
            }
        }
        for (index, (number, season)) in seasons.enumerated() {
            var configuration = UIButton.Configuration.bordered()
            configuration.cornerStyle = .capsule
            configuration.buttonSize = .small
            configuration.title = season.displayTitle
            let isSelected = number == viewModel.selectedSeasonNumber
            if !isSelected {
                configuration.baseBackgroundColor = HeroButtonStyle.mutedFill
                configuration.baseForegroundColor = HeroButtonStyle.mutedLabel
            }
            let button = seasonButtons[index].button
            button.configuration = configuration
            button.accessibilityTraits = isSelected ? [.button, .selected] : .button
        }
    }

    private func moreMenuElements() -> [UIMenuElement] {
        let parts = viewModel.collectionRequestableParts
        guard !parts.isEmpty else { return [] }
        return [UIAction(
            title: String(localized: "seerr.collection.requestAll \(parts.count)"),
            image: UIImage(systemName: "paperplane.fill"),
            attributes: viewModel.isRequestingCollection ? .disabled : [],
        ) { [weak self] _ in
            self?.confirmCollectionRequest()
        }]
    }

    private func confirmCollectionRequest() {
        let parts = viewModel.collectionRequestableParts
        var lines = parts.map(\.displayTitle)
        if viewModel.isCollectionLimitedByQuota {
            lines.append(String(localized: "seerr.collection.quotaLimited \(viewModel.collectionQuotaRemaining)"))
        }
        let alert = UIAlertController(
            title: String(localized: "seerr.collection.requestAll.confirmTitle"),
            message: lines.joined(separator: "\n"),
            preferredStyle: .alert,
        )
        let viewModel = viewModel
        alert.addAction(UIAlertAction(title: String(localized: "seerr.request.action.submit"), style: .default) { _ in
            Task { await viewModel.requestCollection() }
        })
        alert.addAction(UIAlertAction(title: String(localized: "common.actions.cancel"), style: .cancel))
        (UIApplication.shared.frontController ?? self).present(alert, animated: true)
    }

    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        // Focus guides are ignored inside the rails' cells, so the nearest button below the summary would win.
        guard context.focusHeading == .down,
              context.previouslyFocusedView?.isDescendant(of: hero) == true,
              let next = context.nextFocusedView, next.isDescendant(of: actionRow),
              let first = firstAction, !next.isDescendant(of: first)
        else { return super.shouldUpdateFocus(in: context) }
        focusTarget = first
        DispatchQueue.main.async { [weak self] in
            self?.setNeedsFocusUpdate()
            self?.updateFocusIfNeeded()
            self?.focusTarget = nil
        }
        return false
    }
}
