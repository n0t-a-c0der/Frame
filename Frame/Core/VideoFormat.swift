import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// A recording size as the sensor delivers it, always written wide.
struct VideoSize: Hashable, Comparable, Codable {
    var width: Int
    var height: Int

    var name: String {
        switch (width, height) {
        case (3840, 2160): "4K"
        case (2560, 1440): "1440p"
        case (1920, 1080): "1080p"
        case (1280, 720): "720p"
        default: isFourThirds ? "\(width)×\(height) 4:3" : "\(width)×\(height)"
        }
    }

    var isFourThirds: Bool { width * 3 == height * 4 }
    var isWide: Bool { abs(Double(width) / Double(height) - 16.0 / 9.0) < 0.01 }

    static func < (a: VideoSize, b: VideoSize) -> Bool { a.width * a.height < b.width * b.height }
}

/// Shape of the finished video.
enum AspectOption: String, CaseIterable, Identifiable, Codable {
    case full, vertical, wide, cinema, flat, social, square
    var id: String { rawValue }

    var name: String {
        switch self {
        case .full: "Full"
        case .vertical: "9:16"
        case .wide: "16:9"
        case .cinema: "2.39:1"
        case .flat: "1.85:1"
        case .social: "4:5"
        case .square: "1:1"
        }
    }

    var use: String {
        switch self {
        case .full: "Whole sensor"
        case .vertical: "Reels, Shorts"
        case .wide: "YouTube, TV"
        case .cinema: "Widescreen film"
        case .flat: "Classic film"
        case .social: "Feed posts"
        case .square: "Square posts"
        }
    }

    /// Width divided by height. `nil` keeps the picture as it is.
    var ratio: CGFloat? {
        switch self {
        case .full: nil
        case .vertical: 9.0 / 16.0
        case .wide: 16.0 / 9.0
        case .cinema: 2.39
        case .flat: 1.85
        case .social: 0.8
        case .square: 1
        }
    }

    /// The largest centred area of this shape. Sizes are even, which video encoders need.
    func crop(in s: CGSize) -> CGRect {
        var w = s.width, h = s.height
        if let ratio {
            if w / h > ratio { w = h * ratio } else { h = w / ratio }
        }
        w = (w / 2 + 0.001).rounded(.down) * 2
        h = (h / 2 + 0.001).rounded(.down) * 2
        return CGRect(x: ((s.width - w) / 2).rounded(.down), y: ((s.height - h) / 2).rounded(.down), width: w, height: h)
    }
}

enum VideoCodec: String, CaseIterable, Identifiable, Codable {
    case hevc, h264
    var id: String { rawValue }
    var name: String { self == .hevc ? "HEVC" : "H.264" }
    var use: String { self == .hevc ? "Smaller files" : "Plays everywhere" }

    func bitRate(width: Int, height: Int, fps: Double) -> Int {
        let bits = Double(width * height) * fps * (self == .hevc ? 0.18 : 0.28)
        return Int(min(max(bits, 8_000_000), 140_000_000))
    }
}

struct RecordingSettings: Codable, Equatable {
    var size = VideoSize(width: 1920, height: 1080)
    var fps = 24
    var aspect = AspectOption.full
    var codec = VideoCodec.hevc
    var steady = true
    var sound = true
    var mono = false
}

enum CaptureMode: String, CaseIterable, Identifiable, Codable {
    case photo = "Photo", video = "Video"
    var id: String { rawValue }
}

enum FlashChoice: String, CaseIterable, Identifiable, Codable {
    case off, auto, on
    var id: String { rawValue }
    var name: String { rawValue.capitalized }
    var next: FlashChoice { self == .off ? .auto : self == .auto ? .on : .off }
}

struct PhotoSettings: Codable, Equatable {
    /// `nil` until the person picks one.
    var size: VideoSize?
    var heic = true
    var flash = FlashChoice.off
    /// Seconds to wait before the photo.
    var delay = 0

    /// The size to use from what the camera offers: the one asked for, or else the
    /// smallest of 12 megapixels and up, which is quick and good in low light.
    func pick(from offered: [VideoSize]) -> VideoSize? {
        if let size, offered.contains(size) { return size }
        return offered.first { $0.megapixels >= 12 } ?? offered.last
    }
}

extension VideoSize {
    var megapixels: Int { width * height / 1_000_000 }
}

enum FocusMath {
    /// Turns a tap on the upright picture (0...1, top left origin) into sensor coordinates.
    static func sensorPoint(_ tap: CGPoint, angle: CGFloat, mirrored: Bool) -> CGPoint {
        let x = mirrored ? 1 - tap.x : tap.x, y = tap.y
        switch Int(angle.rounded()) % 360 {
        case 90: return CGPoint(x: y, y: 1 - x)
        case 180: return CGPoint(x: 1 - x, y: 1 - y)
        case 270: return CGPoint(x: 1 - y, y: x)
        default: return CGPoint(x: x, y: y)
        }
    }
}
