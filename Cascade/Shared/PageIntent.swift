import AppIntents
import WidgetKit

/// Moves the widget's visible window up or down the app list.
struct PageIntent: AppIntent {
    static var title: LocalizedStringResource = "Scroll App List"
    static var isDiscoverable: Bool = false

    @Parameter(title: "Rows")
    var delta: Int

    init() {}
    init(delta: Int) { self.delta = delta }

    func perform() async throws -> some IntentResult {
        let count = AppLibrary.load().count
        let last = max(0, count - abs(delta))
        AppLibrary.widgetOffset = min(max(AppLibrary.widgetOffset + delta, 0), last)
        return .result()
    }
}
