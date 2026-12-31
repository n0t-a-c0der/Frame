import CoreImage
import MetalKit
import SwiftUI

/// Draws the processed picture, so the preview matches the recorded video.
struct PreviewView: UIViewRepresentable {
    let camera: CameraEngine

    func makeCoordinator() -> Painter { Painter(store: camera.store, device: camera.metal) }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: camera.metal)
        view.framebufferOnly = false
        view.colorPixelFormat = .bgra8Unorm
        view.preferredFramesPerSecond = 60
        view.isUserInteractionEnabled = false
        view.backgroundColor = .black
        view.delegate = context.coordinator
        camera.attachPreview(view.layer)
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {}

    @MainActor
    final class Painter: NSObject, MTKViewDelegate {
        private let store: FrameStore
        private let queue: MTLCommandQueue?
        private let context: CIContext?
        private let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        private var last: CIImage?

        init(store: FrameStore, device: MTLDevice?) {
            self.store = store
            queue = device?.makeCommandQueue()
            context = device.map { CIContext(mtlDevice: $0, options: [.cacheIntermediates: false]) }
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { last = nil }

        func draw(in view: MTKView) {
            guard let image = store.image, image !== last, let context, image.extent.width > 0,
                  view.drawableSize.width > 0, let drawable = view.currentDrawable,
                  let buffer = queue?.makeCommandBuffer() else { return }
            last = image
            let size = view.drawableSize
            // Fit the whole picture, centred on black.
            let scale = min(size.width / image.extent.width, size.height / image.extent.height)
            let fitted = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            let centred = fitted.transformed(by: CGAffineTransform(translationX: (size.width - fitted.extent.width) / 2,
                                                                   y: (size.height - fitted.extent.height) / 2))
            let area = CGRect(origin: .zero, size: size)
            context.render(centred.composited(over: CIImage(color: .black).cropped(to: area)),
                           to: drawable.texture, commandBuffer: buffer, bounds: area, colorSpace: space)
            buffer.present(drawable)
            buffer.commit()
        }
    }
}
