import Foundation
import Security

/// Shared between the app and the Share Extension.
/// Host info lives in the App Group defaults; the token lives in the shared keychain group.
enum AppGroup {
    /// Must match the App Group in project.yml / your Apple Developer account.
    static let id = Bundle.main.object(forInfoDictionaryKey: "ShotBridgeAppGroup") as? String ?? "group.com.example.shotbridge"
    static var defaults: UserDefaults { UserDefaults(suiteName: id) ?? .standard }
}

@MainActor
final class PairingStore: ObservableObject {
    static let shared = PairingStore()

    @Published private(set) var pairing: Pairing?
    @Published var lastProjectId: String? {
        didSet { AppGroup.defaults.set(lastProjectId, forKey: "lastProjectId") }
    }

    private let pairingKey = "pairing.v1"

    private init() {
        lastProjectId = AppGroup.defaults.string(forKey: "lastProjectId")
        if let data = AppGroup.defaults.data(forKey: pairingKey),
           var stored = try? JSONDecoder().decode(Pairing.self, from: data) {
            stored.token = Keychain.read() ?? stored.token
            pairing = stored.token.isEmpty ? nil : stored
        }
    }

    func save(_ new: Pairing) {
        var copy = new
        Keychain.write(new.token)
        copy.token = "" // never persist the token outside the keychain
        AppGroup.defaults.set(try? JSONEncoder().encode(copy), forKey: pairingKey)
        pairing = new
    }

    func rememberGoodHost(_ host: String) {
        guard var p = pairing, p.lastGoodHost != host else { return }
        p.lastGoodHost = host
        save(p)
    }

    func forget() {
        Keychain.delete()
        AppGroup.defaults.removeObject(forKey: pairingKey)
        pairing = nil
    }
}

enum Keychain {
    private static let service = "ShotBridge.token"
    /// Shared keychain group, from Info.plist (set in project.yml). Without it, app and extension can't share.
    private static var group: String? { Bundle.main.object(forInfoDictionaryKey: "ShotBridgeKeychainGroup") as? String }

    private static func base() -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: "bridge"]
        if let group, !group.isEmpty { q[kSecAttrAccessGroup as String] = group }
        return q
    }

    static func read() -> String? {
        var q = base()
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ token: String) {
        delete()
        var q = base()
        q[kSecValueData as String] = Data(token.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(q as CFDictionary, nil)
    }

    static func delete() {
        SecItemDelete(base() as CFDictionary)
    }
}
