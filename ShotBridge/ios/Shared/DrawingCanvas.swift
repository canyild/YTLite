import SwiftUI
import PencilKit

/// Transparent PencilKit canvas laid over the screenshot. Finger or Apple Pencil both draw.
struct DrawingCanvas: UIViewRepresentable {
    @ObservedObject var model: EditorModel
    var isActive: Bool

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.drawingPolicy = .anyInput
        canvas.isScrollEnabled = false
        canvas.contentInset = .zero
        canvas.drawing = model.drawing
        canvas.delegate = context.coordinator
        context.coordinator.last = model.drawing
        context.coordinator.revision = model.drawingRevision
        return canvas
    }

    func updateUIView(_ canvas: PKCanvasView, context: Context) {
        canvas.isUserInteractionEnabled = isActive
        let width = max(3, model.canvasSize.width / 90)
        switch model.tool {
        case .highlighter:
            canvas.tool = PKInkingTool(.marker, color: model.color.uiColor.withAlphaComponent(0.35), width: width * 4)
        default:
            canvas.tool = PKInkingTool(.pen, color: model.color.uiColor, width: width)
        }
        // Undo / clear from the model.
        if context.coordinator.revision != model.drawingRevision {
            context.coordinator.revision = model.drawingRevision
            context.coordinator.applyingModel = true
            canvas.drawing = model.drawing
            context.coordinator.last = model.drawing
            context.coordinator.applyingModel = false
        }
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        let model: EditorModel
        var last = PKDrawing()
        var applyingModel = false
        var revision = 0

        init(model: EditorModel) { self.model = model }

        func canvasViewDrawingDidChange(_ canvas: PKCanvasView) {
            guard !applyingModel else { return }
            let old = last
            let new = canvas.drawing
            last = new
            Task { @MainActor in model.drawingChanged(from: old, to: new) }
        }
    }
}
