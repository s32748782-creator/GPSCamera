import CoreLocation
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @State private var confirmReset = false
    let coordinate: CLLocationCoordinate2D?

    private var s: Binding<WatermarkSettings> { $store.watermark }

    private var color: Binding<Color> {
        Binding(get: { Color(uiColor: UIColor(hex: store.watermark.colorHex)) },
                set: { store.watermark.colorHex = UIColor($0).hex })
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                preview
                Form {
                    textSection
                    positionSection
                    dateSection
                    coordinateSection
                    Section { Button("恢復預設值", role: .destructive) { confirmReset = true } }
                }
            }
            .navigationTitle("浮水印設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
            .confirmationDialog("要恢復所有預設值嗎？", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("恢復預設值", role: .destructive) { store.watermark = WatermarkSettings() }
            }
        }
    }

    private var preview: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.45, green: 0.65, blue: 0.85), Color(red: 0.35, green: 0.5, blue: 0.35)],
                           startPoint: .top, endPoint: .bottom)
            TimelineView(.periodic(from: .now, by: 1)) { t in
                WatermarkCanvas(lines: WatermarkText.lines(
                                    coordinate: coordinate ?? CLLocationCoordinate2D(latitude: 25.033964, longitude: 121.564468),
                                    date: t.date, settings: store.watermark),
                                settings: store.watermark)
            }
        }
        .aspectRatio(4 / 3, contentMode: .fit)
        .frame(maxHeight: 210)
        .padding(.vertical, 10)
        .accessibilityLabel("浮水印預覽")
    }

    private var textSection: some View {
        Section("文字") {
            slider("大小", s.fontRatio, WatermarkSettings.fontRange)
            ColorPicker("顏色", selection: color, supportsOpacity: false)
            Picker("粗細", selection: s.weight) {
                Text("一般").tag(TextWeight.regular)
                Text("中等").tag(TextWeight.semibold)
                Text("粗體").tag(TextWeight.bold)
            }
            Picker("背景", selection: s.background) {
                Text("無").tag(TextBackground.none)
                Text("陰影").tag(TextBackground.shadow)
                Text("半透明底").tag(TextBackground.box)
            }
        }
    }

    private var positionSection: some View {
        Section("位置") {
            Picker("角落", selection: s.corner) {
                Text("左上").tag(Corner.topLeft)
                Text("右上").tag(Corner.topRight)
                Text("左下").tag(Corner.bottomLeft)
                Text("右下").tag(Corner.bottomRight)
            }
            .pickerStyle(.segmented)
            slider("左右邊距", s.marginX, WatermarkSettings.marginRange)
            slider("上下邊距", s.marginY, WatermarkSettings.marginRange)
        }
    }

    private var dateSection: some View {
        Section("日期時間") {
            Picker("顯示", selection: s.dateMode) {
                Text("不顯示").tag(DateMode.off)
                Text("只有日期").tag(DateMode.date)
                Text("到幾點幾分").tag(DateMode.minute)
                Text("到秒").tag(DateMode.second)
            }
            if store.watermark.dateMode != .off {
                Picker("日期格式", selection: s.dateStyle) {
                    Text("2026-01-31").tag(DateStyle.dash)
                    Text("2026/01/31").tag(DateStyle.slash)
                    Text("2026年1月31日").tag(DateStyle.chinese)
                }
            }
            if store.watermark.dateMode == .minute || store.watermark.dateMode == .second {
                Toggle("24 小時制", isOn: s.use24Hour)
            }
        }
    }

    private var coordinateSection: some View {
        Section {
            Toggle("顯示經緯度", isOn: s.showCoordinate)
            if store.watermark.showCoordinate {
                Picker("格式", selection: s.coordinateFormat) {
                    Text("十進位").tag(CoordinateFormat.decimal)
                    Text("度分秒").tag(CoordinateFormat.dms)
                }
                if store.watermark.coordinateFormat == .decimal {
                    Stepper("小數 \(store.watermark.decimalPlaces) 位", value: s.decimalPlaces,
                            in: WatermarkSettings.decimalRange)
                }
            }
        } header: {
            Text("經緯度")
        } footer: {
            Text("關閉後只是不印在照片上，照片檔案仍會記錄拍攝位置。")
        }
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack {
            Text(title).frame(width: 76, alignment: .leading)
            Slider(value: value, in: range).accessibilityLabel(title)
        }
    }
}
