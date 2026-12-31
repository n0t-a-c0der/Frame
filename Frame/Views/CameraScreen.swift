import SwiftUI

struct CameraScreen: View {
    enum Panel: String, CaseIterable, Identifiable {
        case frames = "Frames", light = "ND and light"
        var id: String { rawValue }
    }

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var camera: CameraEngine
    @StateObject private var level = LevelMonitor()
    @State private var panel: Panel? = .frames
    @State private var showFormat = false
    @State private var showLibrary = false
    @State private var focusMark: CGPoint?
    @State private var zoomStart: CGFloat?
    @State private var blink = false

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            ZStack {
                viewfinder.ignoresSafeArea()
                if wide { wideControls } else { tallControls }
            }
        }
        .sheet(isPresented: $showFormat) { FormatSheet() }
        .sheet(isPresented: $showLibrary) { LibraryView() }
        .sheet(isPresented: Binding(get: { camera.unsavedFile != nil }, set: { if !$0 { camera.unsavedFile = nil } })) {
            UnsavedShotView()
        }
        .onAppear { if model.levelOn { level.start() } }
        .onDisappear { level.stop() }
        .onChange(of: model.levelOn) { _, on in on ? level.start() : level.stop() }
        .sensoryFeedback(.impact, trigger: camera.isRecording)
        .sensoryFeedback(.selection, trigger: model.frame)
        .sensoryFeedback(.impact, trigger: camera.shutterCount)
        .onChange(of: camera.shutterCount) { _, _ in
            blink = true
            withAnimation(.easeOut(duration: 0.25)) { blink = false }
        }
    }

    // MARK: - Picture and frame

    private var viewfinder: some View {
        GeometryReader { geo in
            let picture = fit(camera.pictureSize, in: geo.size)
            ZStack {
                PreviewView(camera: camera)
                Color.black.opacity(blink ? 1 : 0).allowsHitTesting(false)
                if model.showFrame {
                    FrameLines(frame: model.frame, flip: model.flip)
                        .opacity(model.lineOpacity)
                        .animation(.easeInOut(duration: 0.25), value: model.frame)
                }
                if model.showFrame, model.guideOn, let guide = guide(picture) { GuideMarks(guide: guide) }
                if model.levelOn, let lean = level.lean { LevelLine(lean: lean) }
                if let left = camera.countdown {
                    Text("\(left)").font(.system(size: 120, weight: .bold)).monospacedDigit()
                        .shadow(color: .black.opacity(0.5), radius: 8).allowsHitTesting(false)
                }
                if let focusMark {
                    RoundedRectangle(cornerRadius: 6).stroke(.white, lineWidth: 1.5)
                        .frame(width: 72, height: 72).position(focusMark).allowsHitTesting(false)
                }
            }
            .frame(width: picture.width, height: picture.height)
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { tap in
                camera.focus(at: CGPoint(x: tap.location.x / picture.width, y: tap.location.y / picture.height))
                focusMark = tap.location
                Task {
                    try? await Task.sleep(for: .seconds(1))
                    if focusMark == tap.location { withAnimation { focusMark = nil } }
                }
            })
            .simultaneousGesture(MagnifyGesture()
                .onChanged { pinch in
                    let start = zoomStart ?? camera.zoom
                    zoomStart = start
                    camera.setZoom(start * pinch.magnification)
                }
                .onEnded { _ in zoomStart = nil })
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
    }

    private func guide(_ size: CGSize) -> AlignmentGuide? {
        guard let subject = model.subject else { return nil }
        return AlignmentGuide(subject: subject, geometry: GeometryBuilder.build(model.frame, in: size, flip: model.flip),
                              size: size, mirrored: camera.isFront)
    }

    private func fit(_ s: CGSize, in area: CGSize) -> CGSize {
        guard s.width > 0, s.height > 0, area.width > 0, area.height > 0 else { return CGSize(width: 1, height: 1) }
        let k = min(area.width / s.width, area.height / s.height)
        return CGSize(width: s.width * k, height: s.height * k)
    }

    // MARK: - Layouts

    private var tallControls: some View {
        VStack(spacing: 12) {
            topBar()
            MessageLine()
            Spacer(minLength: 0)
            if let panel { panelView(panel) }
            captureRow
            HStack {
                sideButtons
                Spacer()
                RecordButton()
                Spacer()
                HStack(spacing: 12) { libraryButton; flipCameraButton }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private var wideControls: some View {
        HStack(spacing: 16) {
            VStack(spacing: 10) {
                topBar(withModes: true)
                MessageLine()
                Spacer(minLength: 0)
                if let panel { panelView(panel).frame(maxWidth: 560) }
            }
            VStack(spacing: 12) {
                HStack(spacing: 12) { libraryButton; flipCameraButton }
                Spacer(minLength: 0)
                RecordButton()
                Spacer(minLength: 0)
                sideButtons
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.vertical, 12)
    }

    /// Held sideways there is no room above the shutter, so the mode and lenses sit up here.
    private func topBar(withModes: Bool = false) -> some View {
        GlassGroup {
            HStack(spacing: 10) {
                if !camera.isRecording { formatButton }
                if withModes, !camera.isRecording {
                    Spacer(minLength: 0)
                    modePicker
                    lensRow
                }
                Spacer(minLength: 0)
                if let start = camera.recordingStart { RecordingClock(start: start) }
                Spacer(minLength: 0)
                if camera.mode == .photo, camera.hasFlash { flashButton }
                GlassIconButton(symbol: model.showFrame ? "viewfinder" : "viewfinder.circle",
                                label: model.showFrame ? "Hide frame" : "Show frame", size: 44) { model.showFrame.toggle() }
                    .opacity(model.showFrame ? 1 : 0.55)
            }
        }
    }

    /// Photo or Video, next to the lenses.
    @ViewBuilder private var captureRow: some View {
        if !camera.isRecording {
            HStack(spacing: 8) {
                modePicker
                Spacer(minLength: 0)
                lensRow
            }
        }
    }

    private var modePicker: some View {
        HStack(spacing: 4) {
            ForEach(CaptureMode.allCases) { m in
                let on = camera.mode == m
                Button { camera.setMode(m) } label: {
                    Text(m.rawValue).font(.footnote.weight(.semibold))
                        .foregroundStyle(on ? .black : .white)
                        .frame(width: 60, height: 36)
                        .background(on ? Color.white : .clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .glass(Capsule())
    }

    private var flashButton: some View {
        let flash = camera.photo.flash
        return GlassIconButton(symbol: flash == .off ? "bolt.slash" : flash == .auto ? "bolt.badge.automatic" : "bolt.fill",
                               label: "Flash \(flash.name)", size: 44) {
            var p = camera.photo
            p.flash = flash.next
            camera.apply(p)
        }
    }

    /// Photo size, or video resolution and frame rate.
    private var formatText: String {
        if camera.mode == .video { return "\(camera.settings.size.name) \(camera.settings.fps)" }
        return camera.photo.pick(from: camera.photoSizes).map { "\($0.megapixels) MP" } ?? "Photo"
    }

    private var formatButton: some View {
        Button { showFormat = true } label: {
            HStack(spacing: 6) {
                Text(formatText).fontWeight(.semibold)
                Text(camera.settings.aspect.name).foregroundStyle(.white.opacity(0.7))
            }
            .font(.subheadline.monospacedDigit())
            .lineLimit(1)
            .padding(.horizontal, 14).frame(height: 44)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glass(Capsule(), interactive: true)
        .accessibilityLabel("\(camera.mode.rawValue) settings")
        .accessibilityValue("\(formatText), \(camera.settings.aspect.name)")
    }

    private var sideButtons: some View {
        GlassGroup {
            HStack(spacing: 12) {
                panelButton(.frames, "squareshape.split.3x3")
                panelButton(.light, "camera.aperture")
            }
        }
    }

    private func panelButton(_ p: Panel, _ symbol: String) -> some View {
        GlassIconButton(symbol: symbol, label: p.rawValue) {
            withAnimation(.snappy) { panel = panel == p ? nil : p }
        }
        .overlay(Circle().stroke(.white, lineWidth: panel == p ? 1.5 : 0))
        .accessibilityAddTraits(panel == p ? .isSelected : [])
    }

    private var libraryButton: some View {
        GlassIconButton(symbol: "book", label: "Composition guide") { showLibrary = true }
            .disabled(camera.isRecording).opacity(camera.isRecording ? 0.4 : 1)
    }

    private var flipCameraButton: some View {
        GlassIconButton(symbol: "arrow.triangle.2.circlepath.camera", label: "Switch camera") { camera.switchSide() }
            .disabled(camera.isRecording).opacity(camera.isRecording ? 0.4 : 1)
    }

    @ViewBuilder private var lensRow: some View {
        if camera.lenses.count > 1, !camera.isRecording {
            HStack(spacing: 4) {
                ForEach(camera.lenses) { lens in
                    let on = lens.id == camera.lensID
                    Button { camera.use(lens) } label: {
                        Text(lens.label).font(.footnote.weight(.semibold).monospacedDigit())
                            .foregroundStyle(on ? .black : .white)
                            .frame(width: 44, height: 36)
                            .background(on ? Color.white : .clear, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(lens.label) lens")
                }
            }
            .padding(4)
            .glass(Capsule())
        }
    }

    @ViewBuilder private func panelView(_ p: Panel) -> some View {
        Group {
            switch p {
            case .frames: FramesPanel()
            case .light: LightPanel()
            }
        }
        .padding(14)
        .glass(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }
}

// MARK: - Small pieces

struct RecordButton: View {
    @EnvironmentObject private var camera: CameraEngine

    var body: some View {
        Button { camera.pressShutter() } label: {
            ZStack {
                Circle().stroke(.white, lineWidth: 4)
                RoundedRectangle(cornerRadius: camera.isRecording ? 7 : 29, style: .continuous)
                    .fill(.white)
                    .frame(width: camera.isRecording ? 30 : 58, height: camera.isRecording ? 30 : 58)
                if camera.isSaving || camera.isTakingPhoto { ProgressView().tint(.black) }
            }
            .frame(width: 72, height: 72)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(camera.isSaving || camera.isTakingPhoto)
        .animation(.snappy, value: camera.isRecording)
        .accessibilityLabel(camera.mode == .photo ? (camera.countdown == nil ? "Take photo" : "Cancel timer") : camera.isRecording ? "Stop recording" : "Record")
    }
}

struct RecordingClock: View {
    let start: Date

    var body: some View {
        TimelineView(.periodic(from: start, by: 1)) { time in
            let s = max(0, Int(time.date.timeIntervalSince(start)))
            HStack(spacing: 8) {
                Circle().fill(.white).frame(width: 8, height: 8).opacity(s % 2 == 0 ? 1 : 0.25)
                Text(String(format: "%02d:%02d:%02d", s / 3600, s / 60 % 60, s % 60))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
            }
            .padding(.horizontal, 12).frame(height: 44)
            .glass(Capsule())
        }
    }
}

struct MessageLine: View {
    @EnvironmentObject private var camera: CameraEngine

    var body: some View {
        if let text = camera.message {
            Text(text).font(.subheadline).multilineTextAlignment(.center)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .glass(Capsule())
                .transition(.opacity)
                .task(id: text) {
                    try? await Task.sleep(for: .seconds(3))
                    if camera.message == text { withAnimation { camera.message = nil } }
                }
        }
    }
}

/// A ring on the subject, a ring on the target, and which way to turn.
struct GuideMarks: View {
    let guide: AlignmentGuide

    var body: some View {
        ZStack {
            Circle().stroke(.white, style: StrokeStyle(lineWidth: 1.5, dash: guide.aligned ? [] : [4, 4]))
                .frame(width: 44, height: 44).position(guide.target)
            if guide.aligned {
                Circle().fill(.white).frame(width: 14, height: 14).position(guide.target)
            } else {
                Circle().fill(.white.opacity(0.9)).frame(width: 8, height: 8).position(guide.subject)
                Path { p in p.move(to: guide.subject); p.addLine(to: guide.target) }
                    .stroke(.white.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
            }
            Text(guide.hint).font(.caption.weight(.semibold))
                .padding(.horizontal, 8).padding(.vertical, 4)
                .foregroundStyle(guide.aligned ? .black : .white)
                .background(guide.aligned ? Color.white : Color.black.opacity(0.55), in: Capsule())
                .position(x: guide.target.x, y: guide.target.y + 38)
        }
        .animation(.easeOut(duration: 0.3), value: guide)
        .allowsHitTesting(false)
        .sensoryFeedback(.success, trigger: guide.aligned) { _, now in now }
    }
}

struct LevelLine: View {
    let lean: Double

    var body: some View {
        let flat = abs(lean) < 1
        Capsule().fill(.white.opacity(flat ? 1 : 0.55))
            .frame(width: flat ? 90 : 64, height: 2)
            .shadow(color: .black.opacity(0.5), radius: 1)
            .rotationEffect(.degrees(-lean))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Shown when Photos access is refused, so the shot is never lost.
struct UnsavedShotView: View {
    @EnvironmentObject private var camera: CameraEngine

    var body: some View {
        VStack(spacing: 20) {
            NoticeView(title: "Save your shot", text: "FRAME could not add this to Photos. Save it somewhere else, or allow Photos access in Settings.")
            if let url = camera.unsavedFile {
                ShareLink(item: url) {
                    Text("Save or share").font(.headline).foregroundStyle(.black)
                        .padding(.horizontal, 28).frame(minHeight: 50).background(.white, in: Capsule())
                }
            }
        }
        .presentationDetents([.medium])
    }
}
