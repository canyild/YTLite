import SwiftUI
import WidgetKit

@MainActor
@Observable
final class LauncherStore {
    private(set) var apps: [AppEntry] = AppLibrary.load()
    /// Set when a launch fails, so the UI can say why.
    var failedApp: AppEntry?

    struct LetterSection: Identifiable {
        let id: String
        let apps: [AppEntry]
    }

    var favourites: [AppEntry] { apps.filter(\.isFavorite).alphabetical }

    var sections: [LetterSection] {
        Dictionary(grouping: apps.alphabetical, by: \.letter)
            .map { LetterSection(id: $0.key, apps: $0.value) }
            .sorted { ($0.id == "#" ? "~" : $0.id) < ($1.id == "#" ? "~" : $1.id) }
    }

    func contains(url: String) -> Bool { apps.contains { $0.url == url } }

    func add(_ app: AppEntry) {
        guard !contains(url: app.url) else { return }
        apps.append(app)
        persist()
    }

    func remove(_ app: AppEntry) {
        apps.removeAll { $0.id == app.id }
        persist()
    }

    func remove(url: String) {
        apps.removeAll { $0.url == url }
        persist()
    }

    func toggleFavourite(_ app: AppEntry) {
        guard let index = apps.firstIndex(where: { $0.id == app.id }) else { return }
        apps[index].isFavorite.toggle()
        persist()
    }

    func launch(_ app: AppEntry) {
        guard let url = app.launchURL else {
            failedApp = app
            return
        }
        UIApplication.shared.open(url) { [weak self] opened in
            if !opened { self?.failedApp = app }
        }
    }

    /// Handles cascade://launch?id=<uuid>, which is what widget rows open.
    func handle(_ url: URL) {
        guard url.host == "launch",
              let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "id" })?.value,
              let app = apps.first(where: { $0.id.uuidString == id })
        else { return }
        launch(app)
    }

    private func persist() {
        AppLibrary.save(apps)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
