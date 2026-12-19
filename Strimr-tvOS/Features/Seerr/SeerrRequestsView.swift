import SwiftUI

@MainActor
struct SeerrRequestsView: View {
    @State var viewModel: SeerrRequestsViewModel
    let onSelectMedia: (SeerrMedia) -> Void

    var body: some View {
        ZStack {
            Color("Background").ignoresSafeArea()
            SeerrRequestsScreen(viewModel: viewModel, onSelectMedia: onSelectMedia)
        }
        .navigationTitle("seerr.requests.title")
    }
}

private struct SeerrRequestsScreen: UIViewControllerRepresentable {
    let viewModel: SeerrRequestsViewModel
    let onSelectMedia: (SeerrMedia) -> Void

    func makeUIViewController(context _: Context) -> SeerrRequestsController {
        SeerrRequestsController(viewModel: viewModel)
    }

    func updateUIViewController(_ controller: SeerrRequestsController, context _: Context) {
        controller.onSelectMedia = onSelectMedia
    }
}
