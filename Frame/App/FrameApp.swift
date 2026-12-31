import SwiftUI
import UIKit

@main
struct FrameApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(model.camera)
                .preferredColorScheme(.dark)
                .tint(.white)
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    /// Narrowed to the current orientation while recording, so the picture stays level with the screen.
    static var orientations: UIInterfaceOrientationMask = .allButUpsideDown

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Self.orientations
    }

    @MainActor static func holdOrientation(_ hold: Bool) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        if hold {
            switch scene?.interfaceOrientation {
            case .landscapeLeft: orientations = .landscapeLeft
            case .landscapeRight: orientations = .landscapeRight
            default: orientations = .portrait
            }
        } else {
            orientations = .allButUpsideDown
        }
        scene?.windows.first?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
    }
}
