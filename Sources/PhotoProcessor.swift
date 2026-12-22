import CoreLocation
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// 按下快門那一刻的狀態
struct Shot {
    let date: Date
    let rotation: Double        // 影像要轉正的角度：90 = 逆時針，-90 = 順時針
    let location: CLLocation?
    let lines: [String]
    let settings: WatermarkSettings
}

enum PhotoProcessor {
    struct Result {
        let jpeg: Data
        let preview: UIImage
    }

    static func process(data: Data, metadata: [String: Any], shot: Shot) -> Result? {
        guard let image = UIImage(data: data),
              let rendered = render(image: image, shot: shot) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        let props = properties(from: metadata, shot: shot, width: rendered.width, height: rendered.height)
        CGImageDestinationAddImage(dest, rendered, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }

        let full = UIImage(cgImage: rendered)
        let scale = min(1, 2000 / max(full.size.width, full.size.height))
        let size = CGSize(width: full.size.width * scale, height: full.size.height * scale)
        return Result(jpeg: out as Data, preview: full.preparingThumbnail(of: size) ?? full)
    }

    /// 轉正、畫上浮水印，並保留原照片的色彩空間
    static func render(image: UIImage, shot: Shot) -> CGImage? {
        let w = image.size.width * image.scale, h = image.size.height * image.scale
        let size = shot.rotation != 0 ? CGSize(width: h, height: w) : CGSize(width: w, height: h)
        func context(_ space: CGColorSpace) -> CGContext? {
            CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                      bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        }
        let original = image.cgImage?.colorSpace.flatMap { $0.model == .rgb ? context($0) : nil }
        guard let c = original ?? context(CGColorSpace(name: CGColorSpace.sRGB)!) else { return nil }

        c.interpolationQuality = .high
        c.translateBy(x: 0, y: size.height)     // 換成 UIKit 座標（左上角為原點）
        c.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(c)
        defer { UIGraphicsPopContext() }

        c.saveGState()
        if shot.rotation == 90 {
            c.translateBy(x: 0, y: size.height)
            c.rotate(by: -.pi / 2)
        } else if shot.rotation == -90 {
            c.translateBy(x: size.width, y: 0)
            c.rotate(by: .pi / 2)
        }
        image.draw(in: CGRect(x: 0, y: 0, width: w, height: h))
        c.restoreGState()

        Watermark.draw(lines: shot.lines, settings: shot.settings, canvas: size)
        return c.makeImage()
    }

    /// 保留光圈、快門、機型等資訊，方向與尺寸改成成品的值
    static func properties(from metadata: [String: Any], shot: Shot, width: Int, height: Int) -> [String: Any] {
        var p = metadata
        p[kCGImagePropertyMakerAppleDictionary as String] = nil
        p[kCGImagePropertyOrientation as String] = 1
        p[kCGImagePropertyPixelWidth as String] = width
        p[kCGImagePropertyPixelHeight as String] = height
        p[kCGImageDestinationLossyCompressionQuality as String] = 0.92

        var tiff = p[kCGImagePropertyTIFFDictionary as String] as? [String: Any] ?? [:]
        tiff[kCGImagePropertyTIFFOrientation as String] = 1
        p[kCGImagePropertyTIFFDictionary as String] = tiff

        var exif = p[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]
        exif[kCGImagePropertyExifPixelXDimension as String] = width
        exif[kCGImagePropertyExifPixelYDimension as String] = height
        p[kCGImagePropertyExifDictionary as String] = exif

        p[kCGImagePropertyGPSDictionary as String] = shot.location.map(gps)
        return p
    }

    private static func gps(_ l: CLLocation) -> [String: Any] {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy:MM:dd"
        let day = f.string(from: l.timestamp)
        f.dateFormat = "HH:mm:ss"
        var g: [String: Any] = [
            kCGImagePropertyGPSLatitude as String: abs(l.coordinate.latitude),
            kCGImagePropertyGPSLatitudeRef as String: l.coordinate.latitude < 0 ? "S" : "N",
            kCGImagePropertyGPSLongitude as String: abs(l.coordinate.longitude),
            kCGImagePropertyGPSLongitudeRef as String: l.coordinate.longitude < 0 ? "W" : "E",
            kCGImagePropertyGPSHPositioningError as String: l.horizontalAccuracy,
            kCGImagePropertyGPSDateStamp as String: day,
            kCGImagePropertyGPSTimeStamp as String: f.string(from: l.timestamp)
        ]
        if l.verticalAccuracy > 0 {
            g[kCGImagePropertyGPSAltitude as String] = abs(l.altitude)
            g[kCGImagePropertyGPSAltitudeRef as String] = l.altitude < 0 ? 1 : 0
        }
        return g
    }
}
