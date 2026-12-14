import UIKit

/// Template glyphs from the approved Signature 2.0 family. The tabs own the
/// selection and tint. The filled shapes are independently recognizable.
@MainActor
enum MargenSignature {
    static func image(for tab: AppTab, selected: Bool, size: CGFloat = 24) -> UIImage {
        let bounds = CGSize(width: size, height: size)
        return UIGraphicsImageRenderer(size: bounds).image { renderer in
            let context = renderer.cgContext
            let scale = size / 24
            context.scaleBy(x: scale, y: scale)
            context.setStrokeColor(UIColor.black.cgColor)
            context.setFillColor(UIColor.black.cgColor)
            context.setLineWidth(1.9)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            switch (tab, selected) {
            case (.inicio, false):
                line([(3.5, 11.3), (12, 4), (20.5, 11.3)], in: context)
                line([(5.6, 10), (5.6, 19.4), (18.4, 19.4), (18.4, 10)], in: context)
                line([(10, 19.4), (10, 14.4), (14, 14.4), (14, 19.4)], in: context)
            case (.inicio, true):
                fill([(2.7, 11.1), (12, 3), (21.3, 11.1), (18.6, 11.1), (18.6, 20.3),
                      (14, 20.3), (14, 14.9), (10, 14.9), (10, 20.3), (5.4, 20.3), (5.4, 11.1)], in: context)
            case (.biblioteca, false):
                line([(3, 20), (21, 20)], in: context)
                line([(5, 17), (5, 6), (8.7, 6), (8.7, 17)], in: context)
                line([(11.7, 17), (11.7, 5), (15.4, 5), (15.4, 17)], in: context)
                line([(17.4, 7), (20.9, 16.8)], in: context)
            case (.biblioteca, true):
                context.fill(CGRect(x: 4.5, y: 6, width: 4.2, height: 11))
                context.fill(CGRect(x: 10.9, y: 4.5, width: 4.2, height: 12.5))
                context.fill(CGRect(x: 3, y: 19, width: 19, height: 1.9))
                fill([(17.1, 6.7), (20.4, 5.7), (22.8, 15.9), (19.4, 16.9)], in: context)
            case (.repaso, false):
                line([(6, 4), (16, 4), (18, 6), (18, 20), (6, 20), (6, 4)], in: context)
                line([(4, 7), (4, 18)], in: context)
                line([(8.6, 12.2), (10.8, 14.4), (15.3, 9.6)], in: context)
            case (.repaso, true):
                fill([(6, 4), (16.5, 4), (19, 6.5), (19, 20.2), (6, 20.2)], in: context)
                line([(3.5, 7), (3.5, 18)], in: context)
                context.setBlendMode(.clear)
                line([(9.2, 12.2), (11.2, 14.4), (15.4, 10)], in: context)
            }
        }.withRenderingMode(.alwaysTemplate)
    }

    private static func path(_ points: [(CGFloat, CGFloat)], in context: CGContext) {
        context.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
    }

    private static func line(_ points: [(CGFloat, CGFloat)], in context: CGContext) {
        path(points, in: context)
        context.strokePath()
    }

    private static func fill(_ points: [(CGFloat, CGFloat)], in context: CGContext) {
        path(points, in: context)
        context.closePath()
        context.fillPath()
    }
}
