import Foundation

/// 把鏡頭的 videoZoomFactor 換算成使用者看到的倍率（主鏡頭 = 1×）
struct ZoomScale: Equatable {
    let base: CGFloat
    let range: ClosedRange<CGFloat>     // 顯示倍率
    let stops: [CGFloat]

    init(minFactor: CGFloat, maxFactor: CGFloat, switchOvers: [CGFloat], hasUltraWide: Bool, isFront: Bool) {
        let base = hasUltraWide ? (switchOvers.first ?? 1) : 1
        let teleFactor = hasUltraWide ? switchOvers.dropFirst().first : switchOvers.first
        let tele = teleFactor.map { $0 / base } ?? 1
        let low = minFactor / base
        let high = max(low, min(maxFactor / base, isFront ? 5 : max(10, tele * 3)))
        var stops: [CGFloat] = low < 0.95 ? [low] : []
        stops += isFront ? [1, 2] : [1, 2, tele > 2 ? tele : 3]
        self.base = base
        self.range = low...high
        self.stops = stops.filter { $0 <= high }
    }

    static let single = ZoomScale(minFactor: 1, maxFactor: 1, switchOvers: [], hasUltraWide: false, isFront: false)

    func clamp(_ display: CGFloat) -> CGFloat { display.clamped(to: range) }
    func deviceFactor(_ display: CGFloat) -> CGFloat { clamp(display) * base }

    /// 目前倍率落在哪個按鈕
    func activeStop(_ display: CGFloat) -> CGFloat? { stops.last { $0 <= display + 0.04 } ?? stops.first }

    static func label(_ v: CGFloat) -> String {
        let r = (v * 10).rounded() / 10
        return r == r.rounded() ? String(Int(r)) : String(format: "%.1f", Double(r))
    }
}
