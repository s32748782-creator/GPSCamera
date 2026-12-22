import Photos
import SwiftUI

func openAppSettings() {
    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
}

struct CameraView: View {
    @EnvironmentObject private var settings: SettingsStore
    @StateObject private var camera = CameraModel()
    @StateObject private var location = LocationModel()
    @StateObject private var orient = OrientationModel()

    @State private var now = Date()
    @State private var flashScreen = false
    @State private var toast: String?
    @State private var toastID = 0
    @State private var focusPoint: CGPoint?
    @State private var focusID = 0
    @State private var bias: CGFloat = 0
    @State private var dragStartBias: CGFloat = 0
    @State private var pinchStart: CGFloat = 1
    @State private var showSettings = false
    @State private var showReview = false
    @State private var permissionAlert: String?
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var rotation: Angle { .degrees(orient.rotation) }

    var body: some View {
        GeometryReader { geo in
            // 小螢幕（iPhone SE）縮小取景，控制列才不會被擠出畫面
            let h = max(min(geo.size.width * 4 / 3, geo.size.height - 48 - 44 - 92), 100)
            let w = h * 3 / 4
            VStack(spacing: 0) {
                topBar.frame(height: 48)
                preview(width: w, height: h)
                zoomBar.frame(height: 44)
                Spacer(minLength: 0)
                bottomBar.frame(height: 92)
                Spacer(minLength: 0)
            }
            .frame(width: geo.size.width)
        }
        .background(Color.black.ignoresSafeArea())
        .onAppear(perform: start)
        .onReceive(timer) {
            now = $0
            location.tick(now: $0)
        }
        .onChange(of: camera.savedCount) { _ in show("已存到照片") }
        .onChange(of: camera.errorMessage) { message in
            guard let message else { return }
            show(message, seconds: 3)
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            camera.errorMessage = nil
        }
        .onChange(of: camera.isFront) { _ in focusPoint = nil }
        .animation(.easeInOut(duration: 0.25), value: orient.rotation)
        .animation(.easeInOut(duration: 0.2), value: toast)
        .sheet(isPresented: $showSettings) {
            SettingsView(coordinate: location.fix?.coordinate).environmentObject(settings)
        }
        .fullScreenCover(isPresented: $showReview) {
            if let photo = camera.lastPhoto { PhotoReviewView(image: photo) }
        }
        .alert("需要權限", isPresented: Binding(get: { permissionAlert != nil }, set: { if !$0 { permissionAlert = nil } })) {
            Button("前往設定", action: openAppSettings)
            Button("取消", role: .cancel) {}
        } message: {
            Text(permissionAlert ?? "")
        }
    }

    private func start() {
        camera.start()
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { _ in
            DispatchQueue.main.async { location.start() }
        }
    }

    // MARK: 取景

    private func preview(width w: CGFloat, height h: CGFloat) -> some View {
        let rotated = orient.rotation != 0
        return ZStack {
            CameraPreview(session: camera.session, onTap: tapped, onPinch: pinched, onDrag: dragged)
            WatermarkCanvas(lines: WatermarkText.lines(coordinate: location.fix?.coordinate, date: now,
                                                       settings: settings.watermark),
                            settings: settings.watermark)
                .frame(width: rotated ? h : w, height: rotated ? w : h)
                .rotationEffect(rotation)
                .frame(width: w, height: h)
                .allowsHitTesting(false)
            if let p = focusPoint {
                focusIndicator.position(p).allowsHitTesting(false)
            }
            Color.white.opacity(flashScreen ? 0.8 : 0).allowsHitTesting(false)
            statusOverlay
            if let toast {
                Text(toast)
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(Capsule().fill(Color.black.opacity(0.7)))
                    .rotationEffect(rotation)
                    .allowsHitTesting(false)
            }
        }
        .foregroundColor(.white)
        .frame(width: w, height: h)
        .clipped()
    }

    private var focusIndicator: some View {
        VStack(spacing: 4) {
            Rectangle().stroke(Color.yellow, lineWidth: 1.5).frame(width: 72, height: 72)
            Label(String(format: "%+.1f", Double(bias)), systemImage: "sun.max.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.yellow)
                .shadow(radius: 2)
        }
        .rotationEffect(rotation)
    }

    @ViewBuilder private var statusOverlay: some View {
        switch camera.status {
        case .denied:
            VStack(spacing: 14) {
                Text("需要相機權限才能拍照")
                Button("前往設定", action: openAppSettings).buttonStyle(.borderedProminent)
            }
        case .failed: Text("相機無法啟動，請重新開啟 App")
        case .interrupted: Text("相機暫時無法使用")
        case .starting, .ready: EmptyView()
        }
    }

    // MARK: 控制列

    private var topBar: some View {
        HStack {
            Button(action: nextFlash) {
                Image(systemName: flashIcon)
                    .foregroundColor(camera.flash == .off ? .white : .yellow)
                    .rotationEffect(rotation)
                    .frame(width: 48, height: 48)
            }
            .opacity(camera.hasFlash ? 1 : 0)
            .disabled(!camera.hasFlash)
            .accessibilityLabel("閃光燈")
            .accessibilityValue(["off": "關閉", "auto": "自動", "on": "開啟"][camera.flash.rawValue] ?? "")
            Spacer()
            gpsPill
            Spacer()
            Button { showSettings = true } label: {
                Image(systemName: "gearshape.fill")
                    .rotationEffect(rotation)
                    .frame(width: 48, height: 48)
            }
            .accessibilityLabel("設定")
        }
        .font(.system(size: 20))
        .foregroundColor(.white)
        .padding(.horizontal, 8)
    }

    private var flashIcon: String {
        switch camera.flash {
        case .off: return "bolt.slash.fill"
        case .auto: return "bolt.badge.a.fill"
        case .on: return "bolt.fill"
        }
    }

    private var gpsPill: some View {
        let info: (String, Color) = {
            if location.denied { return ("定位未開啟", .red) }
            if location.reducedAccuracy { return ("僅約略位置", .red) }
            guard let fix = location.fix else { return ("無定位", .yellow) }
            let a = Int(fix.horizontalAccuracy.rounded())
            if a <= 10 { return ("±\(a)m 精準", .green) }
            if a <= 30 { return ("±\(a)m 普通", .yellow) }
            return ("±\(a)m 偏差大", .red)
        }()
        return Button {
            if location.denied {
                permissionAlert = "請在「設定」允許使用位置，照片才能加上經緯度。"
            } else if location.reducedAccuracy {
                permissionAlert = "請在「設定」的位置選項開啟「精確位置」，否則座標可能相差數公里。"
            }
        } label: {
            Label(info.0, systemImage: "location.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(info.1)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill(Color(white: 0.2)))
        }
    }

    private var zoomBar: some View {
        let active = camera.zoomScale.activeStop(camera.zoom)
        return HStack(spacing: 8) {
            ForEach(camera.zoomScale.stops, id: \.self) { stop in
                let on = stop == active
                Button { camera.setZoom(stop, animated: true) } label: {
                    Text(ZoomScale.label(on ? camera.zoom : stop) + (on ? "×" : ""))
                        .font(.system(size: on ? 13 : 12, weight: .semibold))
                        .foregroundColor(on ? .yellow : .white)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(Color(white: 0.2)))
                        .rotationEffect(rotation)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("\(ZoomScale.label(stop)) 倍")
            }
        }
        .opacity(camera.status == .ready ? 1 : 0.3)
    }

    private var bottomBar: some View {
        HStack {
            Button { showReview = true } label: {
                Group {
                    if let photo = camera.lastPhoto {
                        Image(uiImage: photo).resizable().scaledToFill()
                    } else {
                        Color(white: 0.15)
                    }
                }
                .frame(width: 54, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay { if camera.pendingCount > 0 { ProgressView().tint(.white) } }
                .rotationEffect(rotation)
            }
            .disabled(camera.lastPhoto == nil)
            .accessibilityLabel("查看上一張照片")
            Spacer()
            Button(action: shoot) {
                ZStack {
                    Circle().stroke(Color.white, lineWidth: 4).frame(width: 76, height: 76)
                    Circle().fill(Color.white).frame(width: 62, height: 62)
                }
            }
            .disabled(!camera.canShoot)
            .opacity(camera.canShoot ? 1 : 0.3)
            .accessibilityLabel("拍照")
            Spacer()
            Button(action: camera.switchCamera) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 22))
                    .foregroundColor(.white)
                    .frame(width: 54, height: 54)
                    .background(Circle().fill(Color(white: 0.2)))
                    .rotationEffect(rotation)
            }
            .accessibilityLabel("切換前後鏡頭")
        }
        .padding(.horizontal, 28)
    }

    // MARK: 動作

    private func shoot() {
        guard camera.canShoot else { return }
        let photos = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        guard photos != .denied, photos != .restricted else {
            permissionAlert = "請在「設定」允許加入照片，拍好的照片才能儲存。"
            return
        }
        let date = Date(), loc = location.current()
        camera.capture(Shot(date: date,
                            // 前鏡頭面向使用者，轉正方向相反
                            rotation: camera.isFront ? -orient.rotation : orient.rotation,
                            location: loc,
                            lines: WatermarkText.lines(coordinate: loc?.coordinate, date: date,
                                                       settings: settings.watermark),
                            settings: settings.watermark))
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.easeOut(duration: 0.05)) { flashScreen = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            withAnimation(.easeIn(duration: 0.25)) { flashScreen = false }
        }
    }

    private func nextFlash() {
        let all = FlashSetting.allCases
        camera.flash = all[(all.firstIndex(of: camera.flash)! + 1) % all.count]
    }

    private func show(_ text: String, seconds: Double = 1.2) {
        toast = text
        toastID += 1
        let id = toastID
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { if id == toastID { toast = nil } }
    }

    private func tapped(_ point: CGPoint, _ devicePoint: CGPoint) {
        guard camera.status == .ready else { return }
        bias = 0
        focusPoint = point
        camera.focus(at: devicePoint)
        keepFocusIndicator()
    }

    private func pinched(_ began: Bool, _ scale: CGFloat) {
        if began { pinchStart = camera.zoom }
        camera.setZoom(pinchStart * scale, animated: false)
    }

    /// 對焦框出現時，往上拖變亮、往下拖變暗（以使用者看到的方向為準）
    private func dragged(_ began: Bool, _ t: CGPoint) {
        guard focusPoint != nil else { return }
        if began { dragStartBias = bias }
        let up = orient.rotation == 90 ? t.x : orient.rotation == -90 ? -t.x : -t.y
        bias = (dragStartBias + up / 100).clamped(to: -2...2)
        camera.setExposureBias(Float(bias))
        keepFocusIndicator()
    }

    private func keepFocusIndicator() {
        focusID += 1
        let id = focusID
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { if id == focusID { focusPoint = nil } }
    }
}
