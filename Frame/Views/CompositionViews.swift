import SwiftUI

private func path(_ points: [CGPoint]) -> Path {
    var p = Path()
    p.addLines(points)
    return p
}

/// The composition lines, with a dark edge so they show up on bright skies too.
struct FrameLines: View {
    let frame: FrameID
    var flip = FrameFlip()
    var width: CGFloat = 1.5

    var body: some View {
        Canvas { context, size in
            let g = GeometryBuilder.build(frame, in: size, flip: flip)
            func draw(_ lines: [[CGPoint]], _ w: CGFloat, _ opacity: Double) {
                for l in lines {
                    let p = path(l)
                    context.stroke(p, with: .color(.black.opacity(0.35 * opacity)), style: StrokeStyle(lineWidth: w + 1.5, lineJoin: .round))
                    context.stroke(p, with: .color(.white.opacity(opacity)), style: StrokeStyle(lineWidth: w, lineJoin: .round))
                }
            }
            draw(g.secondary, width * 0.6, 0.6)
            draw(g.primary, width, 1)
            let r = width * 1.1
            for d in g.dots {
                context.fill(Path(ellipseIn: CGRect(x: d.x - r, y: d.y - r, width: r * 2, height: r * 2)), with: .color(.white))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// An illustrated example. Drawn from vectors, so it is sharp at any size.
struct SamplePicture: View {
    let frame: FrameID
    var showLines = true
    var lineWidth: CGFloat = 1.5

    @MainActor private static var cache: [FrameID: SampleArt] = [:]
    @MainActor private static func art(_ id: FrameID) -> SampleArt {
        if let hit = cache[id] { return hit }
        let made = SampleArt(id)
        cache[id] = made
        return made
    }

    var body: some View {
        let art = Self.art(frame)
        ZStack {
            Canvas(opaque: true) { context, size in
                context.scaleBy(x: size.width / SampleArt.size.width, y: size.height / SampleArt.size.height)
                for shape in art.shapes { Self.draw(shape, in: &context) }
            }
            if showLines { FrameLines(frame: frame, flip: art.flip, width: lineWidth) }
        }
        .aspectRatio(SampleArt.size.width / SampleArt.size.height, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Example of \(Composition.of(frame).name): \(art.caption)")
    }

    @MainActor static func caption(_ id: FrameID) -> String { art(id).caption }

    private static func draw(_ s: ArtShape, in context: inout GraphicsContext) {
        var p = path(s.points)
        let first = Color(white: s.from, opacity: s.alphaFrom), last = Color(white: s.to, opacity: s.alphaTo)
        if let width = s.stroke {
            context.stroke(p, with: .color(first), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            return
        }
        p.closeSubpath()
        let box = p.boundingRect
        switch s.shade {
        case .flat:
            context.fill(p, with: .color(first))
        case .vertical:
            context.fill(p, with: .linearGradient(Gradient(colors: [first, last]),
                                                  startPoint: CGPoint(x: box.midX, y: box.minY), endPoint: CGPoint(x: box.midX, y: box.maxY)))
        case .radial:
            context.fill(p, with: .radialGradient(Gradient(colors: [first, last]), center: CGPoint(x: box.midX, y: box.midY),
                                                  startRadius: 0, endRadius: max(box.width, box.height) / 2))
        }
    }
}
