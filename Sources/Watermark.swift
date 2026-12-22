import SwiftUI
import UIKit

/// 取景畫面、設定頁預覽、成品照片都用同一段繪製程式，看到的就是拍到的
enum Watermark {
    struct Layout {
        let fontSize: CGFloat
        let textRect: CGRect
        let boxRect: CGRect
    }

    static func font(_ size: CGFloat, _ weight: TextWeight) -> UIFont {
        let w: UIFont.Weight
        switch weight {
        case .regular: w = .regular
        case .semibold: w = .semibold
        case .bold: w = .bold
        }
        return .monospacedDigitSystemFont(ofSize: size, weight: w)
    }

    static func layout(lines: [String], settings s: WatermarkSettings, canvas: CGSize) -> Layout {
        let short = min(canvas.width, canvas.height)
        let mx = short * s.marginX, my = short * s.marginY

        func measure(_ fs: CGFloat) -> (text: CGSize, pad: CGFloat) {
            let f = font(fs, s.weight)
            let width = lines.map { ($0 as NSString).size(withAttributes: [.font: f]).width }.max() ?? 0
            return (CGSize(width: width, height: fs * 1.22 * CGFloat(lines.count)),
                    s.background == .box ? fs * 0.35 : 0)
        }

        var fs = short * s.fontRatio
        var m = measure(fs)
        let available = max(canvas.width - mx * 2, 1)
        // 太寬就縮小，文字不會被切掉。字越小字距比例越寬，縮一次可能不夠
        for _ in 0..<8 {
            let needed = m.text.width + m.pad * 2
            guard needed > available else { break }
            fs *= available / needed * 0.99
            m = measure(fs)
        }

        let box = CGSize(width: m.text.width + m.pad * 2, height: m.text.height + m.pad * 2)
        let origin = CGPoint(x: s.corner.isLeft ? mx : canvas.width - mx - box.width,
                             y: s.corner.isTop ? my : canvas.height - my - box.height)
        let boxRect = CGRect(origin: origin, size: box)
        return Layout(fontSize: fs, textRect: boxRect.insetBy(dx: m.pad, dy: m.pad), boxRect: boxRect)
    }

    /// 畫在目前的 UIKit 繪圖環境
    static func draw(lines: [String], settings s: WatermarkSettings, canvas: CGSize) {
        guard !lines.isEmpty, canvas.width > 0, canvas.height > 0 else { return }
        let l = layout(lines: lines, settings: s, canvas: canvas)
        let f = font(l.fontSize, s.weight)

        if s.background == .box {
            UIColor.black.withAlphaComponent(0.45).setFill()
            UIBezierPath(roundedRect: l.boxRect, cornerRadius: l.fontSize * 0.3).fill()
        }
        var attrs: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: UIColor(hex: s.colorHex)]
        if s.background == .shadow {
            let shadow = NSShadow()
            shadow.shadowColor = UIColor.black.withAlphaComponent(0.25)
            shadow.shadowBlurRadius = l.fontSize * 0.08
            shadow.shadowOffset = .zero
            attrs[.shadow] = shadow
        }
        let lineHeight = l.textRect.height / CGFloat(lines.count)
        for (i, line) in lines.enumerated() {
            let text = line as NSString
            let size = text.size(withAttributes: attrs)
            let x = s.corner.isLeft ? l.textRect.minX : l.textRect.maxX - size.width
            let y = l.textRect.minY + CGFloat(i) * lineHeight + (lineHeight - size.height) / 2
            text.draw(at: CGPoint(x: x, y: y), withAttributes: attrs)
        }
    }
}

struct WatermarkCanvas: UIViewRepresentable {
    let lines: [String]
    let settings: WatermarkSettings

    final class Canvas: UIView {
        var lines: [String] = []
        var settings = WatermarkSettings()
        override func draw(_ rect: CGRect) {
            Watermark.draw(lines: lines, settings: settings, canvas: bounds.size)
        }
    }

    func makeUIView(context: Context) -> Canvas {
        let v = Canvas()
        v.isOpaque = false
        v.backgroundColor = .clear
        v.contentMode = .redraw
        v.isUserInteractionEnabled = false
        return v
    }

    func updateUIView(_ v: Canvas, context: Context) {
        guard v.lines != lines || v.settings != settings else { return }
        v.lines = lines
        v.settings = settings
        v.setNeedsDisplay()
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    var hex: UInt32 {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        func byte(_ v: CGFloat) -> UInt32 { UInt32((v.clamped(to: 0...1) * 255).rounded()) }
        return byte(r) << 16 | byte(g) << 8 | byte(b)
    }
}
