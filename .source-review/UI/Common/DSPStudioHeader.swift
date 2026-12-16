import SwiftUI

struct DSPStudioHeader: View {
    let eyebrow: String
    let title: String
    let subtitle: String
    var icon: String = "waveform.path"

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 13).fill(LinearGradient(colors: [.cyan.opacity(0.28), .blue.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: icon).font(.system(size: 23, weight: .semibold)).foregroundStyle(.cyan)
            }
            .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 3) {
                Text(eyebrow.uppercased()).font(.system(size: 9, weight: .heavy, design: .rounded)).tracking(1.4).foregroundStyle(.cyan)
                Text(title).font(.system(size: 21, weight: .bold, design: .rounded)).foregroundStyle(.primary)
                Text(subtitle).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(LinearGradient(colors: [Color.cyan.opacity(0.13), Color.blue.opacity(0.07), Color.white.opacity(0.025)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 17))
        .overlay(RoundedRectangle(cornerRadius: 17).stroke(Color.cyan.opacity(0.2), lineWidth: 1))
    }
}
