import CoreLocation
import ImageIO
import SwiftUI
import XCTest
@testable import GPSCamera

final class WatermarkLayoutTests: XCTestCase {
    let lines = ["緯度:25.033964", "經度:121.564468", "時間:2026-01-01"]

    func testCorners() {
        let canvas = CGSize(width: 300, height: 400)
        for corner in Corner.allCases {
            var s = WatermarkSettings()
            s.corner = corner
            s.marginX = 0.1
            s.marginY = 0.05
            let r = Watermark.layout(lines: lines, settings: s, canvas: canvas).boxRect
            XCTAssertEqual(corner.isLeft ? r.minX : canvas.width - r.maxX, 30, accuracy: 0.01)
            XCTAssertEqual(corner.isTop ? r.minY : canvas.height - r.maxY, 15, accuracy: 0.01)
        }
    }

    func testLongTextShrinksToFit() {
        var s = WatermarkSettings()
        s.fontRatio = 0.10
        s.marginX = 0.15
        s.background = .box
        let r = Watermark.layout(lines: ["時間:2026年12月31日 下午 12:59:59"], settings: s,
                                 canvas: CGSize(width: 300, height: 400)).boxRect
        XCTAssertGreaterThanOrEqual(r.minX, 44.9)
        XCTAssertLessThanOrEqual(r.maxX, 255.1)
    }
}

final class PhotoProcessorTests: XCTestCase {
    /// 上半部紅、下半部藍，400×300
    func source() -> Data {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 400, height: 300), format: f).image { c in
            UIColor.red.setFill()
            c.fill(CGRect(x: 0, y: 0, width: 400, height: 150))
            UIColor.blue.setFill()
            c.fill(CGRect(x: 0, y: 150, width: 400, height: 150))
        }.jpegData(compressionQuality: 1)!
    }

    func shot(_ rotation: Double, location: CLLocation? = nil) -> Shot {
        Shot(date: Date(), rotation: rotation, location: location, lines: [], settings: WatermarkSettings())
    }

    func isRed(_ image: CGImage, x: Int, y: Int) -> Bool {
        var p = [UInt8](repeating: 0, count: 4)
        let c = CGContext(data: &p, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
        return p[0] > p[2]
    }

    func testRotationDirection() throws {
        let image = try XCTUnwrap(UIImage(data: source()))
        let upright = try XCTUnwrap(PhotoProcessor.render(image: image, shot: shot(0)))
        XCTAssertTrue(isRed(upright, x: 200, y: 20))
        let ccw = try XCTUnwrap(PhotoProcessor.render(image: image, shot: shot(90)))
        XCTAssertEqual([ccw.width, ccw.height], [300, 400])
        XCTAssertTrue(isRed(ccw, x: 20, y: 200))        // 逆時針：原本的上方到左邊
        let cw = try XCTUnwrap(PhotoProcessor.render(image: image, shot: shot(-90)))
        XCTAssertFalse(isRed(cw, x: 20, y: 200))
    }

    func testKeepsMetadataAndWritesGPS() throws {
        let loc = CLLocation(coordinate: .init(latitude: -33.5, longitude: 151.25), altitude: 12,
                             horizontalAccuracy: 5, verticalAccuracy: 5, timestamp: Date())
        let meta: [String: Any] = [
            kCGImagePropertyOrientation as String: 6,
            kCGImagePropertyExifDictionary as String: [kCGImagePropertyExifFNumber as String: 1.8],
            kCGImagePropertyTIFFDictionary as String: [kCGImagePropertyTIFFModel as String: "iPhone Test"]
        ]
        let r = try XCTUnwrap(PhotoProcessor.process(data: source(), metadata: meta, shot: shot(90, location: loc)))
        let src = try XCTUnwrap(CGImageSourceCreateWithData(r.jpeg as CFData, nil))
        let p = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any])
        let exif = try XCTUnwrap(p[kCGImagePropertyExifDictionary as String] as? [String: Any])
        let tiff = try XCTUnwrap(p[kCGImagePropertyTIFFDictionary as String] as? [String: Any])
        let gps = try XCTUnwrap(p[kCGImagePropertyGPSDictionary as String] as? [String: Any])
        XCTAssertEqual(exif[kCGImagePropertyExifFNumber as String] as? Double ?? 0, 1.8, accuracy: 0.01)
        XCTAssertEqual(tiff[kCGImagePropertyTIFFModel as String] as? String, "iPhone Test")
        XCTAssertEqual(p[kCGImagePropertyOrientation as String] as? Int ?? 1, 1)
        XCTAssertEqual(gps[kCGImagePropertyGPSLatitude as String] as? Double ?? 0, 33.5, accuracy: 0.0001)
        XCTAssertEqual(gps[kCGImagePropertyGPSLatitudeRef as String] as? String, "S")
        XCTAssertEqual(p[kCGImagePropertyPixelWidth as String] as? Int, 300)
    }
}

/// 產生畫面截圖供人工檢查（只有設定 SNAPSHOT_DIR 時才執行）
final class SnapshotTests: XCTestCase {
    @MainActor
    func testSnapshots() async throws {
        guard let dir = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] else { throw XCTSkip("未設定 SNAPSHOT_DIR") }
        let d = UserDefaults(suiteName: #function)!
        d.removePersistentDomain(forName: #function)
        let store = SettingsStore(defaults: d)
        let regular = CGSize(width: 393, height: 852), small = CGSize(width: 375, height: 667)

        try await snap(OnboardingView {}, small, "\(dir)/onboarding-small.png")
        try await snap(CameraView().environmentObject(store), regular, "\(dir)/camera.png")
        try await snap(CameraView().environmentObject(store), small, "\(dir)/camera-small.png")
        try await snap(SettingsView(coordinate: nil).environmentObject(store), regular, "\(dir)/settings-default.png")
        store.watermark.background = .box
        store.watermark.corner = .topRight
        store.watermark.dateMode = .second
        store.watermark.use24Hour = false
        store.watermark.coordinateFormat = .dms
        try await snap(SettingsView(coordinate: nil).environmentObject(store), small, "\(dir)/settings-custom-small.png")
    }

    @MainActor
    private func snap<V: View>(_ view: V, _ size: CGSize, _ path: String) async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.overrideUserInterfaceStyle = .dark
        window.rootViewController = UIHostingController(rootView: view)
        window.isHidden = false
        try await Task.sleep(nanoseconds: 1_500_000_000)
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        try XCTUnwrap(image.pngData()).write(to: URL(fileURLWithPath: path))
        window.isHidden = true
    }
}
