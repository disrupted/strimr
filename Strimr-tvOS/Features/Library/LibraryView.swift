import SwiftUI

struct LibraryView: View {
    @State var viewModel: LibraryViewModel
    let onSelectLibrary: (Library) -> Void
    @State private var manageController = LibraryManageController()

    init(viewModel: LibraryViewModel, onSelectLibrary: @escaping (Library) -> Void) {
        _viewModel = State(initialValue: viewModel)
        self.onSelectLibrary = onSelectLibrary
    }

    var body: some View {
        LibrariesScreen(viewModel: viewModel, manageController: manageController, onSelect: onSelectLibrary)
            .ignoresSafeArea(edges: [.horizontal, .bottom])
            .libraryManagePresentation(manageController, actions: viewModel.manageActions(for:))
    }
}

private struct LibrariesScreen: UIViewControllerRepresentable {
    let viewModel: LibraryViewModel
    let manageController: LibraryManageController
    let onSelect: (Library) -> Void

    func makeUIViewController(context _: Context) -> LibrariesController {
        LibrariesController(viewModel: viewModel)
    }

    func updateUIViewController(_ controller: LibrariesController, context _: Context) {
        controller.manageController = manageController
        controller.onSelect = onSelect
    }
}
