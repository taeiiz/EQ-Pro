import SwiftUI

/// สไลเดอร์แนวตั้งสำหรับ 1 แบนด์: ลากเพื่อปรับ, แตะสองครั้งเพื่อรีเซ็ตเป็น 0 dB
/// รองรับ VoiceOver (swipe ขึ้น/ลง ปรับทีละ 1 dB)
struct VerticalGainSlider: View {
    let frequencyLabel: String
    let value: Float
    let range: ClosedRange<Float>
    let isEnabled: Bool
    let onChange: (Float) -> Void
    let onReset: () -> Void

    @Environment(\.verticalSizeClass) private var verticalSizeClass
    private var trackHeight: CGFloat { verticalSizeClass == .compact ? 112 : 160 }
    private let step: Float = 0.5

    private var valueText: String {
        value == 0 ? "0" : String(format: "%+.1f", value)
    }

    var body: some View {
        VStack(spacing: 6) {
            Text(valueText)
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(height: 14)

            GeometryReader { geo in
                let h = geo.size.height
                let span = range.upperBound - range.lowerBound
                let fraction = CGFloat((value - range.lowerBound) / span)

                ZStack {
                    Capsule()
                        .fill(Color.secondary.opacity(0.25))
                        .frame(width: 4)
                    Rectangle()                       // เส้น 0 dB
                        .fill(Color.secondary.opacity(0.6))
                        .frame(width: 14, height: 1)
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 22, height: 22)
                        .position(x: geo.size.width / 2, y: h * (1 - fraction))
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { g in
                        guard isEnabled, h > 0 else { return }
                        let f = 1 - min(max(g.location.y / h, 0), 1)
                        let raw = range.lowerBound + Float(f) * span
                        onChange((raw / step).rounded() * step)
                    }
                )
                .simultaneousGesture(
                    TapGesture(count: 2).onEnded { if isEnabled { onReset() } }
                )
            }
            .frame(height: trackHeight)

            Text(frequencyLabel)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .frame(height: 14)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(frequencyLabel) เฮิรตซ์")
        .accessibilityValue(String(format: "%.1f เดซิเบล", value))
        .accessibilityAdjustableAction { direction in
            guard isEnabled else { return }
            switch direction {
            case .increment: onChange(value + 1)
            case .decrement: onChange(value - 1)
            @unknown default: break
            }
        }
    }
}
