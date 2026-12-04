import SwiftUI
import PencilKit

enum EditorTool: String, CaseIterable, Identifiable {
    case region, pen, highlighter
    var id: String { rawValue }
    var label: String {
        switch self {
        case .region: return "Mark area"
        case .pen: return "Draw"
        case .highlighter: return "Highlight"
        }
    }
    var symbol: String {
        switch self {
        case .region: return "rectangle.dashed"
        case .pen: return "pencil.tip"
        case .highlighter: return "highlighter"
        }
    }
}

struct MarkColor: Identifiable, Hashable {
    let hex: String
    var id: String { hex }
    var color: Color { Color(uiColor: uiColor) }
    var uiColor: UIColor {
        let v = Int(hex.dropFirst(), radix: 16) ?? 0xFF3B30
        return UIColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
    static let palette = ["#FF3B30", "#FF9500", "#FFCC00", "#34C759", "#0A84FF", "#BF5AF2", "#FFFFFF", "#000000"].map { MarkColor(hex: $0) }
}

@MainActor
final class EditorModel: ObservableObject {
    let image: UIImage
    let sourceApp: String

    @Published var tool: EditorTool = .region
    @Published var color: MarkColor = MarkColor.palette[0]
    @Published var regions: [RegionMark] = []
    @Published var selectedRegion: RegionMark.ID?
    @Published var drawing = PKDrawing()
    /// Bumped whenever the model replaces the drawing (undo, clear), so the canvas reloads it.
    @Published private(set) var drawingRevision = 0
    /// The on-screen size the image (and the PencilKit canvas) is laid out at.
    @Published var canvasSize: CGSize = .zero
    @Published var prompt = ""

    /// Undo history across both regions and strokes, newest last.
    private enum Step { case region(UUID), drawing(PKDrawing) }
    private var history: [Step] = []

    init(image: UIImage, sourceApp: String = "") {
        self.image = image.normalizedUp()
        self.sourceApp = sourceApp
    }

    var pixelSize: CGSize {
        if let cg = image.cgImage { return CGSize(width: cg.width, height: cg.height) }
        return CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
    }

    var hasDrawing: Bool { !drawing.strokes.isEmpty }
    var isEmpty: Bool { regions.isEmpty && !hasDrawing }

    func addRegion(_ rect: CGRect) {
        let mark = RegionMark(index: (regions.map(\.index).max() ?? 0) + 1, rect: rect, colorHex: color.hex)
        regions.append(mark)
        history.append(.region(mark.id))
        selectedRegion = mark.id
    }

    func deleteRegion(_ id: RegionMark.ID) {
        regions.removeAll { $0.id == id }
        renumber()
        if selectedRegion == id { selectedRegion = nil }
    }

    /// Called by the canvas whenever a stroke finishes.
    func drawingChanged(from old: PKDrawing, to new: PKDrawing) {
        history.append(.drawing(old))
        drawing = new
    }

    var canUndo: Bool { !history.isEmpty }

    func undo() {
        guard let last = history.popLast() else { return }
        switch last {
        case .region(let id):
            regions.removeAll { $0.id == id }
            renumber()
        case .drawing(let previous):
            drawing = previous
            drawingRevision += 1
        }
    }

    func clearAll() {
        regions.removeAll()
        drawing = PKDrawing()
        drawingRevision += 1
        history.removeAll()
        selectedRegion = nil
    }

    private func renumber() {
        for i in regions.indices { regions[i].index = i + 1 }
    }

    // MARK: Output

    func annotatedImage() -> UIImage {
        AnnotationRenderer.render(image: image, pixelSize: pixelSize, regions: regions, drawing: drawing, canvasSize: canvasSize)
    }

    func payload(projectId: String, dispatch: Bool) -> CapturePayload {
        let annotated = annotatedImage().pngData() ?? Data()
        let original = image.pngData()
        let marks = regions.map {
            CapturePayload.Annotation(index: $0.index, kind: "region",
                                      rect: .init(x: $0.rect.minX, y: $0.rect.minY, w: $0.rect.width, h: $0.rect.height),
                                      note: $0.note, color: $0.colorHex)
        }
        let px = pixelSize
        return CapturePayload(
            projectId: projectId,
            prompt: prompt.trimmingCharacters(in: .whitespacesAndNewlines),
            title: "",
            dispatch: dispatch,
            image: .init(annotated: annotated, original: original, width: Int(px.width), height: Int(px.height),
                         scale: Double(UIScreen.main.scale)),
            annotations: marks,
            hasDrawing: hasDrawing,
            device: .init(model: UIDevice.current.model, system: "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)", app: sourceApp)
        )
    }
}

extension UIImage {
    /// Redraws the image so its pixel data is upright (orientation .up) at its native pixel size.
    func normalizedUp() -> UIImage {
        guard imageOrientation != .up else { return self }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in draw(in: CGRect(origin: .zero, size: size)) }
    }
}
