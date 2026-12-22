import CoreMotion
import Foundation

/// 畫面固定直向，只轉文字與按鈕
final class OrientationModel: ObservableObject {
    /// 文字要轉幾度：0 = 直拿，90 = 手機往左轉橫，-90 = 往右轉橫
    @Published var rotation: Double = 0
    private let motion = CMMotionManager()

    init() {
        guard motion.isDeviceMotionAvailable else { return }
        motion.deviceMotionUpdateInterval = 0.1
        motion.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
            guard let self, let g = m?.gravity else { return }
            var r = self.rotation
            if g.y < -0.6 && abs(g.y) > abs(g.x) { r = 0 }
            else if g.x < -0.6 && abs(g.x) > abs(g.y) { r = 90 }
            else if g.x > 0.6 && abs(g.x) > abs(g.y) { r = -90 }
            if r != self.rotation { self.rotation = r }
        }
    }
}
