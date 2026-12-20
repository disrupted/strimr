import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

extension SettingsPages {
    static func about(_: SettingsContext) -> UIViewController {
        SettingsPageController(title: String(localized: "settings.about.title")) { _ in
            [
                SettingsSection("app", footer: String(localized: "settings.about.trademarks"), rows: [
                    .info("version", title: String(localized: "settings.about.version"), value: AppInfo.version),
                    .link("licenses", title: String(localized: "settings.licenses.title")) { licenses() },
                ]),
                SettingsSection("sourceCode", header: String(localized: "settings.about.sourceCode"), rows: [
                    .content("sourceCode") {
                        QRCodeLink(url: AppInfo.sourceCodeURL)
                    },
                ]),
            ]
        }
    }
}

/// tvOS cannot open links, so a QR code hands them over to a phone.
struct QRCodeLink: View {
    let url: URL

    var body: some View {
        HStack(spacing: 32) {
            QRCodeView(url: url)
                .frame(width: 200, height: 200)
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: displayAddress)
                    .font(.rowTitle)
                    .foregroundStyle(.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("settings.about.scanToOpen")
                    .font(.facts)
                    .foregroundStyle(.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, SettingsRow.contentInset)
    }

    private var displayAddress: String {
        let path = url.path()
        return (url.host() ?? "") + (path == "/" ? "" : path)
    }
}

private struct QRCodeView: View {
    let url: URL

    var body: some View {
        if let image {
            Image(decorative: image, scale: 1)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .padding(12)
                .background(
                    .white,
                    in: RoundedRectangle(cornerRadius: MediaArtworkMetrics.compactCornerRadius, style: .continuous),
                )
        }
    }

    private var image: CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        guard let output = filter.outputImage else { return nil }
        return CIContext().createCGImage(output, from: output.extent)
    }
}
