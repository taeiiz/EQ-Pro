import SwiftUI

/// Shared EQApp visual identity used by the player and compact player.
struct EQBrandMark: View {
    var size: CGFloat = 40

    private let heights: [CGFloat] = [0.34, 0.56, 0.82, 1.00, 0.76, 0.52, 0.36]
    private let colors: [Color] = [
        Color(red: 0.10, green: 0.88, blue: 1.00),
        Color(red: 0.12, green: 0.66, blue: 1.00),
        Color(red: 0.30, green: 0.48, blue: 1.00),
        Color(red: 0.66, green: 0.34, blue: 1.00),
        Color(red: 0.91, green: 0.28, blue: 0.91),
        Color(red: 1.00, green: 0.39, blue: 0.48),
        Color(red: 1.00, green: 0.67, blue: 0.20)
    ]

    var body: some View {
        HStack(alignment: .center, spacing: max(2, size * 0.055)) {
            ForEach(heights.indices, id: \.self) { index in
                Capsule(style: .continuous)
                    .fill(LinearGradient(
                        colors: [colors[index], colors[index].opacity(0.58)],
                        startPoint: .top,
                        endPoint: .bottom
                    ))
                    .frame(width: max(3, size * 0.085), height: size * heights[index])
                    .shadow(color: colors[index].opacity(0.55), radius: size * 0.07)
            }
        }
        .frame(width: size, height: size, alignment: .center)
        .accessibilityHidden(true)
    }
}

struct EQBrandArtwork: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(LinearGradient(
                    colors: [Color(red: 0.025, green: 0.055, blue: 0.16),
                             Color(red: 0.075, green: 0.035, blue: 0.19),
                             Color(red: 0.015, green: 0.025, blue: 0.09)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))

            Circle()
                .fill(Color.cyan.opacity(0.22))
                .frame(width: 190, height: 190)
                .blur(radius: 58)
                .offset(x: -78, y: 22)

            Circle()
                .fill(Color.purple.opacity(0.24))
                .frame(width: 190, height: 190)
                .blur(radius: 60)
                .offset(x: 82, y: -34)

            Circle()
                .stroke(LinearGradient(colors: [.cyan.opacity(0.55), .purple.opacity(0.45)],
                                       startPoint: .leading, endPoint: .trailing), lineWidth: 1)
                .padding(22)

            Circle()
                .stroke(Color.white.opacity(0.10), lineWidth: 1)
                .padding(42)

            VStack(spacing: 17) {
                EQBrandMark(size: 116)
                VStack(spacing: 4) {
                    Text("EQAPP")
                        .font(.system(size: 25, weight: .black, design: .rounded))
                        .tracking(5)
                        .foregroundStyle(.white)
                    Text("PRECISION AUDIO")
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .tracking(3.2)
                        .foregroundStyle(Color.cyan.opacity(0.88))
                }
            }
            .shadow(color: .black.opacity(0.28), radius: 12, y: 5)
        }
        .aspectRatio(1, contentMode: .fit)
        .overlay {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .stroke(Color.white.opacity(0.12), lineWidth: 1)
        }
        .shadow(color: Color.blue.opacity(0.18), radius: 24, y: 12)
        .accessibilityLabel("EQApp Precision Audio")
    }
}
