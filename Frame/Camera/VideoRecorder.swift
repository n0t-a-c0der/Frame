import AVFoundation
import CoreImage

/// Writes processed pictures and sound to a movie file. Used only from the capture queue.
final class VideoRecorder {
    let url: URL
    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private let audio: AVAssetWriterInput?
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let context: CIContext
    private let colorSpace = CGColorSpace(name: CGColorSpace.itur_709) ?? CGColorSpaceCreateDeviceRGB()
    private var startTime: CMTime?

    init(size: CGSize, settings: RecordingSettings, sound: Bool, context: CIContext) throws {
        self.context = context
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("FRAME-\(UUID().uuidString.prefix(8)).mov")
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)

        let width = Int(size.width), height = Int(size.height)
        let rate = settings.codec.bitRate(width: width, height: height, fps: Double(settings.fps))
        video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: settings.codec == .hevc ? AVVideoCodecType.hevc : AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: rate,
                AVVideoExpectedSourceFrameRateKey: settings.fps,
            ],
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ])
        video.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ])
        guard writer.canAdd(video) else { throw CameraError.cannotRecord }
        writer.add(video)

        if sound {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 48_000,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 128_000,
            ])
            input.expectsMediaDataInRealTime = true
            if writer.canAdd(input) {
                writer.add(input)
                audio = input
            } else {
                audio = nil
            }
        } else {
            audio = nil
        }
        guard writer.startWriting() else { throw writer.error ?? CameraError.cannotRecord }
    }

    func append(_ image: CIImage, at time: CMTime) {
        guard writer.status == .writing else { return }
        if startTime == nil {
            writer.startSession(atSourceTime: time)
            startTime = time
        }
        guard video.isReadyForMoreMediaData, let pool = adaptor.pixelBufferPool else { return }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        guard let buffer else { return }
        context.render(image, to: buffer, bounds: image.extent, colorSpace: colorSpace)
        adaptor.append(buffer, withPresentationTime: time)
    }

    func appendSound(_ sample: CMSampleBuffer) {
        guard writer.status == .writing, let startTime, let audio, audio.isReadyForMoreMediaData,
              CMSampleBufferGetPresentationTimeStamp(sample) >= startTime else { return }
        audio.append(sample)
    }

    func finish(_ done: @escaping (Result<URL, Error>) -> Void) {
        guard startTime != nil, writer.status == .writing else {
            let error = writer.error ?? CameraError.cannotRecord
            writer.cancelWriting()
            done(.failure(error))
            return
        }
        video.markAsFinished()
        audio?.markAsFinished()
        writer.finishWriting { [writer, url] in
            if writer.status == .completed {
                done(.success(url))
            } else {
                done(.failure(writer.error ?? CameraError.cannotRecord))
            }
        }
    }
}

enum CameraError: LocalizedError {
    case noCamera, cannotRecord, noPhoto
    var errorDescription: String? {
        switch self {
        case .noCamera: "No camera is available on this device."
        case .noPhoto: "The photo could not be taken. Try again."
        case .cannotRecord: "The video could not be recorded. Check free storage and try again."
        }
    }
}
