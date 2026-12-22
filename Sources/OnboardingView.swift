import SwiftUI

/// 第一次開啟：先說明用途，按「繼續」後系統才詢問權限
struct OnboardingView: View {
    let onContinue: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            Spacer()
            Text("定位相機").font(.largeTitle.bold())
            Text("拍照時自動加上經緯度與日期時間。接下來會詢問三項權限：")
                .foregroundColor(.secondary)
            row("camera.fill", "相機", "用來拍攝照片")
            row("photo.on.rectangle", "照片", "把拍好的照片存進相簿，不會讀取你的其他照片")
            row("location.fill", "位置", "在照片加上拍攝地點，只在使用 App 時取得")
            Text("照片與位置只留在你的手機，不會上傳。")
                .font(.footnote).foregroundColor(.secondary)
            Spacer()
            Button(action: onContinue) {
                Text("繼續").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
    }

    private func row(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 16) {
            Image(systemName: icon).font(.title2).foregroundColor(.accentColor).frame(width: 36)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundColor(.secondary)
            }
        }
    }
}
