import CoreImage
import Vision

/// Looks at the live picture about once a second, entirely on the phone.
final class SceneDetector {
    private let queue = DispatchQueue(label: "frame.scene", qos: .utility)
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let lock = NSLock()
    private var busy = false
    private var lastRun = Date.distantPast

    /// Delivered on the main queue.
    var onSignals: ((SceneSignals) -> Void)?

    /// Called for every camera frame. Skips all but the ones it has time for.
    func offer(_ image: CIImage) {
        lock.lock()
        let ready = !busy && Date().timeIntervalSince(lastRun) > 0.7
        if ready { busy = true; lastRun = Date() }
        lock.unlock()
        guard ready else { return }

        // Copy to a small picture first, so the camera gets its buffer back.
        let scale = 640 / max(image.extent.width, image.extent.height, 1)
        let small = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        queue.async { [weak self] in
            guard let self else { return }
            let signals = self.context.createCGImage(small, from: small.extent.integral).map(self.analyse)
            self.lock.lock()
            self.busy = false
            self.lock.unlock()
            if let signals {
                DispatchQueue.main.async { self.onSignals?(signals) }
            }
        }
    }

    private func analyse(_ image: CGImage) -> SceneSignals {
        let classify = VNClassifyImageRequest()
        let faces = VNDetectFaceRectanglesRequest()
        let people = VNDetectHumanRectanglesRequest()
        let animals = VNRecognizeAnimalsRequest()
        let saliency = VNGenerateAttentionBasedSaliencyImageRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        // One at a time, so a request the device lacks does not stop the others.
        let requests: [VNRequest] = [classify, faces, people, animals, saliency]
        for request in requests { try? handler.perform([request]) }

        var signals = SceneSignals()
        for item in classify.results ?? [] where item.confidence > 0.2 {
            signals.labels[item.identifier] = Double(item.confidence)
        }
        signals.faces = (faces.results ?? []).map { topLeft($0.boundingBox) }
        signals.people = (people.results ?? []).map { topLeft($0.boundingBox) }
        signals.animals = (animals.results ?? []).map { topLeft($0.boundingBox) }
        if let spot = saliency.results?.first?.salientObjects?.max(by: { $0.confidence < $1.confidence }) {
            signals.salient = topLeft(spot.boundingBox)
        }
        signals.picture = stats(image)
        return signals
    }

    /// Vision measures from the bottom left. The app measures from the top left.
    private func topLeft(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX, y: 1 - r.maxY, width: r.width, height: r.height)
    }

    private func stats(_ image: CGImage) -> PictureStats {
        let side = 64
        var pixels = [UInt8](repeating: 0, count: side * side)
        let drawn = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let c = CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            c.interpolationQuality = .medium
            c.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return drawn ? PictureStats(gray: pixels, width: side, height: side) : PictureStats()
    }
}
