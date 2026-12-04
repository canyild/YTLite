import AppIntents

/// Shortcut / Siri / Back Tap / Action Button entry point:
/// take a screenshot, double-tap the back of the phone, and you're in the editor.
struct MarkUpLatestScreenshotIntent: AppIntent {
    static var title: LocalizedStringResource = "Mark Up Latest Screenshot"
    static var description = IntentDescription("Opens your newest screenshot in ShotBridge so you can mark it up and send it to Claude Code.")
    static var openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRouter.shared.openLatestRequested = true
        return .result()
    }
}

struct ShotBridgeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: MarkUpLatestScreenshotIntent(),
            phrases: ["Mark up screenshot in \(.applicationName)", "Send screenshot to Claude with \(.applicationName)"],
            shortTitle: "Mark Up Screenshot",
            systemImageName: "camera.viewfinder"
        )
    }
}
