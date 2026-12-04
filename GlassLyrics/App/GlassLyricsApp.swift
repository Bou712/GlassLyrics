import SwiftUI

@main
struct GlassLyricsApp: App {
    @StateObject private var viewModel = PlayerViewModel()

    var body: some Scene {
        WindowGroup {
            MainView()
                .environmentObject(viewModel)
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    viewModel.handleIncomingURL(url)
                }
        }
    }
}
