import Foundation

/// Persistence shared by the app and the widget through an App Group.
enum AppLibrary {
    static let appGroup = "group.com.example.cascade"
    private static let appsKey = "apps"
    private static let offsetKey = "widgetOffset"

    private static var defaults: UserDefaults { UserDefaults(suiteName: appGroup) ?? .standard }

    static func load() -> [AppEntry] {
        if let data = defaults.data(forKey: appsKey),
           let apps = try? JSONDecoder().decode([AppEntry].self, from: data) {
            return apps
        }
        let seeded = Catalog.starter
        save(seeded)
        return seeded
    }

    static func save(_ apps: [AppEntry]) {
        if let data = try? JSONEncoder().encode(apps) {
            defaults.set(data, forKey: appsKey)
        }
    }

    /// First row the widget shows; moved by the widget's up/down buttons.
    static var widgetOffset: Int {
        get { defaults.integer(forKey: offsetKey) }
        set { defaults.set(newValue, forKey: offsetKey) }
    }
}

/// Well-known URL schemes. Schemes are set by each app's developer and can change.
enum Catalog {
    static let favourites: Set<String> = ["Messages", "Safari", "Music", "Camera"]

    static let apple: [(String, String)] = [
        ("App Store", "itms-apps://"), ("Books", "ibooks://"), ("Calendar", "calshow://"),
        ("Camera", "camera://"), ("Clock", "clock-alarm://"), ("FaceTime", "facetime://"),
        ("Files", "shareddocuments://"), ("Find My", "findmy://"), ("Health", "x-apple-health://"),
        ("Mail", "message://"), ("Maps", "maps://"), ("Messages", "messages://"),
        ("Music", "music://"), ("Notes", "mobilenotes://"), ("Photos", "photos-redirect://"),
        ("Podcasts", "podcasts://"), ("Reminders", "x-apple-reminderkit://"),
        ("Safari", "x-web-search://"), ("Settings", "App-prefs://"), ("Shortcuts", "shortcuts://"),
        ("TV", "videos://"), ("Wallet", "shoebox://"), ("Weather", "weather://"),
    ]

    static let thirdParty: [(String, String)] = [
        ("Amazon", "com.amazon.mobile.shopping://"), ("ChatGPT", "chatgpt://"), ("Chrome", "googlechrome://"),
        ("Claude", "claude://"), ("Discord", "discord://"), ("Duolingo", "duolingo://"),
        ("Facebook", "fb://"), ("Firefox", "firefox://"), ("Gmail", "googlegmail://"),
        ("Google Maps", "comgooglemaps://"), ("Instagram", "instagram://"), ("LinkedIn", "linkedin://"),
        ("Messenger", "fb-messenger://"), ("Netflix", "nflx://"), ("Notion", "notion://"),
        ("Outlook", "ms-outlook://"), ("PayPal", "paypal://"), ("Pinterest", "pinterest://"),
        ("Proton Mail", "protonmail://"), ("Reddit", "reddit://"), ("Shazam", "shazam://"),
        ("Signal", "sgnl://"), ("Slack", "slack://"), ("Snapchat", "snapchat://"),
        ("Spotify", "spotify://"), ("Strava", "strava://"), ("Teams", "msteams://"),
        ("Telegram", "tg://"), ("Threads", "barcelona://"), ("TikTok", "snssdk1233://"),
        ("Twitch", "twitch://"), ("Uber", "uber://"), ("WhatsApp", "whatsapp://"),
        ("X", "twitter://"), ("YouTube", "youtube://"), ("Zoom", "zoomus://"),
    ]

    static var all: [AppEntry] {
        (apple + thirdParty).map { AppEntry(name: $0.0, url: $0.1) }.alphabetical
    }

    /// What a fresh install shows: Apple's apps, with a few favourites.
    static var starter: [AppEntry] {
        apple.map { AppEntry(name: $0.0, url: $0.1, isFavorite: favourites.contains($0.0)) }
    }
}
