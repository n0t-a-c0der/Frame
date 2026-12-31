import Combine
import SwiftUI
import UIKit

/// Who chooses the frame.
enum PickMode: String, CaseIterable, Identifiable {
    case auto = "Auto", scene = "Scene", manual = "Manual"
    var id: String { rawValue }
}

@MainActor
final class AppModel: ObservableObject {
    let camera = CameraEngine()

    @Published private(set) var pick: PickMode
    @Published private(set) var frame: FrameID
    @Published private(set) var flip = FrameFlip()
    @Published private(set) var scene: SceneKind
    @Published private(set) var advice: FrameAdvice?
    @Published private(set) var subject: CGPoint?
    @Published var showFrame = true
    @Published var guideOn: Bool { didSet { defaults.set(guideOn, forKey: "guide") } }
    @Published var levelOn: Bool { didSet { defaults.set(levelOn, forKey: "level") } }
    @Published var lineOpacity: Double { didSet { defaults.set(lineOpacity, forKey: "opacity") } }

    private let defaults = UserDefaults.standard
    private var candidate: FrameAdvice?
    private var missedLooks = 0
    private var watching = Set<AnyCancellable>()
    private var backgroundTask = UIBackgroundTaskIdentifier.invalid

    init() {
        pick = PickMode(rawValue: defaults.string(forKey: "pick") ?? "") ?? .auto
        frame = FrameID(rawValue: defaults.string(forKey: "frame") ?? "") ?? .thirds
        scene = SceneKind(rawValue: defaults.string(forKey: "scene") ?? "") ?? .portrait
        guideOn = defaults.object(forKey: "guide") as? Bool ?? true
        levelOn = defaults.object(forKey: "level") as? Bool ?? true
        lineOpacity = defaults.object(forKey: "opacity") as? Double ?? 0.8
        if let data = defaults.data(forKey: "recording"), let saved = try? JSONDecoder().decode(RecordingSettings.self, from: data) {
            camera.apply(saved)
        }
        var photo = PhotoSettings()
        if let data = defaults.data(forKey: "photo"), let saved = try? JSONDecoder().decode(PhotoSettings.self, from: data) { photo = saved }
        camera.restore(mode: CaptureMode(rawValue: defaults.string(forKey: "mode") ?? "") ?? .photo, photo: photo)
        camera.detector.onSignals = { [weak self] signals in
            MainActor.assumeIsolated { self?.receive(signals) }
        }
        camera.$settings.dropFirst().removeDuplicates()
            .sink { [weak self] new in self?.defaults.set(try? JSONEncoder().encode(new), forKey: "recording") }
            .store(in: &watching)
        camera.$photo.dropFirst().removeDuplicates()
            .sink { [weak self] new in self?.defaults.set(try? JSONEncoder().encode(new), forKey: "photo") }
            .store(in: &watching)
        camera.$mode.dropFirst().removeDuplicates()
            .sink { [weak self] new in self?.defaults.set(new.rawValue, forKey: "mode") }
            .store(in: &watching)
        camera.$isRecording.dropFirst().removeDuplicates()
            .sink { recording in
                AppDelegate.holdOrientation(recording)
                UIApplication.shared.isIdleTimerDisabled = recording
            }
            .store(in: &watching)
        camera.$isSaving.dropFirst().removeDuplicates()
            .sink { [weak self] saving in if !saving { self?.endBackgroundTask() } }
            .store(in: &watching)
    }

    var composition: Composition { Composition.of(frame) }

    // MARK: - Choosing

    func setPick(_ new: PickMode) {
        pick = new
        defaults.set(new.rawValue, forKey: "pick")
        if new == .scene { show(scene.frames[0]) }
        if new == .auto, let advice { show(advice.frame) }
    }

    func choose(scene new: SceneKind) {
        scene = new
        defaults.set(new.rawValue, forKey: "scene")
        setPick(.scene)
    }

    /// A frame tapped inside the scene list keeps the scene. Anywhere else it means manual.
    func choose(frame new: FrameID, keepScene: Bool = false) {
        if !keepScene { setPick(.manual) }
        show(new)
    }

    func toggleFlip(horizontal: Bool) {
        // A flip by hand is a manual choice, so auto must not undo it.
        if pick == .auto { setPick(.manual) }
        if horizontal { flip.horizontal.toggle() } else { flip.vertical.toggle() }
    }

    private func show(_ new: FrameID) {
        showFrame = true
        guard new != frame else { return }
        frame = new
        flip = FrameFlip()
        defaults.set(new.rawValue, forKey: "frame")
    }

    // MARK: - Detection

    private func receive(_ signals: SceneSignals) {
        subject = FrameAdvisor.subject(in: signals)
        // Do not change the frame in the middle of a take.
        guard !camera.isRecording else { return }
        guard let new = FrameAdvisor.advise(signals) else {
            missedLooks += 1
            if missedLooks > 4 { advice = nil }
            return
        }
        missedLooks = 0
        // Wait for two looks that agree, so the frame does not jump about.
        defer { candidate = new }
        guard candidate?.scene == new.scene, candidate?.frame == new.frame else { return }
        let changed = advice?.frame != new.frame
        if advice != new { advice = new }
        guard pick == .auto else { return }
        if changed || frame != new.frame {
            show(new.frame)
            if let subject { flip = FrameAdvisor.bestFlip(for: new.frame, subject: subject, size: camera.pictureSize) }
        }
    }

    // MARK: - App moving to and from the background

    func scenePhaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .active:
            if CameraEngine.cameraAccess == .authorized { camera.start() }
        case .background:
            backgroundTask = UIApplication.shared.beginBackgroundTask { [weak self] in
                MainActor.assumeIsolated { self?.endBackgroundTask() }
            }
            camera.pause()
            if !camera.isSaving { endBackgroundTask() }
        default:
            break
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}
