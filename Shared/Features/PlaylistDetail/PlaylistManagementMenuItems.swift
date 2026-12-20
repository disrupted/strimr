import SwiftUI

/// Rename and delete, shared by the playlist page and the menus of playlist cards.
struct PlaylistManagementMenuItems: View {
    let isDisabled: Bool
    let onRename: () -> Void
    let onDelete: () -> Void

    var body: some View {
        Button("playlist.rename.menuTitle", systemImage: "pencil", action: onRename)
            .disabled(isDisabled)
        Button("playlist.delete.menuTitle", systemImage: "trash", role: .destructive, action: onDelete)
            .disabled(isDisabled)
    }
}
