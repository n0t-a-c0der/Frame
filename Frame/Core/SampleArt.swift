import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// One shape of an illustration. Greys run from 0 (black) to 1 (white).
struct ArtShape {
    enum Shade { case flat, vertical, radial }
    var points: [CGPoint]
    var from: Double
    var to: Double
    var shade: Shade = .flat
    var alphaFrom = 1.0
    var alphaTo = 1.0
    /// Line thickness. `nil` means the shape is filled.
    var stroke: Double?
}

/// A black and white sample picture, drawn on a 1618 × 1000 golden canvas.
/// Everything is a vector, so it stays sharp on any screen.
struct SampleArt {
    static let size = CGSize(width: 1618, height: 1000)
    private(set) var shapes: [ArtShape] = []
    private(set) var caption = ""
    private(set) var flip = FrameFlip()
    private var seed: UInt64 = 7

    private static let W = 1618.0, H = 1000.0

    init(_ id: FrameID) {
        if [.goldenCircles, .spiralCircles, .goldenZigzag, .goldenMaster].contains(id) {
            flip = FrameFlip(horizontal: false, vertical: id == .goldenCircles)
        }
        draw(id)
    }

    // MARK: - Tools

    private func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

    private mutating func random() -> Double {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Double(seed >> 33) / Double(UInt64(1) << 31)
    }

    private mutating func fill(_ pts: [CGPoint], _ g: Double, _ g2: Double? = nil, alpha: Double = 1, fade: Double? = nil) {
        shapes.append(ArtShape(points: pts, from: g, to: g2 ?? g, shade: g2 == nil && fade == nil ? .flat : .vertical,
                               alphaFrom: alpha, alphaTo: fade ?? alpha))
    }

    private mutating func line(_ pts: [CGPoint], _ g: Double, _ width: Double, alpha: Double = 1) {
        shapes.append(ArtShape(points: pts, from: g, to: g, alphaFrom: alpha, alphaTo: alpha, stroke: width))
    }

    private mutating func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ g: Double, _ g2: Double? = nil,
                              alpha: Double = 1, fade: Double? = nil) {
        fill([p(x, y), p(x + w, y), p(x + w, y + h), p(x, y + h)], g, g2, alpha: alpha, fade: fade)
    }

    private func oval(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double) -> [CGPoint] {
        GeometryBuilder.ellipse(p(x, y), CGFloat(rx), CGFloat(ry))
    }

    private mutating func disc(_ x: Double, _ y: Double, _ r: Double, _ g: Double, alpha: Double = 1) {
        fill(oval(x, y, r, r), g, alpha: alpha)
    }

    private mutating func glow(_ x: Double, _ y: Double, _ r: Double, _ g: Double = 1, alpha: Double = 0.6) {
        shapes.append(ArtShape(points: oval(x, y, r, r), from: g, to: g, shade: .radial, alphaFrom: alpha, alphaTo: 0))
    }

    /// A lit ball.
    private mutating func ball(_ x: Double, _ y: Double, _ r: Double, light: Double, dark: Double) {
        shapes.append(ArtShape(points: oval(x, y, r, r), from: light, to: dark, shade: .radial))
        glow(x - r * 0.35, y - r * 0.38, r * 0.42, 1, alpha: 0.5)
    }

    private mutating func sky(_ top: Double, _ bottom: Double) { box(0, 0, Self.W, Self.H, top, bottom) }

    /// A mountain ridge across the picture.
    private mutating func ridge(_ y: Double, _ rough: Double, _ g: Double, _ g2: Double? = nil) {
        var pts = [p(0, Self.H)]
        let a = random() * 6, b = random() * 6
        for i in 0...90 {
            let x = Double(i) / 90 * Self.W
            let n = sin(x / 210 + a) * 0.5 + sin(x / 83 + b) * 0.28 + (random() - 0.5) * 0.22
            pts.append(p(x, y + n * rough))
        }
        pts.append(p(Self.W, Self.H))
        fill(pts, g, g2)
    }

    /// Joints given as fractions of the person's height, measured from the feet.
    private mutating func body(_ x: Double, _ y: Double, _ h: Double, _ g: Double, limbs: [[(Double, Double)]],
                               head: (Double, Double), torso: [(Double, Double)]) {
        func q(_ j: (Double, Double)) -> CGPoint { p(x + j.0 * h, y - j.1 * h) }
        for limb in limbs { line(limb.map(q), g, h * 0.058) }
        fill(torso.map(q), g)
        line((torso + [torso[0]]).map(q), g, h * 0.03)
        let c = q(head)
        fill(oval(Double(c.x), Double(c.y), h * 0.058, h * 0.073), g)
    }

    private mutating func standing(_ x: Double, _ y: Double, _ h: Double, _ g: Double = 0.03) {
        body(x, y, h, g,
             limbs: [[(-0.05, 0.5), (-0.055, 0.26), (-0.06, 0.02)], [(0.05, 0.5), (0.055, 0.26), (0.07, 0.02)],
                     [(-0.1, 0.79), (-0.135, 0.62), (-0.115, 0.45)], [(0.1, 0.79), (0.135, 0.62), (0.115, 0.45)],
                     [(0, 0.88), (0, 0.8)]],
             head: (0, 0.925), torso: [(-0.1, 0.8), (0.1, 0.8), (0.075, 0.6), (0.08, 0.46), (-0.08, 0.46), (-0.075, 0.6)])
    }

    private mutating func running(_ x: Double, _ y: Double, _ h: Double, _ g: Double) {
        body(x, y, h, g,
             limbs: [[(0.0, 0.48), (0.19, 0.4), (0.15, 0.17), (0.21, 0.15)], [(-0.02, 0.48), (-0.09, 0.26), (-0.3, 0.2), (-0.32, 0.25)],
                     [(0.09, 0.78), (-0.06, 0.66), (-0.17, 0.74)], [(0.1, 0.77), (0.17, 0.6), (0.3, 0.68)], [(0.1, 0.8), (0.14, 0.87)]],
             head: (0.16, 0.92), torso: [(0.02, 0.8), (0.15, 0.78), (0.07, 0.47), (-0.06, 0.47)])
    }

    private mutating func bird(_ x: Double, _ y: Double, _ r: Double, _ g: Double) {
        let lift = r * (0.25 + random() * 0.5)
        line(GeometryBuilder.cubic([p(x - r, y - lift), p(x - r * 0.5, y - lift * 1.5), p(x - r * 0.2, y - lift * 0.4), p(x, y),
                                    p(x + r * 0.2, y - lift * 0.4), p(x + r * 0.5, y - lift * 1.5), p(x + r, y - lift)]), g, r * 0.2)
    }

    private mutating func pine(_ x: Double, _ y: Double, _ h: Double, _ g: Double) {
        box(x - h * 0.02, y - h * 0.12, h * 0.04, h * 0.12, g)
        for i in 0..<4 {
            let k = Double(i), top = y - h + k * h * 0.17, w = h * (0.1 + k * 0.05)
            fill([p(x, top), p(x + w, top + h * 0.36), p(x - w, top + h * 0.36)], g)
        }
    }

    private mutating func ripples(from y: Double, count: Int, _ g: Double) {
        for i in 0..<count {
            let t = pow(Double(i) / Double(count), 1.6)
            let yy = y + 10 + t * (Self.H - y - 10), len = 40 + t * 260
            let x = random() * Self.W
            line([p(x - len / 2, yy), p(x + len / 2, yy)], g, 1.5 + t * 4, alpha: 0.12 + random() * 0.25)
        }
    }

    // MARK: - Pictures

    private mutating func draw(_ id: FrameID) {
        let W = Self.W, H = Self.H
        let golden = GoldenSquares(size: Self.size, count: 9)

        switch id {
        case .thirds:
            caption = "Hiker at sunrise"
            sky(0.42, 0.92); glow(539, 333, 420); disc(539, 333, 62, 1)
            ridge(560, 130, 0.62, 0.8); ridge(640, 100, 0.42, 0.55); ridge(720, 60, 0.2, 0.08)
            fill([p(700, H), p(930, 760), p(1040, 668), p(1130, 664), p(1290, 730), p(W, 850), p(W, H)], 0.05)
            standing(1079, 672, 360)

        case .goldenSection:
            caption = "Lighthouse at dusk"
            sky(0.16, 0.74); box(0, 618, W, 382, 0.42, 0.08); ripples(from: 618, count: 60, 0.9)
            fill([p(1000, 330), p(0, 170), p(0, 330)], 1, alpha: 0.16)
            glow(1000, 330, 300, alpha: 0.75)
            fill([p(700, 700), p(860, 628), p(940, 604), p(1080, 606), p(1240, 655), p(W, 690), p(W, 760), p(700, 760)], 0.06)
            fill([p(966, 362), p(1034, 362), p(1056, 610), p(944, 610)], 0.95, 0.72)
            fill([p(961, 420), p(1039, 420), p(1045, 482), p(955, 482)], 0.12)
            box(950, 350, 100, 14, 0.05); box(976, 306, 48, 46, 1); fill([p(964, 308), p(1000, 264), p(1036, 308)], 0.05)

        case .goldenGrid:
            caption = "City skyline"
            sky(0.05, 0.4)
            glow(1000, 382, 330, alpha: 0.35)
            for layer in 0..<3 {
                var x = -30.0
                while x < W {
                    let w = 70 + random() * 90, k = Double(layer)
                    let h = 210 + random() * 230 - k * 50
                    box(x, H - h - 60, w, h + 60, 0.3 - k * 0.12, 0.2 - k * 0.09)
                    if layer > 0 {
                        for r in 0..<Int(h / 34) { for c in 0..<Int(w / 24) where random() > 0.5 {
                            box(x + 9 + Double(c) * 24, H - h - 40 + Double(r) * 34, 10, 16, 0.6 + random() * 0.4, alpha: 0.85)
                        } }
                    }
                    x += w + 6
                }
            }
            for (x, top, w) in [(618.0, 382.0, 116.0), (1000.0, 236.0, 128.0)] {
                box(x - w / 2, top, w, H - top, 0.1, 0.03)
                line([p(x, top - 90), p(x, top)], 0.1, 7)
                for r in 0..<Int((H - top) / 30) { for c in 0..<5 where random() > 0.35 {
                    box(x - w / 2 + 11 + Double(c) * 21, top + 16 + Double(r) * 30, 11, 15, 0.95, alpha: 0.9)
                } }
            }

        case .goldenMargin:
            caption = "Product on a plain set"
            sky(0.9, 0.66); box(0, 700, W, 300, 0.56, 0.78); glow(809, 420, 640, alpha: 0.7)
            fill(oval(830, 742, 270, 26), 0.1, alpha: 0.35)
            box(612, 372, 394, 366, 0.32, 0.06); box(640, 400, 338, 310, 0.5, 0.14); box(640, 400, 60, 310, 0.95, alpha: 0.4, fade: 0.05)
            box(756, 318, 106, 56, 0.75, 0.4); box(726, 246, 166, 78, 0.05, 0.22); box(744, 246, 20, 78, 0.9, alpha: 0.5)
            box(718, 500, 182, 112, 0.93); line([p(748, 542), p(870, 542)], 0.1, 6); line([p(770, 572), p(848, 572)], 0.1, 3)

        case .spiralSection:
            caption = "Reading corner"
            sky(0.86, 0.76); box(0, 900, W, 100, 0.34, 0.22); box(0, 892, W, 8, 0.96)
            fill([p(0, 60), p(760, 250), p(760, 640), p(0, 470)], 1, alpha: 0.5)
            line([p(400, 160), p(400, 555)], 0.74, 12); line([p(0, 270), p(760, 445)], 0.74, 12)
            glow(1310, 420, 330, alpha: 0.8)
            line([p(1310, 400), p(1310, 905)], 0.08, 9); fill([p(1250, 300), p(1370, 300), p(1420, 420), p(1200, 420)], 0.12, 0.3)
            box(1258, 902, 104, 12, 0.05)
            box(1040, 640, 40, 220, 0.14); box(1040, 760, 230, 80, 0.2, 0.08); box(1236, 716, 38, 130, 0.13)
            fill([p(1052, 590), p(1140, 610), p(1140, 770), p(1052, 770)], 0.26, 0.14)
            line([p(1060, 850), p(1050, 916)], 0.05, 10); line([p(1250, 850), p(1262, 916)], 0.05, 10)
            fill([p(1150, 742), p(1206, 730), p(1216, 756), p(1158, 762)], 0.95)

        case .goldenSpiral:
            caption = "Spiral staircase"
            sky(0.1, 0.03)
            let s = golden.spiral, e = golden.eye
            func inward(_ q: CGPoint, _ k: Double) -> CGPoint {
                p(Double(e.x) + (Double(q.x) - Double(e.x)) * k, Double(e.y) + (Double(q.y) - Double(e.y)) * k)
            }
            for i in stride(from: 0, to: 150, by: 3) {
                let t = Double(i) / 150, shade = 0.95 - t * 0.6
                fill([s[i], s[i + 3], inward(s[i + 3], 0.52), inward(s[i], 0.52)], shade, shade * 0.72)
                line([s[i], inward(s[i], 0.52)], 0.02, 9 * (1 - t) + 1.5)
            }
            line(s, 0.02, 20); line(s, 1, 6)
            line(s.prefix(170).map { inward($0, 0.52) }, 0.02, 14); line(s.prefix(170).map { inward($0, 0.52) }, 0.9, 4)
            glow(Double(e.x), Double(e.y), 90, alpha: 1)

        case .goldenCircles:
            caption = "Soap bubbles"
            sky(0.05, 0.28)
            let squares = GoldenSquares(size: Self.size, count: 7).circles
            for ring in squares {
                let xs = ring.map { Double($0.x) }, ys = ring.map { H - Double($0.y) }
                let x = (xs.min()! + xs.max()!) / 2, y = (ys.min()! + ys.max()!) / 2, r = (xs.max()! - xs.min()!) / 2 * 0.95
                shapes.append(ArtShape(points: oval(x, y, r, r), from: 0.7, to: 1, shade: .radial, alphaFrom: 0.02, alphaTo: 0.4))
                line(oval(x, y, r, r), 1, max(1.5, r * 0.012), alpha: 0.75)
                fill(oval(x - r * 0.42, y - r * 0.5, r * 0.2, r * 0.12), 1, alpha: 0.85)
                line((0...20).map { let a = 0.25 + Double($0) / 20 * 1.1; return p(x + cos(a) * r * 0.82, y + sin(a) * r * 0.82) },
                     1, max(1, r * 0.035), alpha: 0.4)
            }

        case .spiralCircles:
            caption = "Shell close-up"
            sky(0.13, 0.04)
            let s = golden.spiral, e = golden.eye
            func inward(_ q: CGPoint, _ k: Double) -> CGPoint {
                p(Double(e.x) + (Double(q.x) - Double(e.x)) * k, Double(e.y) + (Double(q.y) - Double(e.y)) * k)
            }
            // One full turn in, the spiral is this much smaller. That gives the inner wall.
            for i in 0..<120 {
                let t = Double(i) / 120, inner = i + 96
                let shade = 0.96 - 0.35 * abs(sin(Double(i) / 6))  - t * 0.15
                fill([s[i], s[i + 1], s[min(inner + 1, s.count - 1)], s[min(inner, s.count - 1)]], shade)
            }
            for i in stride(from: 0, to: 120, by: 6) {
                let q = s[min(i + 96, s.count - 1)], a = s[i], b = inward(s[min(i + 8, s.count - 1)], 0.6)
                line(GeometryBuilder.cubic([a, b, b, q]), 0.1, 7 * (1 - Double(i) / 130) + 1)
            }
            line(s, 0.05, 16); line(s, 1, 7)

        case .goldenZigzag:
            caption = "Sharp mountain peak"
            sky(0.12, 0.62); glow(1000, 60, 520, alpha: 0.35)
            let c = golden.chords
            ridge(520, 120, 0.42, 0.62)
            fill([c[0], c[1], p(1000, H), p(0, H)], 0.95, 0.6)
            fill([c[1], c[2], c[3], p(1000, H)], 0.3, 0.12)
            for i in 0..<16 {
                let k = Double(i) / 16
                let x = 1000 - k * 900, y = k * 900 + 30
                fill([p(x, y), p(x + 60 + k * 60, y + 160 + random() * 160), p(x + 10, y + 120 + random() * 120)], 0.25, alpha: 0.55)
                fill([p(1000 + k * 560, k * 560 + 20), p(1010 + k * 520, k * 560 + 150 + random() * 150), p(1040 + k * 540, k * 560 + 100)], 0.9, alpha: 0.45)
            }
            fill([c[2], p(W, H), c[3]], 0.75, 0.5)
            fill([c[3], c[4], c[5], p(1236, H)], 0.86, 0.65)
            for i in 0..<9 { pine(40 + Double(i) * 62 + random() * 30, H + 10, 110 + random() * 80, 0.04) }

        case .goldenMaster:
            caption = "Still life on a table"
            sky(0.1, 0.24); box(0, 860, W, 140, 0.5, 0.2); glow(300, 200, 700, alpha: 0.28)
            fill(oval(520, 905, 430, 34), 0, alpha: 0.5)
            ball(500, 540, 372, light: 0.9, dark: 0.14)
            box(430, 60, 140, 130, 0.62, 0.3); fill(oval(500, 62, 88, 18), 0.8); fill(oval(500, 62, 66, 11), 0.05)
            for (dx, top) in [(-190.0, -20.0), (-60, -90), (90, -70)] {
                line(GeometryBuilder.cubic([p(500, 70), p(500 + dx * 0.2, 20), p(500 + dx, 10), p(500 + dx, top)]), 0.75, 7)
            }
            // Bowl and fruit
            fill(oval(1300, 905, 300, 24), 0, alpha: 0.5)
            for (x, y, r) in [(1200.0, 640.0, 82.0), (1350, 616, 100), (1480, 660, 74)] { ball(x, y, r, light: 0.85, dark: 0.2) }
            fill((0...40).map { let a = Double($0) / 40 * .pi; return p(1318 + cos(a) * 270, 690 + sin(a) * 210) }, 0.92, 0.3)
            ball(1080, 852, 56, light: 0.8, dark: 0.12)

        case .goldenTriangles:
            caption = "Climbing the ridge"
            sky(0.5, 0.94); glow(447, 260, 380); disc(447, 260, 58, 1)
            ridge(640, 110, 0.72, 0.8)
            var edge = [p(0, H)]
            for i in 0...60 { let x = Double(i) / 60 * W; edge.append(p(x, H - x / W * H + (random() - 0.5) * 16)) }
            fill(edge + [p(W, H)], 0.16, 0.03)
            for i in 0..<12 { let x = 260 + Double(i) * 118; line([p(x, H - x / W * H + 34), p(x + 130, H - x / W * H + 150)], 0.42, 4, alpha: 0.4) }
            body(1171, 284, 230, 0.03,
                 limbs: [[(-0.02, 0.48), (0.13, 0.36), (0.13, 0.1)], [(-0.04, 0.48), (-0.09, 0.22), (-0.2, -0.05)],
                         [(0.06, 0.77), (0.17, 0.62), (0.26, 0.66)], [(0.04, 0.77), (0, 0.6), (0.08, 0.5)], [(0.26, 0.74), (0.33, 0.16)]],
                 head: (0.13, 0.91), torso: [(-0.02, 0.8), (0.11, 0.8), (0.04, 0.46), (-0.09, 0.46)])
            fill([p(1130, 98), p(1166, 100), p(1158, 172), p(1112, 168)], 0.03)

        case .harmoniousTriangles:
            caption = "Skier heading down"
            sky(0.3, 0.7); ridge(400, 160, 0.5, 0.7)
            fill([p(0, 0), p(W, H), p(0, H)], 0.98, 0.72)
            for i in 0..<8 { pine(980 + Double(i) * 84, 560 + Double(i) * 56, 250, 0.1 + random() * 0.06) }
            fill([p(0, 0), p(W, H), p(0, H)], 0.98, 0.74)
            line([p(0, 34), p(470, 324)], 0.45, 7); line([p(0, 60), p(440, 332)], 0.45, 7)
            for _ in 0..<44 { let t = random(); disc(470 - t * 330, 280 - t * 205 - random() * 90 * (1 - t * 0.5), 3 + random() * 14, 1, alpha: 0.6) }
            line([p(420, 252), p(620, 376)], 0.02, 9)
            body(505, 308, 230, 0.02,
                 limbs: [[(-0.04, 0.42), (0.13, 0.28), (0.02, 0.02)], [(-0.04, 0.42), (0.16, 0.26), (0.07, -0.02)],
                         [(0.12, 0.66), (0.22, 0.5), (0.34, 0.54)], [(0.34, 0.54), (-0.08, 0.16)]],
                 head: (0.24, 0.79), torso: [(0.08, 0.72), (0.19, 0.67), (0.02, 0.36), (-0.1, 0.42)])

        case .dynamicSymmetry:
            caption = "Dancer on stage"
            sky(0.02, 0.1)
            fill([p(-60, 0), p(60, 0), p(1180, H), p(760, H)], 1, alpha: 0.2, fade: 0.05)
            fill([p(W - 60, 0), p(W + 60, 0), p(860, H), p(440, H)], 1, alpha: 0.2, fade: 0.05)
            box(0, 860, W, 140, 0.22, 0.08); fill(oval(809, 900, 420, 36), 0.9, alpha: 0.4)
            line([p(809, 470), p(1010, 624), p(1210, 748)], 0.95, 42); line([p(1210, 748), p(1270, 776)], 0.95, 24)
            line([p(795, 480), p(600, 622), p(395, 756)], 0.86, 42); line([p(395, 756), p(340, 790)], 0.86, 24)
            fill([p(752, 276), p(862, 276), p(846, 400), p(880, 520), p(738, 520), p(772, 400)], 0.98, 0.75)
            line([p(858, 290), p(1010, 372 - 142), p(1158, 284 - 146)], 0.95, 27); line([p(756, 290), p(610, 236), p(460, 138)], 0.9, 27)
            fill([p(770, 420), p(848, 420), p(1030, 600), p(900, 570), p(809, 610), p(700, 570), p(580, 612)], 0.7, 0.4)
            line([p(809, 280), p(809, 230)], 0.95, 28); fill(oval(809, 198, 42, 53), 0.98); disc(809, 138, 22, 0.35)

        case .diagonal:
            caption = "Shaft of light"
            sky(0.03, 0.09); box(0, 840, W, 160, 0.1, 0.05)
            for i in 0..<7 { line([p(Double(i) * 270, 0), p(Double(i) * 270, 840)], 0.13, 22, alpha: 0.5) }
            fill([p(-60, -40), p(60, -40), p(W, 860), p(W, H), p(1359, H)], 1, alpha: 0.8, fade: 0.4)
            glow(0, 0, 460, alpha: 0.9)
            for _ in 0..<70 { let t = 0.15 + random() * 0.8; disc(t * 1490 + (random() - 0.5) * 120 * t, t * 930, 1.5 + random() * 4, 1, alpha: 0.7) }
            fill([p(985, 905), p(1040, 905), p(1390, 985), p(1240, 990)], 0, alpha: 0.5)
            standing(1003, 916, 400, 0.02)

        case .vanishingPoint:
            caption = "Straight road ahead"
            sky(0.35, 0.96); glow(809, 382, 420, alpha: 0.9)
            box(0, 382, W, 618, 0.55, 0.3)
            fill([p(801, 382), p(817, 382), p(1500, H), p(118, H)], 0.32, 0.1)
            line([p(804, 390), p(180, H)], 0.95, 6); line([p(814, 390), p(1438, H)], 0.95, 6)
            for i in 0..<7 { let a = pow(0.62, Double(i)), b = a * 0.8
                fill([p(809 - 13 * a, 382 + 618 * a), p(809 + 13 * a, 382 + 618 * a), p(809 + 13 * b, 382 + 618 * b), p(809 - 13 * b, 382 + 618 * b)], 0.97) }
            for i in stride(from: 9, through: 0, by: -1) {
                let k = pow(0.68, Double(i)) * 1.15, shade = 0.05 + Double(i) * 0.055
                for side in [-1.0, 1.0] {
                    let x = 809 + side * 760 * k, base = 382 + 330 * k
                    line([p(x, base), p(x, 382 - 190 * k)], shade, 26 * k)
                    for j in 0..<5 { let a = Double(j) * 1.3; disc(x + cos(a) * 80 * k, 382 - 260 * k + sin(a) * 66 * k, 105 * k, shade) }
                }
            }

        case .cross:
            caption = "Alone by the sea"
            sky(0.7, 0.97); box(0, 300, W, 460, 0.6, 0.78); ripples(from: 300, count: 50, 1); box(0, 760, W, 240, 0.9, 0.72)
            line([p(0, 300), p(W, 300)], 0.35, 5)
            fill([p(780, 918), p(838, 918), p(930, 990), p(770, 990)], 0.1, alpha: 0.3)
            standing(809, 930, 790, 0.05)
            fill([p(728, 300), p(890, 300), p(930, 700), p(688, 700)], 0.05)

        case .focalMass:
            caption = "Birds over the lake"
            sky(0.6, 0.95); ridge(800, 60, 0.6, 0.7); box(0, 860, W, 140, 0.82, 0.6)
            let marks = GeometryBuilder.build(.focalMass, in: Self.size).dots
            for (i, d) in marks.enumerated() {
                bird(Double(d.x) + (random() - 0.5) * 22, Double(d.y) + (random() - 0.5) * 22, i < 46 ? 20 + random() * 14 : 22, 0.05)
            }

        case .vArrangement:
            caption = "Deep valley"
            sky(0.72, 0.97); glow(809, 330, 420); ridge(560, 90, 0.78, 0.85)
            for (k, g) in [(0.0, 0.55), (0.5, 0.32), (1.0, 0.1)] {
                for side in [-1.0, 1.0] {
                    var pts = [p(809 + side * 830, H), p(809 + side * 830, 40 + k * 60)]
                    for i in 0...22 {
                        let t = Double(i) / 22, inner = 485 + k * 50
                        pts.append(p(809 + side * (inner * (1 - t) + 26 * k + (random() - 0.5) * 26), 60 * k + t * (760 + k * 210)))
                    }
                    pts.append(p(809 + side * 20, H))
                    fill(pts, g + 0.1, g)
                }
            }
            fill([p(790, 760), p(828, 760), p(900, H), p(718, H)], 0.95, 0.75)
            fill([p(700, H), p(760, 858), p(858, 858), p(918, H)], 0.03)
            standing(809, 866, 210, 0.02)

        case .radial:
            caption = "Flower, straight on"
            sky(0.1, 0.04); glow(809, 500, 700, alpha: 0.22)
            for ring in 0..<3 {
                let k = Double(ring), length = 470 - k * 115, half = 74 - k * 14
                for i in 0..<16 {
                    let a = (Double(i) + k * 0.5) * .pi / 8, ca = cos(a), sa = sin(a)
                    func q(_ along: Double, _ across: Double) -> CGPoint {
                        p(809 + ca * along - sa * across, 500 + sa * along + ca * across)
                    }
                    let shade = 0.6 + k * 0.17 + (i % 2 == 0 ? 0.06 : 0)
                    fill(GeometryBuilder.cubic([q(40, 0), q(length * 0.4, half), q(length * 0.92, half), q(length, 0),
                                                q(length * 0.92, -half), q(length * 0.4, -half), q(40, 0)]), shade)
                    line([q(70, 0), q(length * 0.86, 0)], 0.2, 3, alpha: 0.4)
                }
            }
            ball(809, 500, 92, light: 0.34, dark: 0.03)
            for i in 0..<70 { let r = 84 * (Double(i) / 70).squareRoot(), a = Double(i) * 2.39996; disc(809 + cos(a) * r, 500 + sin(a) * r, 4, 0.75) }

        case .lArrangement:
            caption = "Tree by the water"
            sky(0.6, 0.97); glow(1150, 400, 380); disc(1150, 400, 52, 1); ridge(610, 80, 0.72, 0.8)
            box(0, 640, W, 160, 0.86, 0.6); ripples(from: 640, count: 24, 1)
            var ground = [p(0, H)]
            for i in 0...40 { ground.append(p(Double(i) / 40 * W, 778 + (random() - 0.5) * 16)) }
            fill(ground + [p(W, H)], 0.1, 0.03)
            fill([p(440, 790), p(466, 600), p(468, 300), p(500, 300), p(506, 600), p(538, 790)], 0.04)
            for (dx, dy) in [(-230.0, -190.0), (-150, -290), (40, -330), (190, -240), (270, -130)] {
                line(GeometryBuilder.cubic([p(485, 470), p(485 + dx * 0.2, 400), p(485 + dx * 0.6, 440 + dy * 0.7), p(485 + dx, 440 + dy)]), 0.04, 13)
            }
            for _ in 0..<150 {
                let a = random() * 6.283, r = random().squareRoot()
                disc(500 + cos(a) * r * 320, 215 + sin(a) * r * 175, 14 + random() * 28, 0.03 + random() * 0.09, alpha: 0.88)
            }

        case .compoundCurve:
            caption = "Winding river from above"
            sky(0.24, 0.1)
            for _ in 0..<420 { disc(random() * W, random() * H, 12 + random() * 34, 0.1 + random() * 0.2, alpha: 0.7) }
            let s = GeometryBuilder.build(.compoundCurve, in: Self.size).primary[0]
            let path = [p(Double(s[0].x) + 50, -60)] + s + [p(Double(s.last!.x) - 70, H + 80)]
            line(path, 0.42, 150); line(path, 0.62, 122); line(path, 0.96, 96)
            line(path.map { p(Double($0.x) + 14, Double($0.y)) }, 0.8, 22, alpha: 0.6)
            for _ in 0..<130 {
                let x = random() * W, y = random() * H
                if s.allSatisfy({ hypot(Double($0.x) - x, Double($0.y) - y) > 118 }) {
                    disc(x + 8, y + 10, 26, 0, alpha: 0.4); disc(x, y, 24, 0.36); disc(x - 6, y - 7, 12, 0.55)
                }
            }
            fill(oval(710, 268, 12, 40), 0.05)

        case .pyramid:
            caption = "Family on the hill"
            sky(0.55, 0.96); glow(809, 420, 560); ridge(700, 90, 0.7, 0.78)
            fill([p(0, H), p(0, 900), p(400, 860), p(809, 846), p(1218, 860), p(W, 900), p(W, H)], 0.08, 0.02)
            standing(809, 868, 700)
            line([p(720, 530), p(660, 590)], 0.03, 34); line([p(898, 530), p(958, 590)], 0.03, 34)
            standing(608, 872, 440); standing(1010, 872, 440)
            standing(440, 878, 250); standing(1178, 878, 250)

        case .circular:
            caption = "Plate from above"
            sky(0.2, 0.12)
            for i in 0..<9 { line([p(0, Double(i) * 125 + 20), p(W, Double(i) * 125 + 20)], 0.05, 5) }
            disc(824, 520, 388, 0, alpha: 0.5); disc(809, 500, 380, 0.96); disc(809, 500, 300, 0.86); disc(809, 500, 286, 0.95)
            for i in 0..<7 { let a = Double(i) * 0.898; disc(809 + cos(a) * 172 + 5, 500 + sin(a) * 172 + 8, 66, 0, alpha: 0.25)
                ball(809 + cos(a) * 172, 500 + sin(a) * 172, 64, light: 0.6, dark: 0.14) }
            for i in 0..<9 { let a = Double(i) * 0.698
                fill(GeometryBuilder.cubic([p(809, 500), p(809 + cos(a - 0.5) * 90, 500 + sin(a - 0.5) * 90), p(809 + cos(a - 0.2) * 130, 500 + sin(a - 0.2) * 130),
                                            p(809 + cos(a) * 118, 500 + sin(a) * 118), p(809 + cos(a + 0.2) * 130, 500 + sin(a + 0.2) * 130),
                                            p(809 + cos(a + 0.5) * 90, 500 + sin(a + 0.5) * 90), p(809, 500)]), 0.25 + Double(i % 3) * 0.12) }
            disc(809, 500, 34, 0.96)
            line([p(300, 250), p(300, 780)], 0.85, 20); for dx in [-24.0, -8, 8, 24] { line([p(300 + dx, 190), p(300 + dx, 310)], 0.85, 8) }
            line([p(276, 312), p(324, 312)], 0.85, 16)
            line([p(1318, 470), p(1318, 780)], 0.85, 22); fill([p(1306, 190), p(1344, 260), p(1344, 480), p(1306, 480)], 0.95)

        case .symmetry:
            caption = "Reflection in still water"
            sky(0.5, 0.94)
            func palace(_ up: Double, _ dim: Double) -> [(pts: [CGPoint], g: Double)] {
                var out: [(pts: [CGPoint], g: Double)] = []
                func y(_ v: Double) -> Double { 500 - v * up }
                func block(_ x: Double, _ w: Double, _ b: Double, _ h: Double, _ g: Double) {
                    out.append((pts: [p(x - w / 2, y(b)), p(x + w / 2, y(b)), p(x + w / 2, y(b + h)), p(x - w / 2, y(b + h))], g: g * dim))
                }
                for x in [329.0, 1289] { block(x, 34, 0, 330, 0.92); block(x, 56, 200, 12, 0.6)
                    out.append((pts: [p(x - 26, y(330)), p(x, y(396)), p(x + 26, y(330))], g: 0.7 * dim)) }
                block(809, 800, 0, 34, 0.7); block(809, 640, 34, 180, 0.95); block(809, 210, 34, 226, 1)
                for x in [579.0, 1039] { out.append((pts: oval(x, y(228), 54, 60), g: 0.8 * dim)); block(x, 108, 206, 12, 0.6) }
                out.append((pts: GeometryBuilder.cubic([p(700, y(260)), p(660, y(350)), p(770, y(400)), p(809, y(460)),
                                                        p(848, y(400)), p(958, y(350)), p(918, y(260))]), g: 0.86 * dim))
                for (x, w, h) in [(809.0, 110.0, 170.0), (579, 70, 110), (1039, 70, 110), (679, 50, 100), (939, 50, 100)] {
                    out.append((pts: [p(x - w / 2, y(36)), p(x - w / 2, y(h * 0.7)), p(x, y(h + 20)), p(x + w / 2, y(h * 0.7)), p(x + w / 2, y(36))], g: 0.14))
                }
                return out
            }
            for s in palace(1, 1) { fill(s.pts, s.g) }
            box(0, 500, W, 500, 0.72, 0.28)
            for s in palace(-1, 0.76) { fill(s.pts, s.g) }
            for i in 0..<20 { let y = 520 + Double(i) * 24; line([p(809 - 700, y), p(809 + 700, y)], 0.4, 2, alpha: 0.35) }
            box(0, 494, W, 12, 0.15)

        case .frameInFrame:
            caption = "Through the doorway"
            sky(0.08, 0.02)
            box(388, 200, 842, 600, 0.98, 0.78); glow(809, 420, 520, alpha: 0.8)
            fill([p(388, 640), p(700, 590), p(1000, 600), p(1230, 630), p(1230, 800), p(388, 800)], 0.55, 0.4)
            fill([p(388, 800), p(1230, 800), p(1500, H), p(118, H)], 0.6, 0.12)
            fill([p(0, 0), p(388, 200), p(388, 800), p(0, H)], 0.09, 0.05); fill([p(W, 0), p(1230, 200), p(1230, 800), p(W, H)], 0.14, 0.07)
            line([p(388, 800), p(388, 200), p(1230, 200), p(1230, 800)], 0.3, 14)
            fill([p(780, 796), p(838, 796), p(900, H), p(720, H)], 0.02, alpha: 0.55)
            standing(809, 802, 470, 0.03)

        case .eyeLine:
            caption = "Talking to camera"
            sky(0.3, 0.14)
            for (x, y, r, a) in [(180.0, 260.0, 90.0, 0.3), (360, 520, 60, 0.22), (1370, 230, 110, 0.3), (1500, 540, 70, 0.22), (1220, 480, 44, 0.2)] { disc(x, y, r, 0.9, alpha: a) }
            fill(GeometryBuilder.cubic([p(330, H), p(350, 760), p(560, 760), p(690, 700), p(760, 670), p(858, 670), p(928, 700),
                                        p(1058, 760), p(1268, 760), p(1288, H)]), 0.16, 0.05)
            fill([p(722, 560), p(896, 560), p(910, 716), p(809, 790), p(708, 716)], 0.62, 0.5)
            fill(GeometryBuilder.cubic([p(624, 400), p(590, 120), p(690, 76), p(809, 78), p(930, 76), p(1028, 120), p(994, 400)]), 0.05)
            fill(oval(640, 364, 26, 48), 0.66); fill(oval(978, 364, 26, 48), 0.66)
            fill(GeometryBuilder.cubic([p(650, 300), p(645, 520), p(720, 640), p(809, 644), p(898, 640), p(973, 520), p(968, 300),
                                        p(950, 190), p(870, 180), p(809, 186), p(748, 180), p(668, 190), p(650, 300)]), 0.92, 0.7)
            fill(GeometryBuilder.cubic([p(640, 310), p(660, 150), p(760, 110), p(850, 120), p(940, 130), p(980, 210), p(978, 310),
                                        p(950, 220), p(880, 200), p(800, 214), p(720, 226), p(670, 240), p(640, 310)]), 0.05)
            for x in [735.0, 883] {
                fill(oval(x, 333, 33, 16), 1); disc(x, 333, 14, 0.05); disc(x + 4, 328, 4, 1)
                line(GeometryBuilder.cubic([p(x - 42, 296), p(x - 20, 280), p(x + 20, 280), p(x + 42, 296)]), 0.12, 10)
            }
            line(GeometryBuilder.cubic([p(815, 350), p(822, 400), p(842, 436), p(800, 446)]), 0.45, 6)
            fill(GeometryBuilder.cubic([p(752, 520), p(780, 508), p(840, 508), p(866, 520), p(840, 562), p(780, 562), p(752, 520)]), 0.3)
            line([p(768, 524), p(850, 524)], 0.98, 9)

        case .leadRoom:
            caption = "Runner at speed"
            sky(0.75, 0.95); ridge(500, 80, 0.74, 0.82)
            for _ in 0..<26 { let y = 420 + random() * 230, x = random() * W, l = 200 + random() * 500
                line([p(x, y), p(x + l, y)], 0.4 + random() * 0.3, 4 + random() * 14, alpha: 0.25) }
            box(0, 667, W, 333, 0.36, 0.16)
            for i in 0..<16 { let y = 690 + Double(i) * 20, x = random() * 700; line([p(x, y), p(x + 500 + random() * 500, y)], 0.75, 2 + Double(i) * 0.35, alpha: 0.3) }
            fill(oval(540, 846, 170, 14), 0, alpha: 0.45)
            for i in 1...6 { let k = Double(i); line([p(440 - k * 34, 460 + k * 46), p(250 - k * 40, 460 + k * 46)], 0.1, 6, alpha: 0.4 - k * 0.05) }
            running(515, 838, 520, 0.03)
        }
    }
}
