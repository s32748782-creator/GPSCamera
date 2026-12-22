// 定位相機（原生 iOS App）
import SwiftUI

@main
struct GPSCameraApp: App {
    @StateObject private var settings = SettingsStore()
    @AppStorage("hasOnboarded") private var hasOnboarded = false

    var body: some Scene {
        WindowGroup {
            Group {
                if hasOnboarded {
                    CameraView()
                } else {
                    OnboardingView { hasOnboarded = true }
                }
            }
            .environmentObject(settings)
            .statusBarHidden(true)
            .preferredColorScheme(.dark)
        }
    }
}
