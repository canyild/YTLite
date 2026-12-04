import SwiftUI

/// One launchable item: an app reached through its URL scheme, or a Shortcut.
struct AppEntry: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    /// Full launch URL, e.g. "spotify://" or "shortcuts://run-shortcut?name=…".
    var url: String
    var isFavorite = false

    var launchURL: URL? { URL(string: url) }

    /// The URL the widget uses: it bounces through Cascade, which opens the app.
    var widgetURL: URL { URL(string: "cascade://launch?id=\(id.uuidString)")! }

    /// Index letter for the A–Z rail; anything that isn't a letter goes under "#".
    var letter: String {
        guard let first = name.trimmingCharacters(in: .whitespaces).first, first.isLetter else { return "#" }
        return String(first).folding(options: .diacriticInsensitive, locale: nil).uppercased()
    }

    /// Stable colour per name (Swift's hashValue changes between launches).
    var tint: Color {
        let sum = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 360 }
        return Color(hue: Double(sum) / 360, saturation: 0.55, brightness: 0.85)
    }

    static func shortcut(named name: String) -> String {
        let encoded = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? name
        return "shortcuts://run-shortcut?name=\(encoded)"
    }

    /// Accepts "spotify", "spotify:" or "spotify://" and returns a usable URL string.
    static func normalizedScheme(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.contains(":") ? trimmed : trimmed + "://"
    }
}

extension Array where Element == AppEntry {
    var alphabetical: [AppEntry] {
        sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Favourites first, then everything else A–Z. This is the widget's order.
    var launcherOrder: [AppEntry] {
        let sorted = alphabetical
        return sorted.filter(\.isFavorite) + sorted.filter { !$0.isFavorite }
    }
}

/// Rounded letter tile. iOS gives third-party apps no access to other apps' icons.
struct MonogramTile: View {
    let app: AppEntry
    var size: CGFloat = 40

    var body: some View {
        Text(String(app.name.prefix(1)).uppercased())
            .font(.system(size: size * 0.48, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(app.tint.gradient, in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
    }
}
