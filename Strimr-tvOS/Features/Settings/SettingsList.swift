import SwiftUI

/// Eager, non-recycling rows give every control exactly one place in the focus tree.
/// In particular, no List cell wraps a separately focused Button or Toggle.
struct SettingsList<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                ForEach(sections: content()) { section in
                    VStack(alignment: .leading, spacing: 16) {
                        if !section.header.isEmpty {
                            section.header
                                .font(.sectionTitle)
                                .foregroundStyle(.textSecondary)
                        }
                        VStack(alignment: .leading, spacing: 20) {
                            ForEach(subviews: section.content) { row in
                                row.frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        if !section.footer.isEmpty {
                            section.footer
                                .font(.facts)
                                .foregroundStyle(.textSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(24)
        }
        .buttonStyle(.bordered)
    }
}

/// The description sits inside the control's label so it follows the focus highlight.
struct SettingsRowLabel: View {
    let title: LocalizedStringResource
    let description: LocalizedStringKey?

    init(_ title: LocalizedStringResource, description: LocalizedStringKey? = nil) {
        self.title = title
        self.description = description
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
            if let description {
                Text(description)
                    .font(.facts)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

extension View {
    /// Text field of a settings page: the system field has no visible surface on the settings background.
    func settingsFieldStyle() -> some View {
        padding(14)
            .background(
                .surfaceSubtle,
                in: RoundedRectangle(cornerRadius: MediaArtworkMetrics.compactCornerRadius, style: .continuous),
            )
    }
}
