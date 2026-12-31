import AVFoundation
import CoreImage
import ImageIO
import Photos
import UIKit

/// The most recent picture, passed from the capture queue to the screen.
final class FrameStore {
    private let lock = NSLock()
    private var stored: CIImage?
    var image: CIImage? {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); stored = newValue; lock.unlock() }
    }
}

enum ExposureMode: String, CaseIterable, Identifiable {
    case auto = "Auto", film = "Film", manual = "Manual"
    var id: String { rawValue }
}

/// A filter that darkens only the top of the picture, for bright skies.
enum GradFilter: String, CaseIterable, Identifiable {
    case off = "Off", soft = "Soft", hard = "Hard"
    var id: String { rawValue }
}

struct Lens: Identifiable, Equatable {
    let device: AVCaptureDevice
    let label: String
    var id: String { device.uniqueID }
}

final class CameraEngine: NSObject, ObservableObject {
    enum Status { case idle, running, denied, failed(String) }

    // Shown on screen. Changed on the main queue only.
    @Published private(set) var status = Status.idle
    @Published private(set) var isRecording = false
    @Published private(set) var isSaving = false
    @Published private(set) var recordingStart: Date?
    @Published private(set) var lenses: [Lens] = []
    @Published private(set) var lensID = ""
    @Published private(set) var isFront = false
    @Published private(set) var sizes: [VideoSize] = []
    @Published private(set) var rates: [Int] = []
    @Published private(set) var pictureSize = CGSize(width: 1080, height: 1920)
    @Published private(set) var zoom: CGFloat = 1
    @Published private(set) var liveShutter = 1.0 / 48
    @Published private(set) var liveISO = 100.0
    @Published private(set) var limits = ExposureLimits(minISO: 34, maxISO: 3200, minShutter: 1 / 8000, maxShutter: 1.0 / 24)
    /// How much too bright the picture still is, when the camera has run out of range.
    @Published private(set) var missingStops = 0.0
    /// Strength of real glass ND that would keep the film-look shutter.
    @Published private(set) var glassStops = 0.0
    @Published private(set) var settings = RecordingSettings()
    @Published var message: String?
    @Published var unsavedFile: URL?

    @Published private(set) var mode = CaptureMode.photo
    @Published private(set) var photo = PhotoSettings()
    @Published private(set) var photoSizes: [VideoSize] = []
    @Published private(set) var hasFlash = false
    @Published private(set) var isTakingPhoto = false
    /// Seconds left on the self-timer.
    @Published private(set) var countdown: Int?
    /// Goes up at the moment each photo is taken, so the screen can blink.
    @Published private(set) var shutterCount = 0
    /// Size of the live picture from the camera, always wide.
    @Published private var sourceSize = VideoSize(width: 1920, height: 1440)

    @Published private(set) var exposureMode = ExposureMode.auto
    @Published private(set) var ndStops = 0.0
    @Published private(set) var grad = GradFilter.off
    @Published private(set) var manualShutter = 1.0 / 48
    @Published private(set) var manualISO = 100.0

    let store = FrameStore()
    let detector = SceneDetector()
    let metal = MTLCreateSystemDefaultDevice()

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "frame.session")
    private let captureQueue = DispatchQueue(label: "frame.capture", qos: .userInitiated)
    private let videoOutput = AVCaptureVideoDataOutput()
    private let audioOutput = AVCaptureAudioDataOutput()
    private let photoOutput = AVCapturePhotoOutput()
    private let photoQueue = DispatchQueue(label: "frame.photo", qos: .userInitiated)
    private lazy var context: CIContext = metal.map { CIContext(mtlDevice: $0, options: [.cacheIntermediates: false]) } ?? CIContext()

    // Session queue only.
    private var device: AVCaptureDevice?
    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private var configured = false
    private var sessionMode = CaptureMode.photo
    private var sessionPhoto = PhotoSettings()
    private var activeTaker: PhotoTaker?

    // Capture queue only.
    private var recorder: VideoRecorder?
    private var wantsRecording = false
    private var look = Look()
    private var lastSize = CGSize.zero

    // Main queue only.
    private weak var previewLayer: CALayer?
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var rotationWatch: NSKeyValueObservation?
    @Published private var angle: CGFloat = 90
    private var readout: Timer?
    private var meteredLight: Double?
    private var delayTimer: Timer?
    private var watching: [NSObjectProtocol] = []

    /// Everything the capture queue needs to draw one picture.
    private struct Look {
        var settings = RecordingSettings()
        var grad = GradFilter.off
        var sound = false
    }

    // MARK: - Start and stop

    static var cameraAccess: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .video) }

    /// Asks for the camera, then the microphone, then starts.
    func requestAccessAndStart() {
        AVCaptureDevice.requestAccess(for: .video) { [weak self] allowed in
            guard allowed else {
                DispatchQueue.main.async { self?.status = .denied }
                return
            }
            AVCaptureDevice.requestAccess(for: .audio) { _ in
                DispatchQueue.main.async { self?.start() }
            }
        }
    }

    func start() {
        guard Self.cameraAccess == .authorized else {
            if Self.cameraAccess != .notDetermined { status = .denied }
            return
        }
        if settings.sound, AVCaptureDevice.authorizationStatus(for: .audio) != .authorized { settings.sound = false }
        pushLook()
        let wanted = settings, mode = mode, photo = photo
        sessionQueue.async { [self] in
            sessionMode = mode
            sessionPhoto = photo
            if !configured { configure(wanted) }
            guard configured else { return }
            if !session.isRunning { session.startRunning() }
            DispatchQueue.main.async { self.status = .running }
        }
        if watching.isEmpty { watchForProblems() }
        if readout == nil {
            readout = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.updateReadout() }
        }
    }

    func pause() {
        cancelDelay()
        stopRecording()
        readout?.invalidate()
        readout = nil
        // Queued behind the end of the recording, so the last frames are kept.
        captureQueue.async { [self] in
            sessionQueue.async { if self.session.isRunning { self.session.stopRunning() } }
        }
    }

    private func watchForProblems() {
        let centre = NotificationCenter.default
        watching = [
            centre.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: .main) { [weak self] _ in
                self?.stopRecording()
            },
            centre.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: .main) { [weak self] _ in
                guard let self else { return }
                self.stopRecording()
                self.message = "The camera restarted after a problem."
                self.sessionQueue.async { if !self.session.isRunning { self.session.startRunning() } }
            },
        ]
    }

    // MARK: - Session (session queue)

    private func configure(_ wanted: RecordingSettings) {
        guard let camera = Self.cameras(.back).first(where: { $0.deviceType == .builtInWideAngleCamera })
                ?? Self.cameras(.back).first ?? Self.cameras(.front).first else {
            DispatchQueue.main.async { self.status = .failed(CameraError.noCamera.localizedDescription) }
            return
        }
        session.beginConfiguration()
        session.sessionPreset = .inputPriority
        session.automaticallyConfiguresCaptureDeviceForWideColor = false

        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: captureQueue)
        if session.canAddOutput(videoOutput) { session.addOutput(videoOutput) }
        photoOutput.maxPhotoQualityPrioritization = .quality
        if session.canAddOutput(photoOutput) { session.addOutput(photoOutput) }

        if AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
           let mic = AVCaptureDevice.default(for: .audio), let input = try? AVCaptureDeviceInput(device: mic),
           session.canAddInput(input) {
            session.addInput(input)
            audioInput = input
            audioOutput.setSampleBufferDelegate(self, queue: captureQueue)
            if session.canAddOutput(audioOutput) { session.addOutput(audioOutput) }
        }
        let ok = attach(camera, wanted)
        session.commitConfiguration()
        configured = ok
        if !ok { DispatchQueue.main.async { self.status = .failed(CameraError.noCamera.localizedDescription) } }
    }

    /// Swaps in a camera and its format. Call between begin and commit.
    @discardableResult
    private func attach(_ camera: AVCaptureDevice, _ wanted: RecordingSettings) -> Bool {
        guard let input = try? AVCaptureDeviceInput(device: camera) else { return false }
        let previous = videoInput
        if let previous { session.removeInput(previous) }
        guard session.canAddInput(input) else {
            if let previous { session.addInput(previous) }
            return false
        }
        session.addInput(input)
        videoInput = input
        device = camera
        applyFormat(wanted)

        let front = camera.position == .front
        let lenses = Self.lenses(at: camera.position)
        let flash = camera.hasFlash
        DispatchQueue.main.async { [self] in
            isFront = front
            hasFlash = flash
            self.lenses = lenses
            lensID = camera.uniqueID
            zoom = 1
            followRotation(of: camera)
            meteredLight = nil
            if exposureMode == .film { meterAgain() } else { applyExposure() }
        }
        return true
    }

    private func applyFormat(_ wanted: RecordingSettings) {
        guard let device else { return }
        var chosen = wanted
        let sizes = Self.sizes(of: device)
        if !sizes.contains(chosen.size) {
            chosen.size = sizes.last(where: { $0 < chosen.size }) ?? sizes.first ?? chosen.size
        }
        let rates = Self.rates(of: device, size: chosen.size)
        if !rates.contains(chosen.fps) {
            chosen.fps = rates.last(where: { $0 < chosen.fps }) ?? rates.first ?? 30
        }
        let stills = sessionMode == .photo
        let best = stills ? Self.photoFormat(of: device) : Self.formats(of: device, size: chosen.size, fps: chosen.fps).first
        if let format = best, (try? device.lockForConfiguration()) != nil {
            device.activeFormat = format
            if !stills {
                let frame = CMTime(value: 1, timescale: CMTimeScale(chosen.fps))
                device.activeVideoMinFrameDuration = frame
                device.activeVideoMaxFrameDuration = frame
            }
            if stills, format.supportedColorSpaces.contains(.P3_D65) {
                device.activeColorSpace = .P3_D65
            } else if format.supportedColorSpaces.contains(.sRGB) {
                device.activeColorSpace = .sRGB
            }
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) { device.whiteBalanceMode = .continuousAutoWhiteBalance }
            device.videoZoomFactor = max(1, device.minAvailableVideoZoomFactor)
            device.unlockForConfiguration()
        }
        prepareConnection(steady: chosen.steady && !stills)
        let photoSizes = Self.photoSizes(of: device.activeFormat)
        applyPhotoSize()
        let source = Self.dimensions(device.activeFormat)

        let f = device.activeFormat
        let limits = ExposureLimits(minISO: Double(f.minISO), maxISO: Double(f.maxISO),
                                    minShutter: f.minExposureDuration.seconds,
                                    maxShutter: min(f.maxExposureDuration.seconds, stills ? 0.25 : 1 / Double(chosen.fps)))
        DispatchQueue.main.async { [self] in
            self.sizes = sizes
            self.rates = rates
            self.limits = limits
            sourceSize = source
            if stills { self.photoSizes = photoSizes }
            settings.size = chosen.size
            settings.fps = chosen.fps
            zoom = 1
            pushLook()
        }
    }

    private func prepareConnection(steady: Bool) {
        guard let connection = videoOutput.connection(with: .video), let device else { return }
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = device.position == .front
        }
        if connection.isVideoStabilizationSupported {
            connection.preferredVideoStabilizationMode = steady ? .auto : .off
        }
    }

    private static func cameras(_ position: AVCaptureDevice.Position) -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInUltraWideCamera, .builtInWideAngleCamera, .builtInTelephotoCamera],
                                         mediaType: .video, position: position).devices
    }

    private static func lenses(at position: AVCaptureDevice.Position) -> [Lens] {
        let all = cameras(position)
        func reach(_ d: AVCaptureDevice) -> Double { 1 / tan(Double(d.formats.first?.videoFieldOfView ?? 60) * .pi / 360) }
        let wide = all.first { $0.deviceType == .builtInWideAngleCamera }.map(reach) ?? 1
        return all.sorted { reach($0) < reach($1) }.map { d in
            let x = reach(d) / wide
            let rounded = x < 0.95 ? "0.5" : String(format: "%.0f", x)
            return Lens(device: d, label: "\(rounded)×")
        }
    }

    // MARK: Formats

    private static func photoSizes(of format: AVCaptureDevice.Format) -> [VideoSize] {
        format.supportedMaxPhotoDimensions.map { VideoSize(width: Int($0.width), height: Int($0.height)) }.sorted()
    }

    /// The whole 4:3 sensor, with the largest photos it can give and the lightest live picture.
    private static func photoFormat(of device: AVCaptureDevice) -> AVCaptureDevice.Format? {
        let whole = usable(device).filter { dimensions($0).isFourThirds && dimensions($0).height >= 1080 }
        let all = whole.isEmpty ? usable(device) : whole
        func pixels(_ f: AVCaptureDevice.Format) -> Int { photoSizes(of: f).last.map { $0.width * $0.height } ?? 0 }
        let most = all.map(pixels).max() ?? 0
        return all.filter { pixels($0) == most }.min { dimensions($0) < dimensions($1) }
    }

    private func applyPhotoSize() {
        guard let device, let size = sessionPhoto.pick(from: Self.photoSizes(of: device.activeFormat)) else { return }
        photoOutput.maxPhotoDimensions = CMVideoDimensions(width: Int32(size.width), height: Int32(size.height))
    }

    private static func dimensions(_ f: AVCaptureDevice.Format) -> VideoSize {
        let d = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
        return VideoSize(width: Int(d.width), height: Int(d.height))
    }

    /// Ordinary 8-bit video formats, which every step of the pipeline handles.
    private static func usable(_ device: AVCaptureDevice) -> [AVCaptureDevice.Format] {
        device.formats.filter {
            let type = CMFormatDescriptionGetMediaSubType($0.formatDescription)
            return type == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange || type == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        }
    }

    private static func sizes(of device: AVCaptureDevice) -> [VideoSize] {
        Array(Set(usable(device).map(dimensions).filter {
            $0.height >= 720 && $0.width <= 4096 && ($0.isWide || $0.isFourThirds)
        })).sorted()
    }

    private static func rates(of device: AVCaptureDevice, size: VideoSize) -> [Int] {
        // Every frame is processed live, so very fast rates stay with smaller pictures.
        let top = size.width > 1920 ? 60 : 120
        return [24, 25, 30, 48, 50, 60, 100, 120].filter { $0 <= top && !formats(of: device, size: size, fps: $0).isEmpty }
    }

    private static func formats(of device: AVCaptureDevice, size: VideoSize, fps: Int) -> [AVCaptureDevice.Format] {
        usable(device).filter { f in
            dimensions(f) == size && f.videoSupportedFrameRateRanges.contains {
                $0.minFrameRate <= Double(fps) + 0.01 && $0.maxFrameRate >= Double(fps) - 0.01
            }
        }
        .sorted { !$0.isVideoBinned && $1.isVideoBinned }
    }

    // MARK: - Choices made on screen (main queue)

    func apply(_ new: RecordingSettings) {
        guard !isRecording else { return }
        var new = new
        if new.sound, AVCaptureDevice.authorizationStatus(for: .audio) != .authorized {
            new.sound = false
            message = "Turn on the microphone for FRAME in Settings to record sound."
        }
        let old = settings
        settings = new
        pushLook()
        guard configuredOnMain, mode == .video, old.size != new.size || old.fps != new.fps || old.steady != new.steady else { return }
        sessionQueue.async { [self] in
            session.beginConfiguration()
            applyFormat(new)
            session.commitConfiguration()
            DispatchQueue.main.async {
                self.updateAngle()
                self.applyExposure()
            }
        }
    }

    /// Saved choices, put back before the camera starts.
    func restore(mode: CaptureMode, photo: PhotoSettings) {
        self.mode = mode
        self.photo = photo
    }

    func setMode(_ new: CaptureMode) {
        guard new != mode, !isRecording, !isTakingPhoto else { return }
        cancelDelay()
        mode = new
        // Film speed only means something for moving pictures.
        if new == .photo, exposureMode == .film { exposureMode = .auto }
        guard configuredOnMain else { return }
        let wanted = settings
        sessionQueue.async { [self] in
            sessionMode = new
            session.beginConfiguration()
            applyFormat(wanted)
            session.commitConfiguration()
            DispatchQueue.main.async {
                self.updateAngle()
                self.applyExposure()
            }
        }
    }

    func apply(_ new: PhotoSettings) {
        photo = new
        sessionQueue.async { [self] in
            sessionPhoto = new
            if configured, sessionMode == .photo { applyPhotoSize() }
        }
    }

    /// Size of the finished photo after cropping, as the phone is held.
    var photoOutputSize: CGSize {
        guard let size = photo.pick(from: photoSizes) else { return .zero }
        let w = CGFloat(size.width), h = CGFloat(size.height)
        return settings.aspect.crop(in: isUpright ? CGSize(width: h, height: w) : CGSize(width: w, height: h)).size
    }

    private var configuredOnMain: Bool { if case .running = status { return true } else { return false } }

    func use(_ lens: Lens) {
        guard !isRecording, lens.id != lensID else { return }
        change(to: lens.device)
    }

    func switchSide() {
        guard !isRecording else { return }
        let cameras = Self.cameras(isFront ? .back : .front)
        if let next = cameras.first(where: { $0.deviceType == .builtInWideAngleCamera }) ?? cameras.first { change(to: next) }
    }

    private func change(to camera: AVCaptureDevice) {
        let wanted = settings
        sessionQueue.async { [self] in
            session.beginConfiguration()
            attach(camera, wanted)
            session.commitConfiguration()
        }
    }

    func setZoom(_ value: CGFloat) {
        withDevice { device in
            let v = min(max(value, device.minAvailableVideoZoomFactor), min(device.maxAvailableVideoZoomFactor, 10))
            device.videoZoomFactor = v
            DispatchQueue.main.async { self.zoom = v }
        }
    }

    /// `tap` runs 0...1 across the visible picture.
    func focus(at tap: CGPoint) {
        let full = CGSize(width: pictureFull.width, height: pictureFull.height)
        let crop = settings.aspect.crop(in: full)
        let unit = CGPoint(x: (crop.minX + tap.x * crop.width) / full.width, y: (crop.minY + tap.y * crop.height) / full.height)
        let point = FocusMath.sensorPoint(unit, angle: angle, mirrored: isFront)
        let auto = exposureMode == .auto
        withDevice { device in
            if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.autoFocus) {
                device.focusPointOfInterest = point
                device.focusMode = .autoFocus
            }
            if auto, device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposurePointOfInterest = point
                device.exposureMode = .continuousAutoExposure
            }
        }
    }

    /// True when the phone is held upright.
    var isUpright: Bool { Int(angle) % 180 != 0 }

    /// Sensor picture before the aspect crop, upright.
    private var pictureFull: CGSize {
        let w = CGFloat(sourceSize.width), h = CGFloat(sourceSize.height)
        return Int(angle) % 180 == 0 ? CGSize(width: w, height: h) : CGSize(width: h, height: w)
    }

    private func withDevice(_ work: @escaping (AVCaptureDevice) -> Void) {
        sessionQueue.async { [self] in
            guard let device, (try? device.lockForConfiguration()) != nil else { return }
            work(device)
            device.unlockForConfiguration()
        }
    }

    // MARK: - Light: exposure and ND. All of this works while recording.

    func setND(_ stops: Double) {
        ndStops = min(max(stops, 0), 6)
        applyExposure()
    }

    func setGrad(_ new: GradFilter) {
        grad = new
        pushLook()
    }

    func setExposureMode(_ mode: ExposureMode) {
        guard mode != exposureMode else { return }
        // Keep the brightness the camera had, before the ND was applied.
        let light = liveShutter * liveISO * pow(2, ndStops)
        let wasAuto = exposureMode == .auto
        exposureMode = mode
        if wasAuto || meteredLight == nil { meteredLight = light }
        if mode == .manual {
            let start = ExposureSolver.solve(light: meteredLight ?? light, stops: 0, shutter: manualShutter, limits: limits)
            manualShutter = start.shutter
            manualISO = start.iso
        }
        applyExposure()
    }

    func setManual(shutter: Double? = nil, iso: Double? = nil) {
        if let shutter { manualShutter = ExposureSolver.clamp(shutter, limits.minShutter, limits.maxShutter) }
        if let iso { manualISO = ExposureSolver.clamp(iso, limits.minISO, limits.maxISO) }
        applyExposure()
    }

    /// Film mode holds one brightness. This reads the scene afresh.
    func meterAgain() {
        withDevice { device in
            guard device.isExposureModeSupported(.continuousAutoExposure) else { return }
            device.setExposureTargetBias(0, completionHandler: nil)
            device.exposureMode = .continuousAutoExposure
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [self] in
            sessionQueue.async { [self] in
                guard let device else { return }
                let light = device.exposureDuration.seconds * Double(device.iso)
                DispatchQueue.main.async {
                    self.meteredLight = light
                    self.applyExposure()
                }
            }
        }
    }

    private func applyExposure() {
        let nd = ndStops
        let film = ExposureSolver.cinematicShutter(fps: Double(settings.fps))
        switch exposureMode {
        case .auto:
            missingStops = 0
            withDevice { device in
                if device.isExposureModeSupported(.continuousAutoExposure), device.exposureMode != .continuousAutoExposure {
                    device.exposureMode = .continuousAutoExposure
                }
                device.setExposureTargetBias(max(Float(-nd), device.minExposureTargetBias), completionHandler: nil)
            }
        case .film, .manual:
            let light = exposureMode == .manual ? manualShutter * manualISO : (meteredLight ?? liveShutter * liveISO)
            let result = ExposureSolver.solve(light: light, stops: nd, shutter: exposureMode == .manual ? manualShutter : film, limits: limits)
            missingStops = result.missingStops
            withDevice { device in
                guard device.isExposureModeSupported(.custom) else { return }
                // The camera may have changed since this was worked out, so check its range again.
                let f = device.activeFormat
                let seconds = ExposureSolver.clamp(result.shutter, f.minExposureDuration.seconds, f.maxExposureDuration.seconds)
                var duration = CMTime(seconds: seconds, preferredTimescale: 1_000_000_000)
                duration = CMTimeClampToRange(duration, range: CMTimeRange(start: f.minExposureDuration, end: f.maxExposureDuration))
                device.setExposureModeCustom(duration: duration, iso: min(max(Float(result.iso), f.minISO), f.maxISO), completionHandler: nil)
            }
        }
    }

    private func updateReadout() {
        sessionQueue.async { [self] in
            guard let device else { return }
            let shutter = device.exposureDuration.seconds, iso = Double(device.iso)
            DispatchQueue.main.async { [self] in
                guard shutter.isFinite, shutter > 0 else { return }
                liveShutter = shutter
                liveISO = iso
                glassStops = ExposureSolver.glassStopsNeeded(
                    light: shutter * iso, shutter: ExposureSolver.cinematicShutter(fps: Double(settings.fps)), limits: limits)
            }
        }
    }

    // MARK: - Rotation

    func attachPreview(_ layer: CALayer) {
        previewLayer = layer
        let id = lensID
        if let camera = lenses.first(where: { $0.id == id })?.device { followRotation(of: camera) }
    }

    private func followRotation(of camera: AVCaptureDevice) {
        let coordinator = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: previewLayer)
        rotation = coordinator
        rotationWatch = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.updateAngle() }
        }
    }

    private func updateAngle() {
        // A movie file has one fixed shape, so hold the angle until recording ends.
        guard !isRecording, let rotation else { return }
        let new = rotation.videoRotationAngleForHorizonLevelPreview
        angle = new
        sessionQueue.async { [self] in
            guard let connection = videoOutput.connection(with: .video), connection.isVideoRotationAngleSupported(new) else { return }
            if connection.videoRotationAngle != new { connection.videoRotationAngle = new }
        }
    }

    // MARK: - Recording

    /// The big button: takes a photo, or starts and stops a video.
    func pressShutter() {
        if mode == .photo { startPhoto() } else { toggleRecording() }
    }

    func toggleRecording() { isRecording ? stopRecording() : startRecording() }

    private func startPhoto() {
        if countdown != nil { cancelDelay(); return }
        guard configuredOnMain, !isTakingPhoto else { return }
        guard photo.delay > 0 else { takePhoto(); return }
        countdown = photo.delay
        delayTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, let left = self.countdown else { return }
            if left > 1 {
                self.countdown = left - 1
            } else {
                self.cancelDelay()
                self.takePhoto()
            }
        }
    }

    private func cancelDelay() {
        delayTimer?.invalidate()
        delayTimer = nil
        countdown = nil
    }

    private func takePhoto() {
        isTakingPhoto = true
        let look = Look(settings: settings, grad: grad, sound: false)
        let choice = photo, angle = angle, front = isFront, auto = exposureMode == .auto
        sessionQueue.async { [self] in
            guard session.isRunning, let connection = photoOutput.connection(with: .video) else {
                DispatchQueue.main.async { self.photoFinished(.failure(CameraError.noPhoto)) }
                return
            }
            if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = front
            }
            let heic = choice.heic && photoOutput.availablePhotoCodecTypes.contains(.hevc)
            let request = AVCapturePhotoSettings(format: [AVVideoCodecKey: heic ? AVVideoCodecType.hevc : AVVideoCodecType.jpeg])
            request.maxPhotoDimensions = photoOutput.maxPhotoDimensions
            // With shutter and ISO set by hand, anything but speed lets the system change them.
            request.photoQualityPrioritization = auto ? .balanced : .speed
            let flash: AVCaptureDevice.FlashMode = choice.flash == .on ? .on : choice.flash == .auto ? .auto : .off
            request.flashMode = auto && photoOutput.supportedFlashModes.contains(flash) ? flash : .off

            let taker = PhotoTaker(onShutter: {
                DispatchQueue.main.async { self.shutterCount += 1 }
            }, onDone: { result in
                self.photoQueue.async {
                    let finished = result.flatMap { data in Result { try self.finishPhoto(data, look: look, heic: heic) } }
                    DispatchQueue.main.async { self.photoFinished(finished) }
                }
                self.sessionQueue.async { self.activeTaker = nil }
            })
            activeTaker = taker
            photoOutput.capturePhoto(with: request, delegate: taker)
        }
    }

    /// Applies the shape, sky filter and black and white. With none of those, the camera's own file is kept untouched.
    private func finishPhoto(_ data: Data, look: Look, heic: Bool) throws -> Data {
        guard look.settings.aspect != .full || look.grad != .off || look.settings.mono else { return data }
        guard let source = CIImage(data: data, options: [.applyOrientationProperty: true]) else { throw CameraError.noPhoto }
        var details = source.properties
        // The picture is already upright, so viewers must not turn it again.
        details[kCGImagePropertyOrientation as String] = 1
        if var tiff = details[kCGImagePropertyTIFFDictionary as String] as? [String: Any] {
            tiff[kCGImagePropertyTIFFOrientation as String] = 1
            details[kCGImagePropertyTIFFDictionary as String] = tiff
        }
        let image = develop(source, look).settingProperties(details)
        let space = source.colorSpace ?? CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        let quality = [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.95]
        let made = heic ? context.heifRepresentation(of: image, format: .RGBA8, colorSpace: space, options: quality)
            : context.jpegRepresentation(of: image, colorSpace: space, options: quality)
        guard let made else { throw CameraError.noPhoto }
        return made
    }

    private func photoFinished(_ result: Result<Data, Error>) {
        isTakingPhoto = false
        switch result {
        case .failure(let error):
            message = error.localizedDescription
        case .success(let data):
            addToPhotos({ request in
                request.addResource(with: .photo, data: data, options: nil)
            }, failed: {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("FRAME-\(UUID().uuidString.prefix(8)).\(self.photo.heic ? "heic" : "jpg")")
                if (try? data.write(to: url)) != nil { self.unsavedFile = url }
            })
        }
    }

    private func startRecording() {
        guard configuredOnMain, mode == .video, !isRecording, !isSaving else { return }
        isRecording = true
        recordingStart = Date()
        captureQueue.async { self.wantsRecording = true }
    }

    func stopRecording() {
        guard isRecording else { return }
        isRecording = false
        recordingStart = nil
        isSaving = true
        captureQueue.async { [self] in
            wantsRecording = false
            guard let finished = recorder else {
                DispatchQueue.main.async { self.isSaving = false }
                return
            }
            recorder = nil
            finished.finish { result in
                DispatchQueue.main.async { self.finished(result) }
            }
        }
        updateAngle()
    }

    private func finished(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            isSaving = false
            message = error.localizedDescription
        case .success(let url):
            save(url)
        }
    }

    private func save(_ url: URL) {
        addToPhotos({ request in
            let options = PHAssetResourceCreationOptions()
            options.shouldMoveFile = true
            request.addResource(with: .video, fileURL: url, options: options)
        }, failed: { self.unsavedFile = url })
    }

    /// `failed` runs on the main queue, so the shot can be offered another way.
    private func addToPhotos(_ add: @escaping (PHAssetCreationRequest) -> Void, failed: @escaping () -> Void) {
        @Sendable func finish(_ ok: Bool) {
            DispatchQueue.main.async {
                self.isSaving = false
                if ok { self.message = "Saved to Photos" } else { failed() }
            }
        }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { access in
            guard access == .authorized || access == .limited else { finish(false); return }
            PHPhotoLibrary.shared().performChanges({
                add(PHAssetCreationRequest.forAsset())
            }, completionHandler: { ok, _ in finish(ok) })
        }
    }

    private func recordingFailed(_ error: Error) {
        DispatchQueue.main.async { [self] in
            isRecording = false
            recordingStart = nil
            message = error.localizedDescription
        }
    }

    private func pushLook() {
        let new = Look(settings: settings, grad: grad, sound: settings.sound)
        captureQueue.async { self.look = new }
    }
}

// MARK: - Every camera frame (capture queue)

extension CameraEngine: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === audioOutput {
            recorder?.appendSound(sample)
            return
        }
        guard let buffer = CMSampleBufferGetImageBuffer(sample) else { return }
        let picture = develop(CIImage(cvPixelBuffer: buffer), look)
        store.image = picture
        detector.offer(picture)

        if picture.extent.size != lastSize {
            lastSize = picture.extent.size
            let size = lastSize
            DispatchQueue.main.async { self.pictureSize = size }
        }

        guard wantsRecording else { return }
        if recorder == nil {
            do {
                recorder = try VideoRecorder(size: picture.extent.size, settings: look.settings,
                                             sound: look.sound && audioInput != nil, context: context)
            } catch {
                wantsRecording = false
                recordingFailed(error)
                return
            }
        }
        recorder?.append(picture, at: CMSampleBufferGetPresentationTimeStamp(sample))
    }

    /// Crop, graduated ND and black and white. The composition lines are never drawn here,
    /// so they do not end up in photos or videos.
    private func develop(_ source: CIImage, _ look: Look) -> CIImage {
        let crop = look.settings.aspect.crop(in: source.extent.size)
        var image = source
            .cropped(to: crop.offsetBy(dx: source.extent.minX, dy: source.extent.minY))
            .transformed(by: CGAffineTransform(translationX: -crop.minX - source.extent.minX, y: -crop.minY - source.extent.minY))
        let area = CGRect(origin: .zero, size: crop.size)

        if look.grad != .off, let gradient = CIFilter(name: "CILinearGradient"), let multiply = CIFilter(name: "CIMultiplyCompositing") {
            // Three stops darker at the top. Core Image counts height from the bottom.
            let (low, high): (CGFloat, CGFloat) = look.grad == .soft ? (0.35, 0.95) : (0.56, 0.66)
            gradient.setValue(CIVector(x: 0, y: area.height * low), forKey: "inputPoint0")
            gradient.setValue(CIVector(x: 0, y: area.height * high), forKey: "inputPoint1")
            gradient.setValue(CIColor(red: 1, green: 1, blue: 1), forKey: "inputColor0")
            gradient.setValue(Self.threeStops, forKey: "inputColor1")
            multiply.setValue(gradient.outputImage?.cropped(to: area), forKey: kCIInputImageKey)
            multiply.setValue(image, forKey: kCIInputBackgroundImageKey)
            image = multiply.outputImage ?? image
        }
        if look.settings.mono {
            image = image.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0, kCIInputContrastKey: 1.1])
        }
        return image.cropped(to: area)
    }

    private static let threeStops: CIColor = {
        let space = CGColorSpace(name: CGColorSpace.linearSRGB) ?? CGColorSpaceCreateDeviceRGB()
        return CIColor(red: 0.125, green: 0.125, blue: 0.125, colorSpace: space) ?? CIColor(red: 0.39, green: 0.39, blue: 0.39)
    }()
}
