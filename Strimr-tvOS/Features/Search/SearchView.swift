import SwiftUI

@MainActor
struct SearchView: View {
    @State var viewModel: SearchViewModel
    let onSelectMedia: (SearchResultSource) -> Void
    @State private var menu = MediaCardMenuController()
    @State private var request: SearchRequestToken?
    @Environment(DeepLinkRouter.self) private var deepLinkRouter: DeepLinkRouter?

    init(
        viewModel: SearchViewModel,
        onSelectMedia: @escaping (SearchResultSource) -> Void = { _ in },
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onSelectMedia = onSelectMedia
    }

    var body: some View {
        ZStack {
            Color("Background").ignoresSafeArea()
            SearchScreen(viewModel: viewModel, menu: menu, request: request, onSelect: onSelectMedia)
                .ignoresSafeArea()
        }
        .mediaCardMenuPresentation(menu)
        .onChange(of: deepLinkRouter?.searchRequest, initial: true) { _, searchRequest in
            guard let searchRequest else { return }
            deepLinkRouter?.searchRequest = nil
            request = SearchRequestToken(query: searchRequest.query)
        }
    }
}

private struct SearchScreen: UIViewControllerRepresentable {
    let viewModel: SearchViewModel
    let menu: MediaCardMenuController
    let request: SearchRequestToken?
    let onSelect: (SearchResultSource) -> Void

    func makeUIViewController(context _: Context) -> SearchController {
        SearchController(viewModel: viewModel)
    }

    func updateUIViewController(_ controller: SearchController, context: Context) {
        controller.environment = context.environment
        controller.menu = menu
        controller.onSelect = onSelect
        controller.apply(request)
    }
}
