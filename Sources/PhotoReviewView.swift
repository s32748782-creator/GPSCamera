import SwiftUI

/// 檢視最後拍的一張（只有「加入照片」權限，無法讀取相簿裡的其他照片）
struct PhotoReviewView: View {
    @Environment(\.dismiss) private var dismiss
    let image: UIImage

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            ZoomableImage(image: image).ignoresSafeArea()
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color.black.opacity(0.5)))
            }
            .padding()
            .accessibilityLabel("關閉")
        }
    }
}

private struct ZoomableImage: UIViewRepresentable {
    let image: UIImage

    final class Coordinator: NSObject, UIScrollViewDelegate {
        let imageView = UIImageView()
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView()
        scroll.delegate = context.coordinator
        scroll.maximumZoomScale = 5
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        let v = context.coordinator.imageView
        v.image = image
        v.contentMode = .scaleAspectFit
        v.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(v)
        NSLayoutConstraint.activate([
            v.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            v.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            v.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            v.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            v.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            v.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor)
        ])
        return scroll
    }

    func updateUIView(_ uiView: UIScrollView, context: Context) {}
}
