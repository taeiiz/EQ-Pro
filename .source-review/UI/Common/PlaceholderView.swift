import SwiftUI

/// หน้าเปล่าสำหรับแท็บที่จะทำในเฟสถัดไป
struct PlaceholderView: View {
    let title: String
    let icon: String
    let phase: String

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 48))
                    .foregroundStyle(.secondary)
                Text("ยังไม่เปิดใช้งาน")
                    .font(.headline)
                Text(phase)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle(title)
        }
    }
}
