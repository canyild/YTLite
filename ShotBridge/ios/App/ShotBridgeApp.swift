import SwiftUI

@main
struct ShotBridgeApp: App {
    @StateObject private var router = AppRouter.shared

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(router)
                .onOpenURL { url in
                    // Scanning the bridge's QR code with the Camera app opens shotbridge://pair?...
                    if let pairing = Pairing(url: url) {
                        PairingStore.shared.save(pairing)
                        router.justPaired = true
                    }
                }
        }
    }
}

/// Cross-screen navigation requests (from URL scheme, App Intents, the screenshot grid).
@MainActor
final class AppRouter: ObservableObject {
    static let shared = AppRouter()

    struct EditorItem: Identifiable {
        let id = UUID()
        let image: UIImage
    }

    @Published var editing: EditorItem?
    @Published var justPaired = false
    /// Set by the "Annotate Latest Screenshot" intent; HomeView opens the editor once it's on screen.
    @Published var openLatestRequested = false
}
