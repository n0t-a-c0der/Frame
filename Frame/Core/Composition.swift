import Foundation

enum FrameID: String, CaseIterable, Identifiable, Codable {
    case thirds, goldenSection, goldenGrid, goldenMargin
    case spiralSection, goldenSpiral, goldenCircles, spiralCircles, goldenZigzag, goldenMaster
    case goldenTriangles, harmoniousTriangles, dynamicSymmetry, diagonal, vanishingPoint
    case cross, focalMass, vArrangement, radial, lArrangement, compoundCurve, pyramid, circular
    case symmetry, frameInFrame, eyeLine, leadRoom

    var id: String { rawValue }
}

enum FrameFamily: String, CaseIterable, Identifiable {
    case grids = "Grids", golden = "Golden ratio", lines = "Diagonals", shapes = "Shapes", film = "Film framing"
    var id: String { rawValue }
}

struct Composition: Identifiable {
    let id: FrameID
    let name: String
    let family: FrameFamily
    /// What it does to the picture.
    let effect: String
    /// When to reach for it.
    let bestFor: String
    /// How to line the shot up with the frame.
    let howTo: String

    static func of(_ id: FrameID) -> Composition { table[id]! }
    static let table: [FrameID: Composition] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    static let all: [Composition] = [
        // Grids
        .init(id: .thirds, name: "Rule of Thirds", family: .grids,
              effect: "Balanced and natural. The safest start for almost any shot.",
              bestFor: "Travel, landscapes, interviews, everyday moments",
              howTo: "Put the subject on a crossing. Rest the horizon on the upper or lower line."),
        .init(id: .goldenSection, name: "Golden Section", family: .grids,
              effect: "Like thirds, but tighter to the centre. Feels calm and refined.",
              bestFor: "Architecture, portraits, quiet landscapes",
              howTo: "Place the subject on an inner crossing and leave the wide outer areas simple."),
        .init(id: .goldenGrid, name: "Golden Grid", family: .grids,
              effect: "A finer grid that helps you place several things at once.",
              bestFor: "Skylines, city windows, groups of objects",
              howTo: "Main subject on the bright lines, supporting details on the faint ones."),
        .init(id: .goldenMargin, name: "Golden Margin", family: .grids,
              effect: "A clean border that gives the subject room to breathe.",
              bestFor: "Products, food from above, title shots",
              howTo: "Keep everything important inside the centre box and the edges empty."),
        // Golden ratio
        .init(id: .spiralSection, name: "Spiral Section", family: .golden,
              effect: "Blocks that shrink towards one point. Strong sense of scale.",
              bestFor: "Interiors, buildings, small subject in a big space",
              howTo: "Fill the largest block with calm space and put detail in the smallest."),
        .init(id: .goldenSpiral, name: "Golden Spiral", family: .golden,
              effect: "Leads the eye along a curve and lands it on the subject.",
              bestFor: "Portraits, waves, staircases, flowers",
              howTo: "Put the eye or key detail where the spiral ends. Let shapes follow the curve."),
        .init(id: .goldenCircles, name: "Golden Circles", family: .golden,
              effect: "Rounded shapes in pleasing sizes, from large to small.",
              bestFor: "Bubbles, lights, plates and cups, round details",
              howTo: "Match the biggest round shape to the biggest circle, then step down."),
        .init(id: .spiralCircles, name: "Spiral and Circles", family: .golden,
              effect: "Joins flow and roundness. Soft and organic.",
              bestFor: "Close-ups of plants, shells, curled animals",
              howTo: "Trace the main curve on the spiral and keep focus at its centre."),
        .init(id: .goldenZigzag, name: "Golden Zigzag", family: .golden,
              effect: "The spiral drawn in straight lines. Sharp and energetic.",
              bestFor: "Mountains, stairs, modern architecture",
              howTo: "Line hard edges up with the zigzag so they step in towards the subject."),
        .init(id: .goldenMaster, name: "Golden Master", family: .golden,
              effect: "Spiral, circles, grid and diagonals together, for careful setups.",
              bestFor: "Planned shots on a tripod, still life",
              howTo: "Lock the camera off, then move objects until they touch the lines."),
        // Diagonals
        .init(id: .goldenTriangles, name: "Golden Triangles", family: .lines,
              effect: "One rising diagonal splits the frame into matching triangles.",
              bestFor: "Hillsides, bridges, a body leaning or climbing",
              howTo: "Run the main edge along the long line. Put the subject on a crossing."),
        .init(id: .harmoniousTriangles, name: "Harmonious Triangles", family: .lines,
              effect: "A falling diagonal. Feels like descent, speed or release.",
              bestFor: "Skiing, slides, downhill roads, falling light",
              howTo: "Let the movement travel down the long line from the top corner."),
        .init(id: .dynamicSymmetry, name: "Dynamic Symmetry", family: .lines,
              effect: "The painter's armature. Holds a busy frame together.",
              bestFor: "Street scenes, dance, fights, groups in motion",
              howTo: "Match arms, legs and shadows to the diagonals. Faces go on crossings."),
        .init(id: .diagonal, name: "Diagonal", family: .lines,
              effect: "A strong beam across the frame that adds pace.",
              bestFor: "Roads, trains, fences, a shaft of light",
              howTo: "Stand to one side of the line so it runs out from a corner."),
        .init(id: .vanishingPoint, name: "Vanishing Point", family: .lines,
              effect: "Lines meet in the distance and pull the viewer in.",
              bestFor: "Corridors, streets, rails, tunnels, drives",
              howTo: "Stand in the middle and aim so the far point sits where the lines meet."),
        // Shapes
        .init(id: .cross, name: "Cross", family: .shapes,
              effect: "Upright and still. Gives weight to a single subject.",
              bestFor: "Lone figures, trees, towers against a horizon",
              howTo: "Subject on the upright, horizon or shoulders on the bar."),
        .init(id: .focalMass, name: "Focal Mass", family: .shapes,
              effect: "A dense group against empty space.",
              bestFor: "Flocks, crowds, market stalls, scattered objects",
              howTo: "Hold the group inside the ring and let a few drift into the open side."),
        .init(id: .vArrangement, name: "V-Arrangement", family: .shapes,
              effect: "Two sides fall to one point and funnel attention.",
              bestFor: "Valleys, gorges, streets between tall buildings",
              howTo: "Match both slopes to the V and put the subject near its base."),
        .init(id: .radial, name: "Radial", family: .shapes,
              effect: "Energy bursting from the centre.",
              bestFor: "Flowers, wheels, ceilings, fireworks, sun rays",
              howTo: "Aim the exact centre of the pattern at the middle of the star."),
        .init(id: .lArrangement, name: "L-Arrangement", family: .shapes,
              effect: "An upright and a base that hold an open space.",
              bestFor: "Tree and shoreline, person by a wall, landscapes",
              howTo: "Tall subject on the upright, ground on the base, view in the opening."),
        .init(id: .compoundCurve, name: "Compound Curve", family: .shapes,
              effect: "A gentle S that slows the eye down.",
              bestFor: "Rivers, winding roads, paths, a relaxed pose",
              howTo: "Find some height, then let the road or river follow the S."),
        .init(id: .pyramid, name: "Pyramid", family: .shapes,
              effect: "Solid and stable, with a clear peak.",
              bestFor: "Family groups, three people, mountains, monuments",
              howTo: "Tallest person or peak at the top, the others along the base."),
        .init(id: .circular, name: "Circular", family: .shapes,
              effect: "Holds the eye inside the picture.",
              bestFor: "Plates, tables, tunnels, people in a huddle",
              howTo: "Fit the round shape to the circle and keep corners dark or simple."),
        // Film framing
        .init(id: .symmetry, name: "Symmetry", family: .film,
              effect: "Formal, still and striking.",
              bestFor: "Reflections, facades, halls, front-on portraits",
              howTo: "Stand dead centre and match left with right before you roll."),
        .init(id: .frameInFrame, name: "Frame in Frame", family: .film,
              effect: "Depth, and a feeling of looking in.",
              bestFor: "Doorways, windows, arches, car interiors",
              howTo: "Step back until the doorway sits on the frame. Subject in the middle."),
        .init(id: .eyeLine, name: "Eye Line", family: .film,
              effect: "Correct headroom for people on camera.",
              bestFor: "Interviews, vlogs, dialogue, close-ups",
              howTo: "Eyes on the bright line. Keep the top of the head under the faint one."),
        .init(id: .leadRoom, name: "Lead Room", family: .film,
              effect: "Space ahead of the subject, so movement feels free.",
              bestFor: "Walking, running, cars, someone looking off camera",
              howTo: "Subject on the upright line, facing the arrow. Flip it if they face the other way."),
    ]
}

enum SceneKind: String, CaseIterable, Identifiable {
    case portrait, group, interview, landscape, water, city, interior, road, food, nature, action, night
    var id: String { rawValue }

    var name: String {
        switch self {
        case .portrait: "Portrait"
        case .group: "Group"
        case .interview: "Talking to camera"
        case .landscape: "Landscape"
        case .water: "Sea and rivers"
        case .city: "City and buildings"
        case .interior: "Indoors"
        case .road: "Roads and paths"
        case .food: "Food and products"
        case .nature: "Plants and animals"
        case .action: "Action"
        case .night: "Night"
        }
    }

    var symbol: String {
        switch self {
        case .portrait: "person.fill"
        case .group: "person.3.fill"
        case .interview: "person.wave.2.fill"
        case .landscape: "mountain.2.fill"
        case .water: "water.waves"
        case .city: "building.2.fill"
        case .interior: "lamp.floor.fill"
        case .road: "road.lanes"
        case .food: "fork.knife"
        case .nature: "leaf.fill"
        case .action: "figure.run"
        case .night: "moon.fill"
        }
    }

    /// Best frame first.
    var frames: [FrameID] {
        switch self {
        case .portrait: [.goldenSpiral, .thirds, .cross, .goldenSection, .frameInFrame]
        case .group: [.pyramid, .thirds, .circular, .dynamicSymmetry]
        case .interview: [.eyeLine, .thirds, .symmetry, .leadRoom]
        case .landscape: [.thirds, .lArrangement, .vArrangement, .goldenZigzag, .goldenSection]
        case .water: [.compoundCurve, .thirds, .goldenSpiral, .symmetry, .lArrangement]
        case .city: [.goldenGrid, .vanishingPoint, .symmetry, .vArrangement, .dynamicSymmetry]
        case .interior: [.spiralSection, .frameInFrame, .vanishingPoint, .symmetry]
        case .road: [.vanishingPoint, .compoundCurve, .diagonal, .harmoniousTriangles]
        case .food: [.goldenMargin, .circular, .goldenCircles, .goldenMaster]
        case .nature: [.goldenSpiral, .radial, .spiralCircles, .focalMass]
        case .action: [.leadRoom, .dynamicSymmetry, .goldenTriangles, .harmoniousTriangles, .diagonal]
        case .night: [.goldenCircles, .symmetry, .focalMass, .diagonal]
        }
    }

    static func scenes(using frame: FrameID) -> [SceneKind] {
        allCases.filter { $0.frames.contains(frame) }
    }
}
