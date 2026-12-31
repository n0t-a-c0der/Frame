import AVFoundation
import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var camera: CameraEngine
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch camera.status {
            case .running: CameraScreen()
            case .denied: DeniedView()
            case .failed(let text): NoticeView(title: "Camera unavailable", text: text)
            case .idle:
                if CameraEngine.cameraAccess == .notDetermined { WelcomeView() } else { ProgressView() }
            }
        }
        .statusBarHidden(camera.isRecording)
        .onAppear { camera.start() }
        .onChange(of: phase) { _, new in model.scenePhaseChanged(new) }
    }
}

struct WelcomeView: View {
    @EnvironmentObject private var camera: CameraEngine

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                SamplePicture(frame: .goldenSpiral, lineWidth: 2)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                VStack(alignment: .leading, spacing: 10) {
                    Text("FRAME").font(.system(size: 44, weight: .black)).fontWidth(.expanded)
                    Text("See the composition while you shoot.").font(.title3)
                }
                VStack(alignment: .leading, spacing: 14) {
                    Label("The camera shows your photo or video with a composition frame on top.", systemImage: "camera.fill")
                    Label("The microphone records sound with your videos.", systemImage: "mic.fill")
                    Label("Scenes are detected on this iPhone. Nothing is uploaded.", systemImage: "lock.fill")
                }
                .foregroundStyle(.white.opacity(0.75))
                Button { camera.requestAccessAndStart() } label: {
                    Text("Continue").font(.headline).foregroundStyle(.black)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(.white, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

struct DeniedView: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 20) {
            NoticeView(title: "Camera access is off", text: "Allow the camera for FRAME in Settings, then come back.")
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .font(.headline).foregroundStyle(.black)
            .padding(.horizontal, 28).frame(minHeight: 50)
            .background(.white, in: Capsule())
            .buttonStyle(.plain)
        }
    }
}

struct NoticeView: View {
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: 10) {
            Text(title).font(.title2.bold())
            Text(text).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center)
        }
        .padding(.horizontal, 32)
    }
}
