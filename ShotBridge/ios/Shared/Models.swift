import Foundation
import CoreGraphics

/// A numbered box the user drew on the screenshot. `rect` is normalized (0...1) to the image.
struct RegionMark: Identifiable, Equatable {
    let id = UUID()
    var index: Int
    var rect: CGRect
    var note: String = ""
    var colorHex: String
}

/// How the phone reaches the computer. Comes from the QR code `shotbridge://pair?h=..&p=..&t=..&n=..`.
struct Pairing: Codable, Equatable {
    var hosts: [String]
    var port: Int
    var token: String
    var computerName: String
    /// The host that answered last time; tried first.
    var lastGoodHost: String?

    init(hosts: [String], port: Int, token: String, computerName: String) {
        self.hosts = hosts
        self.port = port
        self.token = token
        self.computerName = computerName
    }

    init?(url: URL) {
        guard url.scheme == "shotbridge", url.host == "pair",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard let h = value("h"), let t = value("t"), !t.isEmpty else { return nil }
        let hosts = h.split(separator: ",").map(String.init).filter { !$0.isEmpty }
        guard !hosts.isEmpty else { return nil }
        self.init(hosts: hosts, port: Int(value("p") ?? "") ?? 7337, token: t, computerName: value("n") ?? "Computer")
    }

    var orderedHosts: [String] {
        guard let good = lastGoodHost else { return hosts }
        return [good] + hosts.filter { $0 != good }
    }
}

struct BridgeProject: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let dispatch: Bool
    let pending: Int
}

struct ProjectsResponse: Codable {
    let host: String
    let projects: [BridgeProject]
}

// MARK: - Upload payload (mirrors bridge/src/store.js)

struct CapturePayload: Encodable {
    struct Image: Encodable {
        let annotated: Data   // JSONEncoder writes Data as base64
        let original: Data?
        let width: Int
        let height: Int
        let scale: Double
    }
    struct Rect: Encodable { let x, y, w, h: Double }
    struct Annotation: Encodable {
        let index: Int
        let kind: String
        let rect: Rect
        let note: String
        let color: String
    }
    struct Device: Encodable {
        let model: String
        let system: String
        let app: String
    }

    let projectId: String
    let prompt: String
    let title: String
    let dispatch: Bool
    let image: Image
    let annotations: [Annotation]
    let hasDrawing: Bool
    let device: Device
}

struct CaptureCreated: Decodable {
    let id: String
    let status: String
    let dispatched: Bool
    let note: String?
}

struct CaptureStatus: Decodable, Equatable {
    struct Resolution: Decodable, Equatable {
        let summary: String
        let at: String
        let by: String?
    }
    let id: String
    let status: String
    let resolution: Resolution?

    var isFinal: Bool { status == "done" || status == "failed" }
}
