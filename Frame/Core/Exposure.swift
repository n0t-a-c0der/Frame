import Foundation

/// Fixed steps on the ND dial. Each stop halves the light.
enum NDFilter: Int, CaseIterable, Identifiable {
    case clear = 0, nd2, nd4, nd8, nd16, nd32, nd64
    var id: Int { rawValue }
    var stops: Double { Double(rawValue) }
    var name: String { self == .clear ? "Clear" : "ND\(1 << rawValue)" }

    /// Label for any point on the variable dial, such as "ND8" or "2.5 stops".
    static func label(stops: Double) -> String {
        if stops < 0.05 { return "Clear" }
        if abs(stops - stops.rounded()) < 0.05 { return "ND\(1 << Int(stops.rounded()))" }
        return String(format: "%.1f stops", stops)
    }
}

struct ExposureLimits {
    var minISO: Double
    var maxISO: Double
    var minShutter: Double
    /// Never longer than one frame.
    var maxShutter: Double
}

struct ExposureResult: Equatable {
    var shutter: Double
    var iso: Double
    /// Stops the camera could not reach. Positive means the picture is still too bright.
    var missingStops: Double
}

enum ExposureSolver {
    /// Film look: the shutter stays open for half of each frame.
    static func cinematicShutter(fps: Double) -> Double { 1 / (2 * max(fps, 1)) }

    /// Darkens `light` (shutter × ISO) by `stops`. Lowers ISO first, so motion blur is kept,
    /// and only then shortens the shutter.
    static func solve(light: Double, stops: Double, shutter wanted: Double, limits: ExposureLimits) -> ExposureResult {
        let target = max(light, 1e-9) / pow(2, stops)
        var shutter = clamp(wanted, limits.minShutter, limits.maxShutter)
        let iso = clamp(target / shutter, limits.minISO, limits.maxISO)
        shutter = clamp(target / iso, limits.minShutter, limits.maxShutter)
        return ExposureResult(shutter: shutter, iso: iso, missingStops: log2(shutter * iso / target))
    }

    /// Strength of real glass filter that would let the shutter stay at the film-look speed.
    static func glassStopsNeeded(light: Double, shutter wanted: Double, limits: ExposureLimits) -> Double {
        max(0, log2(wanted * limits.minISO / max(light, 1e-9)))
    }

    static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { min(max(v, lo), hi) }
}
