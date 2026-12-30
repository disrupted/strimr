import SwiftUI

extension EnvironmentValues {
    /// Room at the top of a page for the label tvOS draws there while the sidebar is closed.
    @Entry var sidebarLabelInset: CGFloat = 0
}

extension View {
    /// For the first page of a tab only: the pages it opens have no label.
    func clearsSidebarLabel(_ placement: TabBarPlacement) -> some View {
        environment(\.sidebarLabelInset, placement == .sidebar ? 56 : 0)
    }
}
