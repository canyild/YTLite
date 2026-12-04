import UIKit
import PencilKit

/// Burns regions (numbered boxes) and the freehand drawing into a full-resolution image.
enum AnnotationRenderer {
    static func render(image: UIImage, pixelSize: CGSize, regions: [RegionMark], drawing: PKDrawing, canvasSize: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let bounds = CGRect(origin: .zero, size: pixelSize)

        return UIGraphicsImageRenderer(size: pixelSize, format: format).image { ctx in
            image.draw(in: bounds)

            // Freehand strokes were drawn on a canvas the size of the on-screen image: scale them up.
            if !drawing.strokes.isEmpty, canvasSize.width > 0 {
                let factor = pixelSize.width / canvasSize.width
                let strokes = drawing.image(from: CGRect(origin: .zero, size: canvasSize), scale: factor)
                strokes.draw(in: bounds)
            }

            let line = max(4, pixelSize.width / 220)
            let badge = max(28, pixelSize.width / 16)
            for mark in regions {
                let color = MarkColor(hex: mark.colorHex).uiColor
                let r = CGRect(x: mark.rect.minX * pixelSize.width, y: mark.rect.minY * pixelSize.height,
                               width: mark.rect.width * pixelSize.width, height: mark.rect.height * pixelSize.height)

                let path = UIBezierPath(roundedRect: r, cornerRadius: line * 2)
                path.lineWidth = line
                color.withAlphaComponent(0.12).setFill()
                path.fill()
                color.setStroke()
                path.stroke()

                // Number badge at the top-left corner, kept inside the image.
                var bx = r.minX - badge / 2.5
                var by = r.minY - badge / 2.5
                bx = min(max(bx, 0), pixelSize.width - badge)
                by = min(max(by, 0), pixelSize.height - badge)
                let circle = CGRect(x: bx, y: by, width: badge, height: badge)
                color.setFill()
                UIBezierPath(ovalIn: circle).fill()
                UIColor.white.setStroke()
                let ring = UIBezierPath(ovalIn: circle.insetBy(dx: line / 2, dy: line / 2))
                ring.lineWidth = line / 2
                ring.stroke()

                let text = "\(mark.index)" as NSString
                let textColor: UIColor = (mark.colorHex == "#FFFFFF" || mark.colorHex == "#FFCC00") ? .black : .white
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: badge * 0.55, weight: .heavy),
                    .foregroundColor: textColor,
                ]
                let size = text.size(withAttributes: attrs)
                text.draw(at: CGPoint(x: circle.midX - size.width / 2, y: circle.midY - size.height / 2), withAttributes: attrs)
            }
            _ = ctx
        }
    }
}
