import AVFoundation
import Photos
import UIKit

enum FlashSetting: String, CaseIterable {
    case off, auto, on
    var mode: AVCaptureDevice.FlashMode {
        switch self {
        case .off: return .off
        case .auto: return .auto
        case .on: return .on
        }
    }
}

final class CameraModel: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate {
    enum Status: Equatable { case starting, ready, denied, interrupted, failed }

    static let maxPending = 4       // 同時處理的上限，避免連拍時記憶體不足

    // 以下只在主執行緒讀寫
    @Published private(set) var status = Status.starting
    @Published private(set) var isFront = false
    @Published private(set) var hasFlash = false
    @Published private(set) var zoomScale = ZoomScale.single
    @Published private(set) var zoom: CGFloat = 1
    @Published private(set) var pendingCount = 0
    @Published private(set) var savedCount = 0
    @Published private(set) var lastPhoto: UIImage?
    @Published var errorMessage: String?
    @Published var flash = FlashSetting(rawValue: UserDefaults.standard.string(forKey: "flash") ?? "") ?? .off {
        didSet { UserDefaults.standard.set(flash.rawValue, forKey: "flash") }
    }

    let session = AVCaptureSession()

    // 以下只在 queue 讀寫
    private let queue = DispatchQueue(label: "camera.session")
    private let output = AVCapturePhotoOutput()
    private var input: AVCaptureDeviceInput?

    private let processing = DispatchQueue(label: "camera.processing", qos: .userInitiated)
    private let lock = NSLock()
    private var shots: [Int64: Shot] = [:]

    override init() {
        super.init()
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(interrupted), name: .AVCaptureSessionWasInterrupted, object: session)
        nc.addObserver(self, selector: #selector(resumed), name: .AVCaptureSessionInterruptionEnded, object: session)
        nc.addObserver(self, selector: #selector(runtimeError), name: .AVCaptureSessionRuntimeError, object: session)
        nc.addObserver(self, selector: #selector(subjectChanged), name: .AVCaptureDeviceSubjectAreaDidChange, object: nil)
    }

    // MARK: 啟動與切換鏡頭

    func start() {
        AVCaptureDevice.requestAccess(for: .video) { ok in
            guard ok else {
                DispatchQueue.main.async { self.status = .denied }
                return
            }
            self.queue.async {
                guard self.input == nil else { return }
                self.configure(front: false)
            }
        }
    }

    func switchCamera() {
        guard status == .ready, pendingCount == 0 else { return }
        status = .starting
        let front = !isFront
        queue.async { self.configure(front: front) }
    }

    private static func device(front: Bool) -> AVCaptureDevice? {
        if front { return .default(.builtInWideAngleCamera, for: .video, position: .front) }
        // 組合鏡頭會依倍率自動切換超廣角、主鏡頭、望遠
        let types: [AVCaptureDevice.DeviceType] = [
            .builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera
        ]
        return types.lazy.compactMap { AVCaptureDevice.default($0, for: .video, position: .back) }.first
    }

    private func configure(front: Bool) {
        let old = input
        guard let device = Self.device(front: front), let new = try? AVCaptureDeviceInput(device: device) else {
            finishConfigure(old != nil)
            return
        }
        session.beginConfiguration()
        session.sessionPreset = .photo
        if let old { session.removeInput(old) }
        if session.canAddInput(new) {
            session.addInput(new)
            input = new
        } else if let old, session.canAddInput(old) {
            session.addInput(old)
        }
        if session.outputs.isEmpty, session.canAddOutput(output) {
            session.addOutput(output)
            output.maxPhotoQualityPrioritization = .balanced
        }
        session.commitConfiguration()
        if !session.isRunning { session.startRunning() }
        finishConfigure(input != nil && !session.outputs.isEmpty)
    }

    private func finishConfigure(_ ok: Bool) {
        guard ok, let device = input?.device else {
            DispatchQueue.main.async { self.status = .failed }
            return
        }
        let front = device.position == .front
        let scale = ZoomScale(minFactor: device.minAvailableVideoZoomFactor,
                              maxFactor: device.maxAvailableVideoZoomFactor,
                              switchOvers: device.virtualDeviceSwitchOverVideoZoomFactors.map { CGFloat(truncating: $0) },
                              hasUltraWide: device.constituentDevices.contains { $0.deviceType == .builtInUltraWideCamera },
                              isFront: front)
        locked(device) { $0.videoZoomFactor = scale.deviceFactor(1) }
        focus(device, at: CGPoint(x: 0.5, y: 0.5), continuous: true)
        let flash = output.supportedFlashModes.contains(.on)
        let interrupted = session.isInterrupted
        DispatchQueue.main.async {
            self.isFront = front
            self.hasFlash = flash
            self.zoomScale = scale
            self.zoom = 1
            self.status = interrupted ? .interrupted : .ready
        }
    }

    private func locked(_ device: AVCaptureDevice, _ body: (AVCaptureDevice) -> Void) {
        guard (try? device.lockForConfiguration()) != nil else { return }
        body(device)
        device.unlockForConfiguration()
    }

    // MARK: 縮放、對焦、曝光

    func setZoom(_ display: CGFloat, animated: Bool) {
        let value = zoomScale.clamp(display)
        guard status == .ready, value != zoom else { return }
        zoom = value
        let factor = zoomScale.deviceFactor(value)
        queue.async {
            guard let device = self.input?.device else { return }
            self.locked(device) { d in
                let f = factor.clamped(to: d.minAvailableVideoZoomFactor...d.maxAvailableVideoZoomFactor)
                if animated {
                    d.ramp(toVideoZoomFactor: f, withRate: 12)
                } else {
                    if d.isRampingVideoZoom { d.cancelVideoZoomRamp() }
                    d.videoZoomFactor = f
                }
            }
        }
    }

    func focus(at point: CGPoint) {
        queue.async {
            guard let device = self.input?.device else { return }
            self.focus(device, at: point, continuous: false)
        }
    }

    func setExposureBias(_ bias: Float) {
        queue.async {
            guard let device = self.input?.device else { return }
            self.locked(device) { d in
                d.setExposureTargetBias(min(max(bias, d.minExposureTargetBias), d.maxExposureTargetBias))
            }
        }
    }

    private func focus(_ device: AVCaptureDevice, at point: CGPoint, continuous: Bool) {
        locked(device) { d in
            let focusMode: AVCaptureDevice.FocusMode = continuous ? .continuousAutoFocus : .autoFocus
            if d.isFocusPointOfInterestSupported { d.focusPointOfInterest = point }
            if d.isFocusModeSupported(focusMode) { d.focusMode = focusMode }
            if d.isExposurePointOfInterestSupported { d.exposurePointOfInterest = point }
            if d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure }
            d.setExposureTargetBias(0)
            d.isSubjectAreaChangeMonitoringEnabled = !continuous
        }
    }

    // MARK: 中斷與恢復

    /// 畫面內容大幅改變時，恢復自動對焦
    @objc private func subjectChanged(_ n: Notification) {
        queue.async {
            guard let device = self.input?.device, n.object as? AVCaptureDevice == device else { return }
            self.focus(device, at: CGPoint(x: 0.5, y: 0.5), continuous: true)
        }
    }

    @objc private func interrupted() {
        DispatchQueue.main.async { if self.status == .ready { self.status = .interrupted } }
    }

    @objc private func resumed() {
        DispatchQueue.main.async { if self.status == .interrupted { self.status = .ready } }
    }

    @objc private func runtimeError() {
        queue.async {
            if !self.session.isRunning { self.session.startRunning() }
            let ok = self.session.isRunning
            DispatchQueue.main.async { if self.status != .denied { self.status = ok ? .ready : .failed } }
        }
    }

    // MARK: 拍照

    var canShoot: Bool { status == .ready && pendingCount < Self.maxPending }

    func capture(_ shot: Shot) {
        guard canShoot else { return }
        pendingCount += 1
        let flashMode = flash.mode
        queue.async {
            guard self.session.isRunning, let conn = self.output.connection(with: .video),
                  conn.isEnabled, conn.isActive else {
                self.finish(error: "拍照失敗，請再試一次")
                return
            }
            if #available(iOS 17.0, *) {
                if conn.isVideoRotationAngleSupported(90) { conn.videoRotationAngle = 90 }
            } else if conn.isVideoOrientationSupported {
                conn.videoOrientation = .portrait
            }
            let settings = AVCapturePhotoSettings()
            settings.photoQualityPrioritization = .balanced
            if self.output.supportedFlashModes.contains(flashMode) { settings.flashMode = flashMode }
            self.lock.lock()
            self.shots[settings.uniqueID] = shot
            self.lock.unlock()
            self.output.capturePhoto(with: settings, delegate: self)
        }
    }

    private func takeShot(_ id: Int64) -> Shot? {
        lock.lock()
        defer { lock.unlock() }
        return shots.removeValue(forKey: id)
    }

    private func finish(error: String?, preview: UIImage? = nil) {
        DispatchQueue.main.async {
            self.pendingCount -= 1
            if let error {
                self.errorMessage = error
            } else {
                self.savedCount += 1
                self.lastPhoto = preview
            }
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard let shot = takeShot(photo.resolvedSettings.uniqueID) else { return }
        guard error == nil, let data = photo.fileDataRepresentation() else {
            finish(error: "拍照失敗，請再試一次")
            return
        }
        let metadata = photo.metadata
        processing.async {
            autoreleasepool {
                guard let result = PhotoProcessor.process(data: data, metadata: metadata, shot: shot) else {
                    self.finish(error: "照片處理失敗，請再拍一次")
                    return
                }
                do {
                    try PHPhotoLibrary.shared().performChangesAndWait {
                        let req = PHAssetCreationRequest.forAsset()
                        req.addResource(with: .photo, data: result.jpeg, options: nil)
                        req.location = shot.location
                        req.creationDate = shot.date
                    }
                    self.finish(error: nil, preview: result.preview)
                } catch {
                    self.finish(error: "存檔失敗，請檢查儲存空間與照片權限")
                }
            }
        }
    }

    /// 沒有收到照片就結束時，也要回報失敗
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolved: AVCaptureResolvedPhotoSettings,
                     error: Error?) {
        if takeShot(resolved.uniqueID) != nil { finish(error: "拍照失敗，請再試一次") }
    }
}
