import AVFoundation
import SwiftUI

final class PreviewUIView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

    /// 畫面座標、鏡頭座標
    var onTap: ((CGPoint, CGPoint) -> Void)?
    var onPinch: ((_ began: Bool, _ scale: CGFloat) -> Void)?
    var onDrag: ((_ began: Bool, _ translation: CGPoint) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        previewLayer.videoGravity = .resizeAspectFill
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap)))
        addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinch)))
        let pan = UIPanGestureRecognizer(target: self, action: #selector(drag))
        pan.maximumNumberOfTouches = 1
        addGestureRecognizer(pan)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func tap(_ g: UITapGestureRecognizer) {
        let p = g.location(in: self)
        onTap?(p, previewLayer.captureDevicePointConverted(fromLayerPoint: p))
    }

    @objc private func pinch(_ g: UIPinchGestureRecognizer) {
        if g.state == .began || g.state == .changed { onPinch?(g.state == .began, g.scale) }
    }

    @objc private func drag(_ g: UIPanGestureRecognizer) {
        if g.state == .began || g.state == .changed { onDrag?(g.state == .began, g.translation(in: self)) }
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    let onTap: (CGPoint, CGPoint) -> Void
    let onPinch: (Bool, CGFloat) -> Void
    let onDrag: (Bool, CGPoint) -> Void

    func makeUIView(context: Context) -> PreviewUIView {
        let v = PreviewUIView()
        v.previewLayer.session = session
        return v
    }

    func updateUIView(_ v: PreviewUIView, context: Context) {
        v.onTap = onTap
        v.onPinch = onPinch
        v.onDrag = onDrag
    }
}
