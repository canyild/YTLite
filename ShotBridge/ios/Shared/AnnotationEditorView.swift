import SwiftUI

/// Step 1: mark areas and draw on the screenshot.
struct AnnotationEditorView: View {
    @ObservedObject var model: EditorModel
    var onNext: () -> Void

    @State private var draft: CGRect?

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                let fitted = fittedSize(image: model.image.size, in: geo.size)
                ZStack {
                    Image(uiImage: model.image)
                        .resizable()
                        .frame(width: fitted.width, height: fitted.height)

                    RegionsOverlay(model: model, draft: draft, size: fitted)
                        .frame(width: fitted.width, height: fitted.height)
                        .contentShape(Rectangle())
                        .gesture(regionGesture(size: fitted), including: model.tool == .region ? .all : .subviews)

                    DrawingCanvas(model: model, isActive: model.tool != .region)
                        .frame(width: fitted.width, height: fitted.height)
                        .allowsHitTesting(model.tool != .region)
                }
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
                .frame(width: geo.size.width, height: geo.size.height)
                .onAppear { model.canvasSize = fitted }
                .onChange(of: geo.size) { _, _ in model.canvasSize = fittedSize(image: model.image.size, in: geo.size) }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)

            toolbar
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Mark up")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Next") { onNext() }.bold()
            }
        }
    }

    private var toolbar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                ForEach(EditorTool.allCases) { tool in
                    Button {
                        model.tool = tool
                    } label: {
                        Label(tool.label, systemImage: tool.symbol)
                            .labelStyle(.iconOnly)
                            .font(.title3)
                            .frame(width: 46, height: 40)
                            .background(model.tool == tool ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .accessibilityLabel(tool.label)
                }
                Spacer()
                if let sel = model.selectedRegion {
                    Button(role: .destructive) { model.deleteRegion(sel) } label: {
                        Image(systemName: "trash").font(.title3).frame(width: 40, height: 40)
                    }
                    .accessibilityLabel("Delete selected area")
                }
                Button { model.undo() } label: {
                    Image(systemName: "arrow.uturn.backward").font(.title3).frame(width: 40, height: 40)
                }
                .disabled(!model.canUndo)
                .accessibilityLabel("Undo")
                Menu {
                    Button("Clear all marks", role: .destructive) { model.clearAll() }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title3).frame(width: 40, height: 40)
                }
            }
            HStack(spacing: 12) {
                ForEach(MarkColor.palette) { c in
                    Circle()
                        .fill(c.color)
                        .overlay(Circle().stroke(Color.primary.opacity(0.25), lineWidth: 1))
                        .overlay(Circle().stroke(Color.accentColor, lineWidth: model.color == c ? 3 : 0).padding(-4))
                        .frame(width: 26, height: 26)
                        .onTapGesture { model.color = c }
                        .accessibilityLabel("Color \(c.hex)")
                }
            }
            Text(hint).font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var hint: String {
        switch model.tool {
        case .region: return model.regions.isEmpty ? "Drag over the part of the screen you mean" : "\(model.regions.count) area(s) marked · tap one to select it"
        case .pen: return "Circle things, draw arrows, sketch what you want"
        case .highlighter: return "Highlight text or elements"
        }
    }

    private func regionGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .local)
            .onChanged { v in
                draft = normalized(CGRect(p1: v.startLocation, p2: v.location), in: size)
            }
            .onEnded { v in
                let rect = normalized(CGRect(p1: v.startLocation, p2: v.location), in: size)
                draft = nil
                if rect.width > 0.03 && rect.height > 0.015 { model.addRegion(rect) }
            }
    }

    private func normalized(_ r: CGRect, in size: CGSize) -> CGRect {
        guard size.width > 0, size.height > 0 else { return .zero }
        let clipped = r.intersection(CGRect(origin: .zero, size: size))
        if clipped.isNull { return .zero }
        return CGRect(x: clipped.minX / size.width, y: clipped.minY / size.height,
                      width: clipped.width / size.width, height: clipped.height / size.height)
    }
}

func fittedSize(image: CGSize, in box: CGSize) -> CGSize {
    guard image.width > 0, image.height > 0, box.width > 0, box.height > 0 else { return .zero }
    let s = min(box.width / image.width, box.height / image.height)
    return CGSize(width: floor(image.width * s), height: floor(image.height * s))
}

extension CGRect {
    init(p1: CGPoint, p2: CGPoint) {
        self.init(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p1.x - p2.x), height: abs(p1.y - p2.y))
    }
}

/// Live, on-screen version of what AnnotationRenderer burns into the image.
private struct RegionsOverlay: View {
    @ObservedObject var model: EditorModel
    var draft: CGRect?
    var size: CGSize

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(model.regions) { mark in
                let r = denormalize(mark.rect)
                let c = MarkColor(hex: mark.colorHex).color
                let selected = model.selectedRegion == mark.id
                RoundedRectangle(cornerRadius: 4)
                    .fill(c.opacity(selected ? 0.22 : 0.12))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(c, style: StrokeStyle(lineWidth: selected ? 3 : 2, dash: selected ? [6, 3] : [])))
                    .frame(width: r.width, height: r.height)
                    .offset(x: r.minX, y: r.minY)
                    .onTapGesture { model.selectedRegion = selected ? nil : mark.id }
                Text("\(mark.index)")
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(mark.colorHex == "#FFFFFF" || mark.colorHex == "#FFCC00" ? Color.black : Color.white)
                    .frame(width: 22, height: 22)
                    .background(c, in: Circle())
                    .overlay(Circle().stroke(.white, lineWidth: 1.5))
                    .offset(x: max(0, r.minX - 9), y: max(0, r.minY - 9))
                    .allowsHitTesting(false)
            }
            if let d = draft {
                let r = denormalize(d)
                RoundedRectangle(cornerRadius: 4)
                    .stroke(model.color.color, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                    .frame(width: r.width, height: r.height)
                    .offset(x: r.minX, y: r.minY)
                    .allowsHitTesting(false)
            }
        }
    }

    private func denormalize(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX * size.width, y: r.minY * size.height, width: r.width * size.width, height: r.height * size.height)
    }
}
