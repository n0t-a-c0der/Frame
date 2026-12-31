import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Lines of a composition frame, measured in the coordinates of the picture they sit on.
struct FrameGeometry {
    var primary: [[CGPoint]] = []
    var secondary: [[CGPoint]] = []
    var dots: [CGPoint] = []
    /// Places where the subject works best. Used for the alignment guide.
    var focus: [CGPoint] = []

    func mapped(_ f: (CGPoint) -> CGPoint) -> FrameGeometry {
        FrameGeometry(primary: primary.map { $0.map(f) },
                      secondary: secondary.map { $0.map(f) },
                      dots: dots.map(f),
                      focus: focus.map(f))
    }
}

struct FrameFlip: Equatable {
    var horizontal = false
    var vertical = false
}

enum GeometryBuilder {
    static let phi: CGFloat = 1.618033988749895
    /// 1/phi and 1/phi²: the two golden cuts of a unit length.
    static let g1: CGFloat = 0.618033988749895
    static let g2: CGFloat = 0.381966011250105

    static func build(_ id: FrameID, in size: CGSize, flip: FrameFlip = FrameFlip()) -> FrameGeometry {
        guard size.width > 1, size.height > 1 else { return FrameGeometry() }
        let geometry = raw(id, size)
        guard flip.horizontal || flip.vertical else { return geometry }
        return geometry.mapped {
            CGPoint(x: flip.horizontal ? size.width - $0.x : $0.x,
                    y: flip.vertical ? size.height - $0.y : $0.y)
        }
    }

    // MARK: - Frames

    private static func raw(_ id: FrameID, _ s: CGSize) -> FrameGeometry {
        let w = s.width, h = s.height
        let m = min(w, h)
        let c = pt(w / 2, h / 2)
        var g = FrameGeometry()

        switch id {
        case .thirds:
            let cuts: [CGFloat] = [1.0 / 3.0, 2.0 / 3.0]
            g.primary = grid(cuts, cuts, s)
            g.focus = crossings(cuts, cuts, s)

        case .goldenSection:
            g.primary = grid([g2, g1], [g2, g1], s)
            g.focus = crossings([g2, g1], [g2, g1], s)

        case .goldenGrid:
            let cuts = [g2 * g1, g2, g1, 1 - g2 * g1]
            g.primary = grid([g2, g1], [g2, g1], s)
            g.secondary = grid([cuts[0], cuts[3]], [cuts[0], cuts[3]], s)
            g.focus = crossings([g2, g1], [g2, g1], s)

        case .goldenMargin:
            let a = g2 * g1
            g.primary = grid([a, 1 - a], [a, 1 - a], s)
            g.focus = [c]

        case .spiralSection:
            let sq = GoldenSquares(size: s, count: 9)
            g.primary = sq.outlines
            g.focus = [sq.eye]

        case .goldenSpiral:
            let sq = GoldenSquares(size: s, count: 9)
            g.primary = [sq.spiral]
            g.secondary = sq.outlines
            g.focus = [sq.eye]

        case .goldenCircles:
            let sq = GoldenSquares(size: s, count: 7)
            g.primary = sq.circles
            g.secondary = sq.outlines
            g.focus = [sq.eye]

        case .spiralCircles:
            let sq = GoldenSquares(size: s, count: 7)
            g.primary = [sq.spiral]
            g.secondary = sq.circles
            g.focus = [sq.eye]

        case .goldenZigzag:
            let sq = GoldenSquares(size: s, count: 8)
            g.primary = [sq.chords]
            g.secondary = sq.outlines
            g.focus = [sq.eye]

        case .goldenMaster:
            let sq = GoldenSquares(size: s, count: 7)
            g.primary = [sq.spiral]
            g.secondary = sq.circles + grid([g2, g1], [g2, g1], s)
                + [[pt(0, 0), pt(w, h)], [pt(w, 0), pt(0, h)]]
            g.focus = [sq.eye]

        case .goldenTriangles:
            // Main diagonal rises from bottom left. Perpendiculars drop from the other corners.
            let a = pt(0, h), b = pt(w, 0)
            let f1 = foot(of: pt(0, 0), a, b), f2 = foot(of: pt(w, h), a, b)
            g.primary = [[a, b], reach(from: pt(0, 0), through: f1, s), reach(from: pt(w, h), through: f2, s)]
            g.focus = [f1, f2]

        case .harmoniousTriangles:
            let a = pt(0, 0), b = pt(w, h)
            let f1 = foot(of: pt(0, h), a, b), f2 = foot(of: pt(w, 0), a, b)
            g.primary = [[a, b], reach(from: pt(0, h), through: f1, s), reach(from: pt(w, 0), through: f2, s)]
            g.focus = [f1, f2]

        case .dynamicSymmetry:
            let tl = pt(0, 0), tr = pt(w, 0), bl = pt(0, h), br = pt(w, h)
            let feet = [foot(of: tl, bl, tr), foot(of: br, bl, tr), foot(of: bl, tl, br), foot(of: tr, tl, br)]
            g.primary = [[tl, br], [bl, tr]]
            g.secondary = zip([tl, br, bl, tr], feet).map { reach(from: $0.0, through: $0.1, s) }
            g.focus = feet

        case .diagonal:
            g.primary = [[pt(0, 0), pt(w, h * 0.86)], [pt(0, 0), pt(w * 0.84, h)]]
            g.focus = [pt(w * 0.62, h * 0.63)]

        case .cross:
            g.primary = [[pt(w / 2, h * 0.08), pt(w / 2, h * 0.92)],
                         [pt(w / 2 - m * 0.32, h * 0.3), pt(w / 2 + m * 0.32, h * 0.3)]]
            g.focus = [pt(w / 2, h * 0.3)]

        case .focalMass:
            let core = pt(w * 0.4, h * 0.52)
            g.dots = scatter(around: core, size: s)
            g.primary = [ellipse(core, m * 0.2, m * 0.2)]
            g.focus = [core]

        case .vArrangement:
            g.primary = [[pt(w * 0.2, 0), pt(w / 2, h), pt(w * 0.8, 0)]]
            g.focus = [pt(w / 2, h * 0.72)]

        case .radial:
            let r = m * 0.46
            g.primary = (0..<4).map { i in
                let a = CGFloat(i) * .pi / 4
                return [pt(c.x - cos(a) * r, c.y - sin(a) * r), pt(c.x + cos(a) * r, c.y + sin(a) * r)]
            }
            g.focus = [c]

        case .lArrangement:
            let corner = pt(w * 0.3, h * 0.78)
            g.primary = [[pt(w * 0.3, h * 0.12), corner, pt(w * 0.92, h * 0.78)]]
            g.focus = [corner]

        case .compoundCurve:
            let r = min(w * 0.3, h * 0.34)
            g.primary = [cubic([pt(c.x + r * 0.9, h * 0.06),
                                pt(c.x - r * 1.9, h * 0.2), pt(c.x - r * 1.2, h * 0.46), c,
                                pt(c.x + r * 1.2, h * 0.54), pt(c.x + r * 1.9, h * 0.8),
                                pt(c.x - r * 0.9, h * 0.94)])]
            g.focus = [pt(c.x - r * 0.88, h * 0.29), pt(c.x + r * 0.88, h * 0.71)]

        case .pyramid:
            let half = min(w * 0.42, h * 0.62)
            let top = pt(w / 2, h * 0.1)
            g.primary = [[top, pt(w / 2 + half, h * 0.9), pt(w / 2 - half, h * 0.9), top]]
            g.focus = [pt(w / 2, h * 0.3)]

        case .circular:
            g.primary = [ellipse(c, m * 0.38, m * 0.38)]
            g.focus = [c]

        case .symmetry:
            g.primary = [[pt(w / 2, 0), pt(w / 2, h)]]
            g.secondary = [[pt(0, h / 2), pt(w, h / 2)], [pt(w / 4, 0), pt(w / 4, h)],
                           [pt(w * 0.75, 0), pt(w * 0.75, h)]]
            g.focus = [c]

        case .frameInFrame:
            g.primary = [rect(0.24, 0.2, s)]
            g.secondary = [rect(0.1, 0.08, s)]
                + ([(0, 0), (1, 0), (0, 1), (1, 1)] as [(CGFloat, CGFloat)]).map { x, y in
                    [pt(w * x, h * y), pt(w * (0.24 + 0.52 * x), h * (0.2 + 0.6 * y))]
                }
            g.focus = [c]

        case .eyeLine:
            g.primary = [[pt(0, h / 3), pt(w, h / 3)]]
            g.secondary = [[pt(0, h * 0.08), pt(w, h * 0.08)],
                           [pt(w / 3, 0), pt(w / 3, h)], [pt(w * 2 / 3, 0), pt(w * 2 / 3, h)]]
            g.focus = [pt(w / 3, h / 3), pt(w / 2, h / 3), pt(w * 2 / 3, h / 3)]

        case .leadRoom:
            let x = w / 3, y = h * 0.45, tip = w * 0.9, a = m * 0.045
            g.primary = [[pt(x, 0), pt(x, h)], [pt(x + m * 0.08, y), pt(tip, y)],
                         [pt(tip - a, y - a), pt(tip, y), pt(tip - a, y + a)]]
            g.secondary = [[pt(0, h * 2 / 3), pt(w, h * 2 / 3)]]
            g.focus = [pt(x, y)]

        case .vanishingPoint:
            let v = pt(w / 2, h * g2)
            g.primary = [pt(0, h), pt(w, h), pt(0, 0), pt(w, 0)].map { [$0, v] }
            g.secondary = [[pt(0, v.y), pt(w, v.y)]] + [0.25, 0.75].map { [pt(w * $0, h), v] }
            g.focus = [v]
        }
        return g
    }

    // MARK: - Helpers

    static func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    private static func grid(_ xs: [CGFloat], _ ys: [CGFloat], _ s: CGSize) -> [[CGPoint]] {
        xs.map { [pt(s.width * $0, 0), pt(s.width * $0, s.height)] }
            + ys.map { [pt(0, s.height * $0), pt(s.width, s.height * $0)] }
    }

    private static func crossings(_ xs: [CGFloat], _ ys: [CGFloat], _ s: CGSize) -> [CGPoint] {
        xs.flatMap { x in ys.map { y in pt(s.width * x, s.height * y) } }
    }

    private static func rect(_ dx: CGFloat, _ dy: CGFloat, _ s: CGSize) -> [CGPoint] {
        let x0 = s.width * dx, x1 = s.width - x0, y0 = s.height * dy, y1 = s.height - y0
        return [pt(x0, y0), pt(x1, y0), pt(x1, y1), pt(x0, y1), pt(x0, y0)]
    }

    static func ellipse(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat) -> [CGPoint] {
        (0...96).map { i in
            let a = CGFloat(i) / 96 * 2 * .pi
            return pt(c.x + cos(a) * rx, c.y + sin(a) * ry)
        }
    }

    /// Joined cubic curves: first point, then groups of two controls and an end point.
    static func cubic(_ p: [CGPoint]) -> [CGPoint] {
        var out = [p[0]]
        var i = 0
        while i + 3 < p.count {
            for step in 1...32 {
                let t = CGFloat(step) / 32, u = 1 - t
                let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
                let x = a * p[i].x + b * p[i + 1].x + c * p[i + 2].x + d * p[i + 3].x
                let y = a * p[i].y + b * p[i + 1].y + c * p[i + 2].y + d * p[i + 3].y
                out.append(pt(x, y))
            }
            i += 3
        }
        return out
    }

    /// Where the perpendicular from `p` meets the line a–b.
    static func foot(of p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGPoint {
        let dx = b.x - a.x, dy = b.y - a.y
        let t = ((p.x - a.x) * dx + (p.y - a.y) * dy) / (dx * dx + dy * dy)
        return pt(a.x + t * dx, a.y + t * dy)
    }

    /// A line from a corner through a point, continued to the far edge of the picture.
    private static func reach(from p: CGPoint, through q: CGPoint, _ s: CGSize) -> [CGPoint] {
        let dx = q.x - p.x, dy = q.y - p.y
        var t = CGFloat.greatestFiniteMagnitude
        if dx > 0 { t = min(t, (s.width - p.x) / dx) } else if dx < 0 { t = min(t, -p.x / dx) }
        if dy > 0 { t = min(t, (s.height - p.y) / dy) } else if dy < 0 { t = min(t, -p.y / dy) }
        return [p, pt(p.x + dx * t, p.y + dy * t)]
    }

    /// A dense cluster that thins out to one side. Fixed pattern, so it never flickers.
    private static func scatter(around c: CGPoint, size s: CGSize) -> [CGPoint] {
        let m = min(s.width, s.height)
        var points: [CGPoint] = (0..<46).map { i in
            let r = m * 0.17 * (CGFloat(i) / 46).squareRoot(), a = CGFloat(i) * 2.39996
            return pt(c.x + cos(a) * r * 1.15, c.y + sin(a) * r)
        }
        for i in 0..<9 {
            let k = CGFloat(i)
            points.append(pt(c.x + m * 0.22 + (s.width * 0.93 - c.x - m * 0.22) * k / 8,
                             c.y + sin(k * 2.1) * m * 0.05))
        }
        return points
    }
}

/// The nested squares of a golden rectangle, stretched to fill any picture shape.
/// Built for a wide picture and transposed when the picture is tall.
struct GoldenSquares {
    private(set) var outlines: [[CGPoint]] = []
    private(set) var circles: [[CGPoint]] = []
    private(set) var spiral: [CGPoint] = []
    private(set) var chords: [CGPoint] = []
    private(set) var eye: CGPoint = .zero

    init(size: CGSize, count: Int) {
        let phi = GeometryBuilder.phi
        let tall = size.height > size.width
        let long = max(size.width, size.height), short = min(size.width, size.height)
        // Work in a phi × 1 rectangle, then stretch.
        func map(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            let a = x / phi * long, b = y * short
            return tall ? CGPoint(x: b, y: a) : CGPoint(x: a, y: b)
        }
        var x0: CGFloat = 0, y0: CGFloat = 0, x1 = phi, y1: CGFloat = 1
        for i in 0..<count {
            let side = min(x1 - x0, y1 - y0)
            // Squares are removed left, top, right, bottom, and so on, winding inwards.
            var centre = CGPoint.zero          // arc centre
            var start: CGFloat = 0             // arc start angle
            var sq = CGPoint.zero              // square origin
            var cut: (CGPoint, CGPoint)
            switch i % 4 {
            case 0:
                sq = CGPoint(x: x0, y: y0); x0 += side
                centre = CGPoint(x: x0, y: y1); start = .pi
                cut = (map(x0, y0), map(x0, y1))
            case 1:
                sq = CGPoint(x: x0, y: y0); y0 += side
                centre = CGPoint(x: x0, y: y0); start = 1.5 * .pi
                cut = (map(x0, y0), map(x1, y0))
            case 2:
                sq = CGPoint(x: x1 - side, y: y0); x1 -= side
                centre = CGPoint(x: x1, y: y0); start = 0
                cut = (map(x1, y0), map(x1, y1))
            default:
                sq = CGPoint(x: x0, y: y1 - side); y1 -= side
                centre = CGPoint(x: x1, y: y1); start = 0.5 * .pi
                cut = (map(x0, y1), map(x1, y1))
            }
            outlines.append([cut.0, cut.1])
            circles.append((0...72).map { k in
                let a = CGFloat(k) / 72 * 2 * .pi
                return map(sq.x + side / 2 + cos(a) * side / 2, sq.y + side / 2 + sin(a) * side / 2)
            })
            let arc: [CGPoint] = (0...24).map { k in
                let a = start + CGFloat(k) / 24 * .pi / 2
                return map(centre.x + cos(a) * side, centre.y + sin(a) * side)
            }
            spiral += i == 0 ? arc : Array(arc.dropFirst())
            if i == 0 { chords.append(arc[0]) }
            chords.append(arc[24])
        }
        eye = map((x0 + x1) / 2, (y0 + y1) / 2)
    }
}
