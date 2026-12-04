import SwiftUI

@main
struct CascadeApp: App {
    @State private var store = LauncherStore()

    var body: some Scene {
        WindowGroup {
            LauncherView()
                .environment(store)
                .preferredColorScheme(.dark)
                .onOpenURL { store.handle($0) }
        }
    }
}
