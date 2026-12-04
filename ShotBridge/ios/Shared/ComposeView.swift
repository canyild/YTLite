import SwiftUI

/// Step 2: say what you want, pick the Claude Code project, send.
struct ComposeView: View {
    @ObservedObject var model: EditorModel
    @ObservedObject var pairingStore = PairingStore.shared
    var onDone: () -> Void

    @State private var projects: [BridgeProject] = []
    @State private var projectId: String?
    @State private var runNow = false
    @State private var loading = false
    @State private var sending = false
    @State private var error: String?
    @State private var sent: CaptureCreated?
    @State private var status: CaptureStatus?
    @State private var preview: UIImage?
    @FocusState private var promptFocused: Bool

    private var selected: BridgeProject? { projects.first { $0.id == projectId } }

    var body: some View {
        Form {
            if let preview {
                Section {
                    Image(uiImage: preview)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 220)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }

            Section("What should Claude do?") {
                TextField("e.g. Make the button in 1 full-width and use the brand blue", text: $model.prompt, axis: .vertical)
                    .lineLimit(3...8)
                    .focused($promptFocused)
            }

            if !model.regions.isEmpty {
                Section("Notes per area (optional)") {
                    ForEach($model.regions) { $mark in
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(mark.index)")
                                .font(.caption.weight(.heavy))
                                .foregroundStyle(.white)
                                .frame(width: 22, height: 22)
                                .background(MarkColor(hex: mark.colorHex).color, in: Circle())
                            TextField("What about this area?", text: $mark.note, axis: .vertical)
                        }
                    }
                }
            }

            Section {
                if pairingStore.pairing == nil {
                    Label("Not paired with a computer yet. Open the ShotBridge app → Settings.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                } else if loading && projects.isEmpty {
                    HStack { ProgressView(); Text("Connecting to \(pairingStore.pairing?.computerName ?? "computer")…") }
                } else if projects.isEmpty {
                    Text("No projects on the computer. Run `shotbridge add` in your project folder.").foregroundStyle(.secondary)
                    Button("Retry") { Task { await loadProjects() } }
                } else {
                    Picker("Project", selection: $projectId) {
                        ForEach(projects) { p in
                            Text(p.name).tag(Optional(p.id))
                        }
                    }
                    Toggle(isOn: $runNow) {
                        VStack(alignment: .leading) {
                            Text("Start Claude Code now")
                            Text(selected?.dispatch == true ? "Runs headless on your computer and reports back here"
                                 : "Turn on with `shotbridge add --dispatch` on the computer")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .disabled(selected?.dispatch != true)
                }
            } header: {
                Text("Send to")
            } footer: {
                if pairingStore.pairing != nil, !(runNow && selected?.dispatch == true) {
                    Text("It lands in the project's inbox. Your Claude Code session sees it on your next message, or ask it to “look at my latest screenshot”.")
                }
            }

            if let error {
                Section { Text(error).foregroundStyle(.red) }
            }

            if let sent {
                Section("Sent") {
                    Label("Delivered as \(sent.id)", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    if let note = sent.note { Text(note).font(.footnote).foregroundStyle(.secondary) }
                    statusRow
                }
            }
        }
        .navigationTitle("Send to Claude")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if sent != nil {
                    Button("Done") { onDone() }.bold()
                } else {
                    Button {
                        Task { await send() }
                    } label: {
                        if sending { ProgressView() } else { Text("Send").bold() }
                    }
                    .disabled(sending || selected == nil)
                }
            }
        }
        .task {
            preview = model.annotatedImage()
            await loadProjects()
        }
        .task(id: sent?.id) { await pollStatus() }
    }

    @ViewBuilder private var statusRow: some View {
        switch status?.status ?? sent?.status ?? "new" {
        case "working":
            HStack { ProgressView(); Text("Claude Code is working on it…") }
        case "done":
            VStack(alignment: .leading, spacing: 4) {
                Label("Claude finished", systemImage: "sparkles").foregroundStyle(.purple)
                if let s = status?.resolution?.summary, !s.isEmpty { Text(s).font(.callout) }
            }
        case "failed":
            VStack(alignment: .leading, spacing: 4) {
                Label("The run failed", systemImage: "xmark.octagon").foregroundStyle(.red)
                if let s = status?.resolution?.summary { Text(s).font(.footnote) }
            }
        case "seen":
            Label("Claude opened it", systemImage: "eye")
        default:
            Label("Waiting in the inbox", systemImage: "tray.and.arrow.down")
        }
    }

    private func loadProjects() async {
        guard let pairing = pairingStore.pairing else { return }
        loading = true
        defer { loading = false }
        do {
            let (resp, host) = try await BridgeClient(pairing: pairing).projects()
            pairingStore.rememberGoodHost(host)
            projects = resp.projects
            if projectId == nil || !projects.contains(where: { $0.id == projectId }) {
                projectId = projects.first { $0.id == pairingStore.lastProjectId }?.id ?? projects.first?.id
            }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func send() async {
        guard let pairing = pairingStore.pairing, let project = selected else { return }
        promptFocused = false
        sending = true
        error = nil
        defer { sending = false }
        let payload = model.payload(projectId: project.id, dispatch: runNow && project.dispatch)
        do {
            let (created, host) = try await BridgeClient(pairing: pairing).send(payload)
            pairingStore.rememberGoodHost(host)
            pairingStore.lastProjectId = project.id
            sent = created
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            self.error = error.localizedDescription
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }

    /// Follows the capture until Claude resolves it (or the view goes away).
    private func pollStatus() async {
        guard let sent, let pairing = pairingStore.pairing, let projectId else { return }
        let client = BridgeClient(pairing: pairing)
        for _ in 0..<600 {
            try? await Task.sleep(for: .seconds(3))
            if Task.isCancelled { return }
            if let s = try? await client.status(projectId: projectId, captureId: sent.id) {
                status = s
                if s.isFinal { return }
            }
        }
    }
}

/// The whole flow, used by both the app and the Share Extension.
struct CaptureFlowView: View {
    @StateObject private var model: EditorModel
    @State private var path: [String] = []
    var onFinish: () -> Void

    init(image: UIImage, sourceApp: String = "", onFinish: @escaping () -> Void) {
        _model = StateObject(wrappedValue: EditorModel(image: image, sourceApp: sourceApp))
        self.onFinish = onFinish
    }

    var body: some View {
        NavigationStack(path: $path) {
            AnnotationEditorView(model: model) { path.append("compose") }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button("Cancel", action: onFinish) }
                }
                .navigationDestination(for: String.self) { _ in
                    ComposeView(model: model, onDone: onFinish)
                }
        }
    }
}
