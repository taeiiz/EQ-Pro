import SwiftUI

/// แถบ "กำลังโหลดเพลงออนไลน์" (แสดงเฉพาะระหว่างดาวน์โหลดลงแคช)
struct DownloadBannerView: View {
    @EnvironmentObject private var monitor: DownloadMonitor

    var body: some View {
        if let title = monitor.title {
            VStack(spacing: 4) {
                HStack {
                    Image(systemName: "arrow.down.circle")
                    Text("กำลังโหลด \(title)").lineLimit(1)
                    Spacer()
                    if let f = monitor.fraction {
                        Text("\(Int(f * 100))%").monospacedDigit()
                    }
                }
                .font(.footnote)
                if let f = monitor.fraction {
                    ProgressView(value: f)
                } else {
                    ProgressView().progressViewStyle(.linear)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("กำลังโหลดเพลง \(title)")
        }
    }
}
