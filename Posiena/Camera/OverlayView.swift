import SwiftUI

// Coordinate values in OverlayShape are normalized (0–1).
// When OverlayView is given an `imageAspect`, they are interpreted relative to
// the source image and projected with aspect-fill (matching AVCaptureVideoPreviewLayer
// in `.resizeAspectFill` mode). Otherwise they are interpreted relative to view bounds.
enum OverlayShape {
    case arrow(from: CGPoint, to: CGPoint, color: Color)
    case oval(rect: CGRect, color: Color)
    case rectangle(rect: CGRect, color: Color)
    case line(from: CGPoint, to: CGPoint, color: Color, width: CGFloat)
    case point(at: CGPoint, color: Color, radius: CGFloat)
}

struct OverlayView: View {
    let shapes: [OverlayShape]
    var imageAspect: CGFloat? = nil

    var body: some View {
        Canvas { ctx, size in
            let project = projector(in: size)
            for shape in shapes {
                switch shape {
                case let .arrow(from, to, color):
                    ctx.stroke(arrowPath(from: project(from), to: project(to)),
                               with: .color(color), lineWidth: 3)
                case let .oval(rect, color):
                    ctx.stroke(Path(ellipseIn: scaled(rect, project: project)),
                               with: .color(color), lineWidth: 3)
                case let .rectangle(rect, color):
                    ctx.stroke(Path(scaled(rect, project: project)),
                               with: .color(color), lineWidth: 3)
                case let .line(from, to, color, width):
                    var path = Path()
                    path.move(to: project(from))
                    path.addLine(to: project(to))
                    ctx.stroke(path, with: .color(color), lineWidth: width)
                case let .point(at, color, radius):
                    let p = project(at)
                    let rect = CGRect(x: p.x - radius, y: p.y - radius,
                                      width: radius * 2, height: radius * 2)
                    ctx.fill(Path(ellipseIn: rect), with: .color(color))
                }
            }
        }
    }

    // MARK: Projection

    private func projector(in viewSize: CGSize) -> (CGPoint) -> CGPoint {
        guard let imageAspect, imageAspect > 0,
              viewSize.width > 0, viewSize.height > 0 else {
            return { CGPoint(x: $0.x * viewSize.width, y: $0.y * viewSize.height) }
        }
        let viewAspect = viewSize.width / viewSize.height
        if imageAspect > viewAspect {
            // Image is wider than view: scale to view height, crop horizontally.
            let scaledWidth = imageAspect * viewSize.height
            let offsetX = (viewSize.width - scaledWidth) / 2
            return { p in
                CGPoint(x: offsetX + p.x * scaledWidth,
                        y: p.y * viewSize.height)
            }
        } else {
            // Image is taller than view: scale to view width, crop vertically.
            let scaledHeight = viewSize.width / imageAspect
            let offsetY = (viewSize.height - scaledHeight) / 2
            return { p in
                CGPoint(x: p.x * viewSize.width,
                        y: offsetY + p.y * scaledHeight)
            }
        }
    }

    private func scaled(_ rect: CGRect, project: (CGPoint) -> CGPoint) -> CGRect {
        let topLeft = project(CGPoint(x: rect.minX, y: rect.minY))
        let bottomRight = project(CGPoint(x: rect.maxX, y: rect.maxY))
        return CGRect(x: topLeft.x, y: topLeft.y,
                      width: bottomRight.x - topLeft.x,
                      height: bottomRight.y - topLeft.y)
    }

    private func arrowPath(from p0: CGPoint, to p1: CGPoint) -> Path {
        let angle = atan2(p1.y - p0.y, p1.x - p0.x)
        let headLen: CGFloat = 20
        let headAngle: CGFloat = .pi / 6

        var path = Path()
        path.move(to: p0)
        path.addLine(to: p1)
        path.move(to: p1)
        path.addLine(to: CGPoint(
            x: p1.x - headLen * cos(angle - headAngle),
            y: p1.y - headLen * sin(angle - headAngle)
        ))
        path.move(to: p1)
        path.addLine(to: CGPoint(
            x: p1.x - headLen * cos(angle + headAngle),
            y: p1.y - headLen * sin(angle + headAngle)
        ))
        return path
    }
}
