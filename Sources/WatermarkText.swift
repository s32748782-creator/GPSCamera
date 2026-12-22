import CoreLocation
import Foundation

enum WatermarkText {
    static func lines(coordinate: CLLocationCoordinate2D?, date: Date,
                      settings s: WatermarkSettings, timeZone: TimeZone = .current) -> [String] {
        var out: [String] = []
        if s.showCoordinate {
            if let c = coordinate {
                out.append("緯度:" + angle(c.latitude, positive: "N", negative: "S", settings: s))
                out.append("經度:" + angle(c.longitude, positive: "E", negative: "W", settings: s))
            } else {
                out.append("無定位")
            }
        }
        if let format = dateFormat(s) {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = timeZone
            f.amSymbol = "上午"
            f.pmSymbol = "下午"
            f.dateFormat = format
            out.append("時間:" + f.string(from: date))
        }
        return out
    }

    private static func dateFormat(_ s: WatermarkSettings) -> String? {
        let day: String
        switch s.dateStyle {
        case .dash: day = "yyyy-MM-dd"
        case .slash: day = "yyyy/MM/dd"
        case .chinese: day = "yyyy年M月d日"
        }
        switch s.dateMode {
        case .off: return nil
        case .date: return day
        case .minute: return day + (s.use24Hour ? " HH:mm" : " a h:mm")
        case .second: return day + (s.use24Hour ? " HH:mm:ss" : " a h:mm:ss")
        }
    }

    private static func angle(_ value: Double, positive: String, negative: String,
                              settings s: WatermarkSettings) -> String {
        switch s.coordinateFormat {
        case .decimal:
            return String(format: "%.\(s.decimalPlaces)f", value)
        case .dms:
            // 先換成整數的 0.01 秒再拆開，避免出現 60.00 秒
            let total = Int((abs(value) * 360_000).rounded())
            let hundredths = total % 6_000
            return String(format: "%d°%02d'%02d.%02d\"%@",
                          total / 360_000, total / 6_000 % 60,
                          hundredths / 100, hundredths % 100,
                          value < 0 ? negative : positive)
        }
    }
}
