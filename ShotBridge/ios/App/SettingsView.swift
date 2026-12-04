import SwiftUI
import VisionKit

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = PairingStore.shared

    @State private var scanning = false
    @State private var manualHost = ""
    @State private var manualPort = "7337"
    @State private var manualToken = ""
    @State private var testResult: String?
    @State private var testing = false

    var body: some View {
        NavigationStack {
            Form {
                if let p = store.pairing {
                    Section("Paired computer") {
                        LabeledContent("Name", value: p.computerName)
                        LabeledContent("Addresses", value: p.orderedHosts.joined(separator: ", "))
                        LabeledContent("Port", value: "\(p.port)")
                        Button {
                            Task { await test() }
                        } label: {
                            HStack { Text("Test connection"); if testing { Spacer(); ProgressView() } }
                        }
                        if let testResult { Text(testResult).font(.footnote) }
                        Button("Unpair", role: .destructive) { store.forget(); testResult = nil }
                    }
                }

                Section {
                    Button {
                        scanning = true
                    } label: {
                        Label("Scan QR code", systemImage: "qrcode.viewfinder")
                    }
                    .disabled(!(DataScannerViewController.isSupported && DataScannerViewController.isAvailable))
                } header: {
                    Text(store.pairing == nil ? "Pair with your computer" : "Pair again")
                } footer: {
                    Text("On your computer run `shotbridge serve`. It prints a QR code — scan it here or with the Camera app.")
                }

                Section("Or enter manually") {
                    TextField("IP address or hostname", text: $manualHost)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    TextField("Port", text: $manualPort).keyboardType(.numberPad)
                    SecureField("Token (from `shotbridge pair`)", text: $manualToken)
                    Button("Save") {
                        store.save(Pairing(hosts: [manualHost.trimmingCharacters(in: .whitespaces)], port: Int(manualPort) ?? 7337,
                                           token: manualToken.trimmingCharacters(in: .whitespaces), computerName: manualHost))
                        Task { await test() }
                    }
                    .disabled(manualHost.isEmpty || manualToken.isEmpty)
                }

                Section("Tips") {
                    Label("From any screenshot preview: Share → ShotBridge.", systemImage: "square.and.arrow.up")
                    Label("Settings → Accessibility → Touch → Back Tap → “Mark Up Latest Screenshot” to jump in with a double tap.", systemImage: "hand.tap")
                    Label("Away from home Wi-Fi? Use Tailscale and enter the computer's Tailscale address above.", systemImage: "network")
                }
                .font(.footnote)
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(isPresented: $scanning) {
                QRScannerView { text in
                    if let url = URL(string: text), let pairing = Pairing(url: url) {
                        store.save(pairing)
                        scanning = false
                        Task { await test() }
                    }
                }
                .ignoresSafeArea()
            }
        }
    }

    private func test() async {
        guard let p = store.pairing else { return }
        testing = true
        defer { testing = false }
        do {
            let (resp, host) = try await BridgeClient(pairing: p).projects()
            store.rememberGoodHost(host)
            testResult = "✅ Connected to \(resp.host) — \(resp.projects.count) project(s): \(resp.projects.map(\.name).joined(separator: ", "))"
        } catch {
            testResult = "⚠️ \(error.localizedDescription)"
        }
    }
}

/// Live camera QR scanner (VisionKit).
struct QRScannerView: UIViewControllerRepresentable {
    var onCode: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let vc = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])],
                                           qualityLevel: .balanced, isHighlightingEnabled: true)
        vc.delegate = context.coordinator
        try? vc.startScanning()
        return vc
    }

    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {}

    static func dismantleUIViewController(_ vc: DataScannerViewController, coordinator: Coordinator) {
        vc.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onCode: (String) -> Void
        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in items {
                if case .barcode(let code) = item, let value = code.payloadStringValue, value.hasPrefix("shotbridge://") {
                    onCode(value)
                    return
                }
            }
        }
    }
}
