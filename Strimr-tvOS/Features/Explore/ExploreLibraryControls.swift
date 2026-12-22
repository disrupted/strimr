import SwiftUI
import UIKit

final class ExploreWatchlistControl: UIButton {
    private let viewModel: ExploreDetailViewModel

    init(viewModel: ExploreDetailViewModel) {
        self.viewModel = viewModel
        super.init(frame: .zero)
        configuration = HeroButtonStyle.roundConfiguration
        HeroButtonStyle.sizeRound(self)
        addAction(UIAction { [viewModel] _ in
            Task { await viewModel.toggleWatchlist() }
        }, for: .primaryActionTriggered)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateProperties() {
        super.updateProperties()
        isHidden = viewModel.watchlist == nil
        configuration?.image = UIImage(systemName: viewModel.watchlistActionIcon)
        accessibilityLabel = viewModel.watchlistActionTitle
        isEnabled = viewModel.isWatchlistReady
        presentErrorIfNeeded()
    }

    private func presentErrorIfNeeded() {
        guard let message = viewModel.watchlistErrorMessage, window != nil,
              let presenter = UIApplication.shared.frontController, !(presenter is UIAlertController)
        else { return }
        viewModel.watchlistErrorMessage = nil
        let alert = UIAlertController(
            title: String(localized: "explore.watchlist.error.title"),
            message: message,
            preferredStyle: .alert,
        )
        alert.addAction(UIAlertAction(title: String(localized: "common.actions.done"), style: .default))
        presenter.present(alert, animated: true)
    }
}

final class ExploreLibraryCopiesView: UIView {
    private static let rowMaxWidth: CGFloat = 900
    private static let noteFont = UIFont.systemFont(ofSize: 26)

    var onSelectCopy: ((MediaItem) -> Void)?

    private let viewModel: ExploreDetailViewModel
    private let titleLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let noteLabel = UILabel()
    private let noteIcon = UIImageView()
    private let copiesStack = UIStackView()
    private let uncheckedLabel = UILabel()
    private let uncheckedIcon = UIImageView()
    private lazy var noteRow = UIStackView(arrangedSubviews: [spinner, noteIcon, noteLabel])
    private lazy var uncheckedRow = UIStackView(arrangedSubviews: [uncheckedIcon, uncheckedLabel])
    private var shownCopies: [MediaCopy] = []

    var focusRows: [FocusRow] {
        copiesStack.arrangedSubviews.map { FocusRow($0) }
    }

    init(viewModel: ExploreDetailViewModel, onSelectCopy: ((MediaItem) -> Void)? = nil) {
        self.viewModel = viewModel
        self.onSelectCopy = onSelectCopy
        super.init(frame: .zero)
        titleLabel.text = String(localized: "explore.detail.inLibraries")
        titleLabel.font = .systemFont(ofSize: 36, weight: .semibold)
        titleLabel.textColor = UIColor(Color.textPrimary)
        titleLabel.accessibilityTraits = .header
        for label in [noteLabel, uncheckedLabel] {
            label.font = Self.noteFont
            label.textColor = UIColor(Color.textSecondary)
            label.numberOfLines = 0
        }
        for icon in [noteIcon, uncheckedIcon] {
            icon.tintColor = UIColor(Color.textSecondary)
            icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(font: Self.noteFont)
            icon.setContentHuggingPriority(.required, for: .horizontal)
        }
        uncheckedIcon.image = UIImage(systemName: "icloud.slash")
        for row in [noteRow, uncheckedRow] {
            row.spacing = 12
            row.alignment = .center
        }
        copiesStack.axis = .vertical
        copiesStack.alignment = .fill
        copiesStack.spacing = 16

        let stack = UIStackView(arrangedSubviews: [titleLabel, noteRow, copiesStack, uncheckedRow])
        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            copiesStack.widthAnchor.constraint(lessThanOrEqualToConstant: Self.rowMaxWidth),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateProperties() {
        super.updateProperties()
        let state = viewModel.libraryState
        switch state {
        case .checking:
            showNote(String(localized: "explore.detail.checking"), symbol: nil)
        case .notFound:
            showNote(String(localized: "explore.detail.notInLibrary"), symbol: "info.circle")
        case let .unchecked(count):
            showNote(String(localized: "explore.detail.uncheckedServers \(count)"), symbol: "icloud.slash")
        case .found:
            noteRow.isHidden = true
            spinner.stopAnimating()
        }
        let copies = state == .found ? viewModel.copies : []
        if copies.map(\.id) != shownCopies.map(\.id) {
            shownCopies = copies
            copiesStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
            for copy in copies {
                copiesStack.addArrangedSubview(button(for: copy))
            }
        }
        copiesStack.isHidden = copies.isEmpty
        let unchecked = viewModel.uncheckedServers
        uncheckedRow.isHidden = state != .found || unchecked == 0
        uncheckedLabel.text = String(localized: "explore.detail.uncheckedServers \(unchecked)")
    }

    private func showNote(_ text: String, symbol: String?) {
        noteRow.isHidden = false
        noteLabel.text = text
        noteIcon.image = symbol.flatMap { UIImage(systemName: $0) }
        noteIcon.isHidden = symbol == nil
        spinner.isHidden = symbol != nil
        if symbol == nil {
            spinner.startAnimating()
        } else {
            spinner.stopAnimating()
        }
    }

    private func button(for copy: MediaCopy) -> UIButton {
        var configuration = UIButton.Configuration.bordered()
        configuration.baseBackgroundColor = HeroButtonStyle.mutedFill
        configuration.cornerStyle = .large
        configuration.title = copy.media.primaryLabel
        configuration.subtitle = copy.serverName
        configuration.image = UIImage(systemName: "play.rectangle.fill")
        configuration.imagePadding = 16
        configuration.titleAlignment = .leading
        configuration.titleLineBreakMode = .byTruncatingTail
        configuration.subtitleLineBreakMode = .byTruncatingTail
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 14, leading: 20, bottom: 14, trailing: 20)
        let button = UIButton(configuration: configuration)
        button.contentHorizontalAlignment = .leading
        let media = copy.media
        button.addAction(UIAction { [weak self] _ in self?.onSelectCopy?(media) }, for: .primaryActionTriggered)
        return button
    }
}
