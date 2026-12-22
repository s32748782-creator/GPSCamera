import CoreLocation
import Foundation

/// 最近幾秒做加權平均；太久沒更新就視為沒有定位，避免印上舊座標
struct LocationSmoother {
    static let window: TimeInterval = 5
    static let maxAge: TimeInterval = 15

    private var samples: [CLLocation] = []
    private(set) var latest: CLLocation?

    mutating func add(_ locations: [CLLocation], now: Date) {
        for l in locations where l.horizontalAccuracy >= 0 {
            // 位置明顯改變 = 正在移動，重新計算
            if let cur = latest,
               l.distance(from: cur) > l.horizontalAccuracy + cur.horizontalAccuracy + 5 {
                samples.removeAll()
            }
            samples.append(l)
        }
        samples = samples.filter { now.timeIntervalSince($0.timestamp) < Self.window }
        guard let last = samples.last, let best = samples.map(\.horizontalAccuracy).min() else { return }

        var w = 0.0, la = 0.0, lo = 0.0
        for s in samples where s.horizontalAccuracy <= best * 2 {
            let wt = 1.0 / max(s.horizontalAccuracy * s.horizontalAccuracy, 1)
            w += wt
            la += s.coordinate.latitude * wt
            lo += s.coordinate.longitude * wt
        }
        guard w > 0 else { return }
        latest = CLLocation(coordinate: CLLocationCoordinate2D(latitude: la / w, longitude: lo / w),
                            altitude: last.altitude, horizontalAccuracy: best,
                            verticalAccuracy: last.verticalAccuracy, timestamp: last.timestamp)
    }

    func current(now: Date) -> CLLocation? {
        guard let l = latest, now.timeIntervalSince(l.timestamp) <= Self.maxAge else { return nil }
        return l
    }

    mutating func reset() {
        samples.removeAll()
        latest = nil
    }
}

final class LocationModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var fix: CLLocation?
    @Published private(set) var denied = false
    @Published private(set) var reducedAccuracy = false

    private let manager = CLLocationManager()
    private var smoother = LocationSmoother()
    private var started = false
    private var lastRestart = Date.distantPast

    func start() {
        guard !started else { return }
        started = true
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        manager.delegate = self
        manager.requestWhenInUseAuthorization()
    }

    /// 每秒呼叫一次：清掉過期定位；靜止時系統可能停止回報，主動要求更新
    func tick(now: Date = Date()) {
        guard started, !denied else { return }
        let current = smoother.current(now: now)
        if current == nil, fix != nil { fix = nil }
        let age = smoother.latest.map { now.timeIntervalSince($0.timestamp) } ?? .infinity
        if age > 8, now.timeIntervalSince(lastRestart) > 8 {
            lastRestart = now
            manager.stopUpdatingLocation()
            manager.startUpdatingLocation()
        }
    }

    func current() -> CLLocation? { smoother.current(now: Date()) }

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        reducedAccuracy = m.accuracyAuthorization == .reducedAccuracy
        switch m.authorizationStatus {
        case .denied, .restricted:
            denied = true
            smoother.reset()
            fix = nil
        case .authorizedWhenInUse, .authorizedAlways:
            denied = false
            lastRestart = Date()
            m.startUpdatingLocation()
        default:
            break
        }
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        let now = Date()
        smoother.add(locs, now: now)
        fix = smoother.current(now: now)
    }

    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {}
}
