import CoreLocation
import XCTest
@testable import GPSCamera

final class WatermarkTextTests: XCTestCase {
    let taipei = CLLocationCoordinate2D(latitude: 25.033964, longitude: 121.564468)
    let utc = TimeZone(identifier: "UTC")!
    let date = Date(timeIntervalSince1970: 1_767_279_909)   // 2026-01-01 15:05:09 UTC

    func lines(_ c: CLLocationCoordinate2D?, _ change: (inout WatermarkSettings) -> Void = { _ in }) -> [String] {
        var s = WatermarkSettings()
        change(&s)
        return WatermarkText.lines(coordinate: c, date: date, settings: s, timeZone: utc)
    }

    func testDefaultMatchesOriginalApp() {
        XCTAssertEqual(lines(taipei), ["緯度:25.033964", "經度:121.564468", "時間:2026-01-01"])
    }

    func testDateModes() {
        XCTAssertEqual(lines(taipei) { $0.dateMode = .off }.count, 2)
        XCTAssertEqual(lines(taipei) { $0.dateMode = .minute }.last, "時間:2026-01-01 15:05")
        XCTAssertEqual(lines(taipei) { $0.dateMode = .second; $0.dateStyle = .slash }.last, "時間:2026/01/01 15:05:09")
        XCTAssertEqual(lines(taipei) { $0.dateMode = .minute; $0.use24Hour = false; $0.dateStyle = .chinese }.last,
                       "時間:2026年1月1日 下午 3:05")
    }

    func testCoordinateFormats() {
        XCTAssertEqual(lines(taipei) { $0.decimalPlaces = 2 }.first, "緯度:25.03")
        XCTAssertEqual(lines(taipei) { $0.coordinateFormat = .dms }.prefix(2),
                       ["緯度:25°02'02.27\"N", "經度:121°33'52.08\"E"])
        let south = CLLocationCoordinate2D(latitude: -33.9999999999, longitude: -70.5)
        XCTAssertEqual(lines(south) { $0.coordinateFormat = .dms }.prefix(2),
                       ["緯度:34°00'00.00\"S", "經度:70°30'00.00\"W"])
    }

    func testNoLocation() {
        XCTAssertEqual(lines(nil).first, "無定位")
        XCTAssertEqual(lines(nil) { $0.showCoordinate = false }, ["時間:2026-01-01"])
    }
}

final class SettingsTests: XCTestCase {
    func testSurvivesRelaunch() {
        let d = UserDefaults(suiteName: #function)!
        d.removePersistentDomain(forName: #function)
        SettingsStore(defaults: d).watermark.corner = .topRight
        XCTAssertEqual(SettingsStore(defaults: d).watermark.corner, .topRight)
    }

    func testUnknownMissingAndOutOfRangeValues() throws {
        let json = #"{"corner":"center","fontRatio":9,"decimalPlaces":3}"#
        let s = try JSONDecoder().decode(WatermarkSettings.self, from: Data(json.utf8))
        XCTAssertEqual(s.corner, .bottomLeft)
        XCTAssertEqual(s.fontRatio, 0.10)
        XCTAssertEqual(s.decimalPlaces, 3)
        XCTAssertEqual(s.dateMode, .date)
    }
}

final class LocationSmootherTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_000_000)

    func loc(_ lat: Double, age: TimeInterval = 0, accuracy: Double = 5) -> CLLocation {
        CLLocation(coordinate: .init(latitude: lat, longitude: 121), altitude: 0, horizontalAccuracy: accuracy,
                   verticalAccuracy: 5, timestamp: now.addingTimeInterval(-age))
    }

    func testExpiresWhenSignalLost() {
        var s = LocationSmoother()
        s.add([loc(25)], now: now)
        XCTAssertNotNil(s.current(now: now.addingTimeInterval(14)))
        XCTAssertNil(s.current(now: now.addingTimeInterval(16)))
    }

    func testIgnoresCachedAndInvalidLocations() {
        var s = LocationSmoother()
        s.add([loc(25, age: 60), loc(25, accuracy: -1)], now: now)
        XCTAssertNil(s.current(now: now))
    }

    func testAveragesWhenStillAndResetsWhenMoving() {
        var s = LocationSmoother()
        s.add([loc(25.00000), loc(25.00002)], now: now)
        XCTAssertEqual(s.latest!.coordinate.latitude, 25.00001, accuracy: 1e-7)
        s.add([loc(25.01)], now: now)
        XCTAssertEqual(s.latest!.coordinate.latitude, 25.01, accuracy: 1e-7)
    }
}

final class ZoomScaleTests: XCTestCase {
    func scale(_ switchOvers: [CGFloat], ultra: Bool, front: Bool = false, max: CGFloat = 120) -> ZoomScale {
        ZoomScale(minFactor: 1, maxFactor: max, switchOvers: switchOvers, hasUltraWide: ultra, isFront: front)
    }

    func testStopsPerLensCombination() {
        XCTAssertEqual(scale([2, 6], ultra: true).stops, [0.5, 1, 2, 3])
        XCTAssertEqual(scale([2, 10], ultra: true).stops, [0.5, 1, 2, 5])
        XCTAssertEqual(scale([2], ultra: true).stops, [0.5, 1, 2, 3])
        XCTAssertEqual(scale([2], ultra: false).stops, [1, 2, 3])
        XCTAssertEqual(scale([], ultra: false).stops, [1, 2, 3])
        XCTAssertEqual(scale([], ultra: false, front: true).stops, [1, 2])
        XCTAssertEqual(ZoomScale.single.stops, [1])
    }

    func testConversionAndClamp() {
        let z = scale([2, 6], ultra: true)
        XCTAssertEqual(z.deviceFactor(1), 2)
        XCTAssertEqual(z.deviceFactor(0.1), 1)
        XCTAssertEqual(z.deviceFactor(100), 20)
        XCTAssertEqual(z.activeStop(1.7), 1)
        XCTAssertEqual(ZoomScale.label(0.5), "0.5")
        XCTAssertEqual(ZoomScale.label(2.96), "3")
    }
}
