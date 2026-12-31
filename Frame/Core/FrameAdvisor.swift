import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// What the camera can see right now. Positions run 0...1 from the top left of the picture.
struct SceneSignals {
    var labels: [String: Double] = [:]
    var faces: [CGRect] = []
    var people: [CGRect] = []
    var animals: [CGRect] = []
    /// The area that draws the eye most.
    var salient: CGRect?
    var picture = PictureStats()
}

/// Simple measurements from a small greyscale copy of the picture.
struct PictureStats: Equatable {
    var brightness = 0.5
    /// 0...1. How closely the left half mirrors the right half.
    var symmetry = 0.0
    /// 0...1. Share of edges that run diagonally.
    var diagonal = 0.0

    init() {}

    init(gray: [UInt8], width: Int, height: Int) {
        guard width > 4, height > 4, gray.count >= width * height else { return }
        let n = Double(width * height)
        let mean = gray.prefix(width * height).reduce(0.0) { $0 + Double($1) } / n
        brightness = mean / 255

        var mirror = 0.0, variance = 0.0, diagonalEnergy = 0.0, energy = 0.0
        for y in 0..<height {
            for x in 0..<width {
                let v = Double(gray[y * width + x]) - mean
                mirror += v * (Double(gray[y * width + width - 1 - x]) - mean)
                variance += v * v
                guard x > 0, y > 0, x < width - 1, y < height - 1 else { continue }
                let gx = Double(gray[y * width + x + 1]) - Double(gray[y * width + x - 1])
                let gy = Double(gray[(y + 1) * width + x]) - Double(gray[(y - 1) * width + x])
                let e = gx * gx + gy * gy
                guard e > 400 else { continue }
                energy += e
                // 1 at 45 degrees, 0 for level or upright edges.
                diagonalEnergy += e * abs(2 * gx * gy) / e
            }
        }
        // A flat wall mirrors itself perfectly, so ask for some contrast first.
        symmetry = variance / n > 150 ? max(0, mirror / variance) : 0
        diagonal = energy > 0 ? diagonalEnergy / energy : 0
    }
}

struct FrameAdvice: Equatable {
    var scene: SceneKind
    var frame: FrameID
    var reason: String
}

enum FrameAdvisor {
    /// Words from Apple's on-device image classifier, grouped by scene.
    private static let words: [(SceneKind, [String])] = [
        (.food, ["food", "drink", "plate", "tableware", "dessert", "fruit", "vegetable", "coffee", "bottle"]),
        (.water, ["ocean", "sea", "beach", "river", "lake", "waterfall", "shore", "water_body", "waterways"]),
        (.road, ["road", "path", "trail", "railroad", "street", "bridge", "highway"]),
        (.city, ["building", "skyscraper", "cityscape", "tower", "architecture", "arch"]),
        (.landscape, ["mountain", "hill", "desert", "canyon", "land", "snow", "field", "cloudy", "sunset_sunrise"]),
        (.nature, ["flower", "plant", "tree", "forest", "animal", "bird", "insect", "cat", "dog", "foliage"]),
        (.interior, ["interior_room", "furniture", "corridor", "door", "window", "stairs", "chair", "bed", "kitchen"]),
        (.action, ["sport", "sports_equipment", "running", "cycling", "dancing", "vehicle", "car", "motorcycle"]),
    ]

    static func scene(for s: SceneSignals) -> SceneKind? {
        let biggestFace = s.faces.map { $0.width * $0.height }.max() ?? 0
        if s.faces.count >= 3 || s.people.count >= 3 { return .group }
        if biggestFace > 0.045 { return s.faces.count == 1 && abs(s.faces[0].midX - 0.5) < 0.14 ? .interview : .portrait }
        if !s.faces.isEmpty { return .portrait }

        var best: (SceneKind, Double)?
        for (scene, keys) in words {
            let score = keys.compactMap { s.labels[$0] }.max() ?? 0
            if score > (best?.1 ?? 0.3) { best = (scene, score) }
        }
        if let best, best.0 == .action || s.people.isEmpty && s.animals.isEmpty {
            if s.picture.brightness < 0.13, best.0 != .food { return .night }
            return best.0
        }
        if !s.people.isEmpty { return .portrait }
        if !s.animals.isEmpty { return .nature }
        return s.picture.brightness < 0.13 ? .night : nil
    }

    static func advise(_ s: SceneSignals) -> FrameAdvice? {
        guard let scene = scene(for: s) else {
            if s.picture.symmetry > 0.8 {
                return FrameAdvice(scene: .interior, frame: .symmetry, reason: "Both sides match")
            }
            return nil
        }
        let options = scene.frames
        if s.picture.symmetry > 0.8, options.contains(.symmetry) {
            return FrameAdvice(scene: scene, frame: .symmetry, reason: "Both sides match")
        }
        if s.picture.diagonal > 0.62, scene != .road,
           let slanted = options.first(where: { [.diagonal, .dynamicSymmetry, .goldenTriangles, .goldenZigzag].contains($0) }) {
            return FrameAdvice(scene: scene, frame: slanted, reason: "Strong slanted lines")
        }
        let frame = options[0]
        return FrameAdvice(scene: scene, frame: frame, reason: Composition.of(frame).effect)
    }

    /// The thing to line up: a face's eyes, then a person, an animal, or whatever stands out.
    static func subject(in s: SceneSignals) -> CGPoint? {
        func biggest(_ r: [CGRect]) -> CGRect? { r.max { $0.width * $0.height < $1.width * $1.height } }
        if let f = biggest(s.faces) { return CGPoint(x: f.midX, y: f.minY + f.height * 0.4) }
        if let p = biggest(s.people) { return CGPoint(x: p.midX, y: p.minY + p.height * 0.2) }
        if let a = biggest(s.animals) { return CGPoint(x: a.midX, y: a.midY) }
        return s.salient.map { CGPoint(x: $0.midX, y: $0.midY) }
    }

    /// The flip that brings a strong point of the frame closest to the subject.
    static func bestFlip(for frame: FrameID, subject: CGPoint, size: CGSize) -> FrameFlip {
        let options = [FrameFlip(), FrameFlip(horizontal: true, vertical: false),
                       FrameFlip(horizontal: false, vertical: true), FrameFlip(horizontal: true, vertical: true)]
        let p = CGPoint(x: subject.x * size.width, y: subject.y * size.height)
        // Some frames only make sense the right way up.
        let upright: Set<FrameID> = [.eyeLine, .cross, .pyramid, .lArrangement, .leadRoom, .vArrangement, .vanishingPoint]
        var best = FrameFlip(), bestDistance = CGFloat.greatestFiniteMagnitude
        for flip in options where !(flip.vertical && upright.contains(frame)) {
            for f in GeometryBuilder.build(frame, in: size, flip: flip).focus {
                let d = hypot(f.x - p.x, f.y - p.y)
                if d < bestDistance - 0.5 { bestDistance = d; best = flip }
            }
        }
        return best
    }
}

/// Tells the person which way to turn the phone.
struct AlignmentGuide: Equatable {
    var subject: CGPoint
    var target: CGPoint
    var aligned: Bool
    var hint: String

    /// `mirrored` is true for the front camera, where left and right are swapped on screen.
    init?(subject unit: CGPoint, geometry: FrameGeometry, size: CGSize, mirrored: Bool) {
        let p = CGPoint(x: unit.x * size.width, y: unit.y * size.height)
        guard let t = geometry.focus.min(by: { hypot($0.x - p.x, $0.y - p.y) < hypot($1.x - p.x, $1.y - p.y) }) else { return nil }
        let dx = t.x - p.x, dy = t.y - p.y
        let near = min(size.width, size.height) * 0.07
        subject = p
        target = t
        aligned = hypot(dx, dy) < near
        if aligned {
            hint = "Aligned"
        } else if abs(dx) >= abs(dy) {
            // To move the subject right in the picture, turn the camera left.
            hint = (dx > 0) != mirrored ? "Pan left" : "Pan right"
        } else {
            hint = dy > 0 ? "Tilt up" : "Tilt down"
        }
    }
}
