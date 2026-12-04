import SwiftUI
import Photos
import PhotosUI

struct HomeView: View {
    @EnvironmentObject private var router: AppRouter
    @StateObject private var library = ScreenshotLibrary()
    @ObservedObject private var pairingStore = PairingStore.shared
    @Environment(\.scenePhase) private var scenePhase

    @State private var showSettings = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var loadingLatest = false

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 6)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    connectionCard
                    latestButton
                    grid
                }
                .padding()
            }
            .navigationTitle("ShotBridge")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Image(systemName: "photo.on.rectangle")
                    }
                    .accessibilityLabel("Pick any image")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
            }
            .refreshable { library.reload() }
        }
        .task { await library.requestAccessAndLoad() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { library.reload() }
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                    router.editing = .init(image: img)
                }
                pickerItem = nil
            }
        }
        .onChange(of: router.openLatestRequested, initial: true) { _, requested in
            guard requested else { return }
            router.openLatestRequested = false
            Task { await openLatest() }
        }
        .onChange(of: router.justPaired) { _, paired in
            if paired { showSettings = true }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .onDisappear { router.justPaired = false }
        }
        .fullScreenCover(item: $router.editing) { item in
            CaptureFlowView(image: item.image) { router.editing = nil }
        }
    }

    private var connectionCard: some View {
        HStack(spacing: 12) {
            Image(systemName: pairingStore.pairing == nil ? "link.badge.plus" : "desktopcomputer")
                .font(.title2)
                .foregroundStyle(pairingStore.pairing == nil ? .orange : .green)
            VStack(alignment: .leading, spacing: 2) {
                Text(pairingStore.pairing.map { "Connected to \($0.computerName)" } ?? "Not paired yet").font(.headline)
                Text(pairingStore.pairing == nil ? "Run `shotbridge serve` on your computer and scan its QR code."
                     : "Screenshots go straight to your Claude Code projects.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding()
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
        .onTapGesture { showSettings = true }
    }

    private var latestButton: some View {
        Button {
            Task { await openLatest() }
        } label: {
            HStack {
                if loadingLatest { ProgressView().tint(.white) } else { Image(systemName: "camera.viewfinder") }
                Text("Mark up latest screenshot").bold()
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
        }
        .buttonStyle(.borderedProminent)
        .disabled(loadingLatest)
    }

    @ViewBuilder private var grid: some View {
        if !library.canRead {
            VStack(alignment: .leading, spacing: 8) {
                Text("Allow photo access to see your screenshots here.").foregroundStyle(.secondary)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            }
        } else if library.assets.isEmpty {
            Text("No screenshots yet. Press side button + volume up in any app, then come back — or share the screenshot to ShotBridge straight from the preview.")
                .foregroundStyle(.secondary)
        } else {
            Text("Recent screenshots").font(.headline)
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(library.assets, id: \.localIdentifier) { asset in
                    ScreenshotThumb(asset: asset, library: library)
                        .onTapGesture {
                            Task {
                                if let img = await library.fullImage(for: asset) { router.editing = .init(image: img) }
                            }
                        }
                }
            }
        }
    }

    private func openLatest() async {
        loadingLatest = true
        defer { loadingLatest = false }
        if let img = await library.latestScreenshot() {
            router.editing = .init(image: img)
        }
    }
}

private struct ScreenshotThumb: View {
    let asset: PHAsset
    let library: ScreenshotLibrary
    @State private var image: UIImage?

    var body: some View {
        Color(.secondarySystemBackground)
            .aspectRatio(9.0 / 19.5, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .task { image = await library.thumbnail(for: asset, size: CGSize(width: 240, height: 520)) }
    }
}
