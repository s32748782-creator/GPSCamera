import Foundation

enum DateMode: String, Codable, CaseIterable { case off, date, minute, second }
enum DateStyle: String, Codable, CaseIterable { case dash, slash, chinese }
enum CoordinateFormat: String, Codable, CaseIterable { case decimal, dms }
enum TextWeight: String, Codable, CaseIterable { case regular, semibold, bold }
enum TextBackground: String, Codable, CaseIterable { case none, shadow, box }
enum Corner: String, Codable, CaseIterable {
    case topLeft, topRight, bottomLeft, bottomRight
    var isTop: Bool { self == .topLeft || self == .topRight }
    var isLeft: Bool { self == .topLeft || self == .bottomLeft }
}

/// 使用者可調整的浮水印設定。長度都是「照片短邊的比例」，任何解析度看起來都一樣。
struct WatermarkSettings: Codable, Equatable {
    static let fontRange = 0.02...0.10
    static let marginRange = 0.0...0.15
    static let decimalRange = 2...6

    var fontRatio = 0.05
    var colorHex: UInt32 = 0xE8402F
    var weight = TextWeight.bold
    var background = TextBackground.shadow
    var corner = Corner.bottomLeft
    var marginX = 0.01
    var marginY = 0.01

    var dateMode = DateMode.date
    var dateStyle = DateStyle.dash
    var use24Hour = true

    var showCoordinate = true
    var coordinateFormat = CoordinateFormat.decimal
    var decimalPlaces = 6

    init() {}

    // 缺少或看不懂的欄位用預設值，之後改版不會清掉使用者的設定
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? c.decode(T.self, forKey: key)) ?? fallback
        }
        fontRatio = get(.fontRatio, fontRatio).clamped(to: Self.fontRange)
        colorHex = get(.colorHex, colorHex) & 0xFFFFFF
        weight = get(.weight, weight)
        background = get(.background, background)
        corner = get(.corner, corner)
        marginX = get(.marginX, marginX).clamped(to: Self.marginRange)
        marginY = get(.marginY, marginY).clamped(to: Self.marginRange)
        dateMode = get(.dateMode, dateMode)
        dateStyle = get(.dateStyle, dateStyle)
        use24Hour = get(.use24Hour, use24Hour)
        showCoordinate = get(.showCoordinate, showCoordinate)
        coordinateFormat = get(.coordinateFormat, coordinateFormat)
        decimalPlaces = get(.decimalPlaces, decimalPlaces).clamped(to: Self.decimalRange)
    }
}

extension Comparable {
    func clamped(to r: ClosedRange<Self>) -> Self { min(max(self, r.lowerBound), r.upperBound) }
}

/// 設定變更後立即存檔
final class SettingsStore: ObservableObject {
    private static let key = "watermarkSettings"
    private let defaults: UserDefaults

    @Published var watermark: WatermarkSettings {
        didSet {
            guard watermark != oldValue, let data = try? JSONEncoder().encode(watermark) else { return }
            defaults.set(data, forKey: Self.key)
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        watermark = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(WatermarkSettings.self, from: $0) } ?? WatermarkSettings()
    }
}
