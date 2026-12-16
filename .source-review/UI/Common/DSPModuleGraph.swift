import SwiftUI

/// Parameter-driven visualization for DSP modules. These are model/control plots,
/// not measurements of the final output signal; the live analyzer is shown separately.
struct DSPModuleGraph: View {
    enum Style { case lowShelf, highPass, modulation, echo, stereo, dynamics, gate, limiter, crossover, pitch, graphicEQ }

    let title: String
    let detail: String
    let style: Style
    let values: [Float]
    var enabled = true

    private var v: [Double] { values.map { Double($0.isFinite ? $0 : 0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title.uppercased()).font(.system(size: 9, weight: .bold, design: .rounded)).tracking(1.0)
                Spacer()
                Text(enabled ? "CONTROL RESPONSE" : "BYPASSED")
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .foregroundStyle(enabled ? Color.cyan : Color.secondary)
            }
            Canvas { context, size in
                let plot = CGRect(x: 0, y: 0, width: size.width, height: size.height)
                for i in 0...4 {
                    let x = size.width * CGFloat(i) / 4
                    var p = Path(); p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height))
                    context.stroke(p, with: .color(.white.opacity(0.09)), lineWidth: 0.6)
                }
                for i in 0...2 {
                    let y = size.height * CGFloat(i) / 2
                    var p = Path(); p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y))
                    context.stroke(p, with: .color(.white.opacity(0.09)), lineWidth: 0.6)
                }
                let points = makePoints(in: plot)
                guard points.count > 1 else { return }
                var line = Path(); line.move(to: points[0])
                for point in points.dropFirst() { line.addLine(to: point) }
                if enabled {
                    var fill = line
                    fill.addLine(to: CGPoint(x: size.width, y: size.height))
                    fill.addLine(to: CGPoint(x: 0, y: size.height)); fill.closeSubpath()
                    context.fill(fill, with: .linearGradient(Gradient(colors: [Color.cyan.opacity(0.28), Color.blue.opacity(0.015)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                    context.stroke(line, with: .color(.cyan), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                } else {
                    context.stroke(line, with: .color(.gray.opacity(0.65)), style: StrokeStyle(lineWidth: 1.4, dash: [4, 3]))
                }
            }
            .frame(height: 78)
            Text(detail).font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(2)
        }
        .padding(10)
        .background(Color.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.cyan.opacity(0.12), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    private func makePoints(in rect: CGRect) -> [CGPoint] {
        let count = 96
        return (0..<count).map { index in
            let x = Double(index) / Double(count - 1)
            let y: Double
            switch style {
            case .lowShelf:
                let freq = 20 * pow(1000, x)
                let cutoff = max(v[safe: 0] ?? 80, 20)
                let amount = (v[safe: 1] ?? 0.5) * (v[safe: 2] ?? 0.5) * 18
                y = 0.5 - (amount / 36) * (1 / (1 + pow(freq / cutoff, 2)))
            case .highPass:
                let freq = 20 * pow(1000, x)
                let cutoff = max(v[safe: 0] ?? 700, 20)
                let feed = v[safe: 1] ?? -6
                let transition = 1 / (1 + pow(cutoff / freq, 3))
                y = 0.88 - transition * (0.25 + abs(feed) / 80)
            case .modulation:
                let rate = max(v[safe: 0] ?? 0.8, 0.05)
                let depth = min(max(v[safe: 1] ?? 0.5, 0), 1)
                let mix = min(max(v[safe: 2] ?? 0.5, 0), 1)
                let wave = sin(x * .pi * 6 * min(rate, 3))
                y = 0.5 - wave * depth * mix * 0.38
            case .echo:
                let feedback = min(max(v[safe: 0] ?? 0.3, 0), 0.95)
                let mix = min(max(v[safe: 1] ?? 0.3, 0), 1)
                let phase = x * 7
                let pulse = max(0, 1 - abs((phase - phase.rounded()) * 5))
                y = 0.94 - pulse * pow(feedback, phase) * mix * 0.8
            case .stereo:
                let width = min(max(v[safe: 0] ?? 100, 0), 200) / 200
                let mid = pow(10, (v[safe: 1] ?? 0) / 20)
                let side = pow(10, (v[safe: 2] ?? 0) / 20) * width
                let level = min(max((mid + side) / 4, 0.08), 0.9)
                y = x < 0.5 ? 0.5 - level * 0.38 : 0.5 + level * 0.38
            case .dynamics:
                let threshold = min(max(v[safe: 0] ?? -18, -60), 0)
                let ratio = max(v[safe: 1] ?? 4, 1)
                let input = -60 + x * 60
                let output = input <= threshold ? input : threshold + (input - threshold) / ratio
                y = 0.92 - (output + 60) / 60 * 0.84
            case .gate:
                let threshold = min(max(v[safe: 0] ?? -40, -80), 0)
                let ratio = max(v[safe: 1] ?? 4, 1)
                let input = -80 + x * 80
                let output = input >= threshold ? input : threshold + (input - threshold) * ratio
                y = 0.92 - min(max((output + 80) / 80, 0), 1) * 0.84
            case .limiter:
                let ceiling = min(max(v[safe: 0] ?? -1, -12), 0)
                let input = -24 + x * 24
                let output = min(input, ceiling)
                y = 0.92 - (output + 24) / 24 * 0.84
            case .crossover:
                let c1 = min(max(v[safe: 0] ?? 250, 40), 4000)
                let c2 = min(max(v[safe: 1] ?? 2500, c1 * 1.1), 16000)
                let freq = 20 * pow(1000, x)
                let low = 1 / (1 + pow(freq / c1, 4))
                let high = 1 / (1 + pow(c2 / freq, 4))
                y = 0.9 - max(low, high) * 0.72
            case .pitch:
                let rate = min(max(v[safe: 0] ?? 1, 0.5), 2)
                let cents = v[safe: 1] ?? 0
                let slope = 0.5 + (rate - 1) * 0.25
                y = min(max(0.5 - (x - 0.5) * slope - cents / 6000, 0.08), 0.92)
            case .graphicEQ:
                let frequencies = [31.0, 62.0, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0]
                let frequency = 20 * pow(1000, x)
                var gain = 0.0
                for i in 0..<min(v.count, frequencies.count) {
                    let distance = log2(frequency / frequencies[i])
                    gain += v[i] * exp(-0.5 * pow(distance / 0.72, 2))
                }
                y = 0.5 - min(max(gain / 48, -0.42), 0.42)
            }
            return CGPoint(x: rect.width * CGFloat(x), y: rect.height * CGFloat(min(max(y, 0.04), 0.96)))
        }
    }
}

private extension Array where Element == Double {
    subscript(safe index: Int) -> Double? { indices.contains(index) ? self[index] : nil }
}
