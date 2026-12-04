import Foundation
import Network

enum BridgeError: LocalizedError {
    case notPaired
    case unreachable(String)
    case unauthorized
    case server(Int, String)

    var errorDescription: String? {
        switch self {
        case .notPaired: return "Pair with your computer first (run `shotbridge serve` and scan the QR code)."
        case .unreachable(let name): return "Can't reach \(name). Is `shotbridge serve` running, and is the phone on the same network?"
        case .unauthorized: return "The computer rejected this phone. Pair again."
        case .server(let code, let msg): return "Bridge error \(code): \(msg)"
        }
    }
}

/// Talks HTTP to the bridge on the user's computer.
struct BridgeClient {
    let pairing: Pairing

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 30
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    static func baseURL(host: String, port: Int) -> URL? {
        var h = host
        if h.contains(":") { // IPv6 literal, maybe with a %zone
            h = "[" + h.replacingOccurrences(of: "%", with: "%25") + "]"
        }
        return URL(string: "http://\(h):\(port)")
    }

    // MARK: Host resolution

    /// Tries the paired addresses, then Bonjour, and returns the first that answers /v1/health.
    func reachableBase() async throws -> (URL, String) {
        for host in pairing.orderedHosts {
            if let url = Self.baseURL(host: host, port: pairing.port), await Self.ping(url) { return (url, host) }
        }
        for (host, port) in await BonjourResolver.resolveAll(timeout: 3) {
            if let url = Self.baseURL(host: host, port: port), await Self.ping(url) { return (url, host) }
        }
        throw BridgeError.unreachable(pairing.computerName)
    }

    private static func ping(_ base: URL) async -> Bool {
        var req = URLRequest(url: base.appendingPathComponent("v1/health"))
        req.timeoutInterval = 2.5
        guard let (_, resp) = try? await session.data(for: req) else { return false }
        return (resp as? HTTPURLResponse)?.statusCode == 200
    }

    // MARK: API

    private func request(_ base: URL, _ path: String, method: String = "GET", body: Data? = nil, timeout: TimeInterval = 30) async throws -> Data {
        var req = URLRequest(url: base.appendingPathComponent(path))
        req.httpMethod = method
        req.timeoutInterval = timeout
        req.setValue("Bearer \(pairing.token)", forHTTPHeaderField: "Authorization")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
        }
        let (data, resp) = try await Self.session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 { throw BridgeError.unauthorized }
        guard (200..<300).contains(code) else {
            let msg = (try? JSONDecoder().decode([String: String].self, from: data))?["error"] ?? HTTPURLResponse.localizedString(forStatusCode: code)
            throw BridgeError.server(code, msg)
        }
        return data
    }

    func projects() async throws -> (ProjectsResponse, String) {
        let (base, host) = try await reachableBase()
        let data = try await request(base, "v1/projects")
        return (try JSONDecoder().decode(ProjectsResponse.self, from: data), host)
    }

    func send(_ payload: CapturePayload) async throws -> (CaptureCreated, String) {
        let (base, host) = try await reachableBase()
        let body = try JSONEncoder().encode(payload)
        let data = try await request(base, "v1/captures", method: "POST", body: body, timeout: 120)
        return (try JSONDecoder().decode(CaptureCreated.self, from: data), host)
    }

    func status(projectId: String, captureId: String) async throws -> CaptureStatus {
        let (base, _) = try await reachableBase()
        let data = try await request(base, "v1/projects/\(projectId)/captures/\(captureId)")
        return try JSONDecoder().decode(CaptureStatus.self, from: data)
    }
}

/// Finds `_shotbridge._tcp` services on the local network and resolves them to host/port,
/// so the phone still finds the computer after its IP address changes.
enum BonjourResolver {
    static func resolveAll(timeout: TimeInterval) async -> [(String, Int)] {
        await withCheckedContinuation { cont in
            let queue = DispatchQueue(label: "shotbridge.bonjour")
            let browser = NWBrowser(for: .bonjour(type: "_shotbridge._tcp", domain: nil), using: .tcp)
            var results: [(String, Int)] = []
            var connections: [NWConnection] = []
            var finished = false

            func finish() {
                guard !finished else { return }
                finished = true
                browser.cancel()
                connections.forEach { $0.cancel() }
                cont.resume(returning: results)
            }

            browser.browseResultsChangedHandler = { found, _ in
                for result in found {
                    let conn = NWConnection(to: result.endpoint, using: .tcp)
                    connections.append(conn)
                    conn.stateUpdateHandler = { state in
                        guard case .ready = state,
                              case let .hostPort(host, port)? = conn.currentPath?.remoteEndpoint else { return }
                        let name: String
                        switch host {
                        case .ipv4(let a): name = "\(a)"
                        case .ipv6(let a): name = "\(a)"
                        case .name(let n, _): name = n
                        @unknown default: name = "\(host)"
                        }
                        results.append((name, Int(port.rawValue)))
                        conn.cancel()
                    }
                    conn.start(queue: queue)
                }
            }
            browser.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) { finish() }
        }
    }
}
