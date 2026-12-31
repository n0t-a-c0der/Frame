import AVFoundation

/// Follows one photo from the shutter press until its data is ready.
final class PhotoTaker: NSObject, AVCapturePhotoCaptureDelegate {
    private let onShutter: () -> Void
    private let onDone: (Result<Data, Error>) -> Void
    private var result: Result<Data, Error> = .failure(CameraError.noPhoto)

    init(onShutter: @escaping () -> Void, onDone: @escaping (Result<Data, Error>) -> Void) {
        self.onShutter = onShutter
        self.onDone = onDone
    }

    func photoOutput(_ output: AVCapturePhotoOutput, willCapturePhotoFor resolvedSettings: AVCaptureResolvedPhotoSettings) {
        onShutter()
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let error {
            result = .failure(error)
        } else if let data = photo.fileDataRepresentation() {
            result = .success(data)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        if let error { result = .failure(error) }
        onDone(result)
    }
}
