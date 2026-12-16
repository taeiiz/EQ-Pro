import SwiftUI

/// สไลเดอร์พร้อมชื่อ/ค่า/หน่วย รองรับสเกล log
struct ParamSlider: View {
    let title: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    var unit = ""
    var decimals = 1
    var logScale = false
    var step: Float?

    private var position: Double {
        let lo = Double(range.lowerBound), hi = Double(range.upperBound)
        let v = Double(min(max(value, range.lowerBound), range.upperBound))
        if logScale { return log(v / lo) / log(hi / lo) }
        return (v - lo) / (hi - lo)
    }

    private func setPosition(_ t: Double) {
        let lo = Double(range.lowerBound), hi = Double(range.upperBound)
        var v = logScale ? lo * pow(hi / lo, t) : lo + t * (hi - lo)
        if let step, !logScale { v = (v / Double(step)).rounded() * Double(step) }
        value = Float(min(max(v, lo), hi))
    }

    private var valueText: String {
        let number = String(format: "%.\(decimals)f", value)
        return unit.isEmpty ? number : "\(number) \(unit)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.subheadline)
                Spacer()
                Text(valueText).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
            Slider(value: Binding(get: { position }, set: { setPosition($0) }), in: 0...1)
                .accessibilityLabel(title)
                .accessibilityValue(valueText)
        }
    }
}

/// มิเตอร์ gain reduction (แท่งโตจากขวาไปซ้าย) อัปเดต ~30 fps เฉพาะตอนมองเห็นอยู่
struct GRMeterBar: View {
    let label: String
    let maxDB: Float
    let provider: () -> Float

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { _ in
            let reduction = max(provider(), 0)
            HStack(spacing: 8) {
                Text(label).font(.caption2).foregroundStyle(.secondary).frame(width: 28, alignment: .leading)
                GeometryReader { geo in
                    ZStack(alignment: .trailing) {
                        RoundedRectangle(cornerRadius: 3).fill(Color.secondary.opacity(0.2))
                        RoundedRectangle(cornerRadius: 3)
                            .fill(reduction > maxDB * 0.75 ? Color.red : Color.orange)
                            .frame(width: geo.size.width * CGFloat(min(reduction / maxDB, 1)))
                    }
                }
                .frame(height: 8)
                Text(String(format: "-%.1f dB", reduction))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 62, alignment: .trailing)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Gain reduction \(label)")
            .accessibilityValue(String(format: "%.1f เดซิเบล", reduction))
        }
    }
}

/// การ์ดของแต่ละโมดูล: หัวข้อ + สวิตช์เปิด/ปิด + มิเตอร์ + เนื้อหา
struct DynamicsCard<Content: View>: View {
    let title: String
    @Binding var isOn: Bool
    var meterLabel: String?
    var meterMax: Float = 24
    var meter: (() -> Float)?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Toggle(isOn: $isOn) { Text(title).font(.headline) }
                InfoHelpButton(title: title, explanation: DSPHelpCatalog.description(for: title))
            }
            if let meter {
                GRMeterBar(label: meterLabel ?? "GR", maxDB: meterMax, provider: meter)
            }
            content()
                .opacity(isOn ? 1 : 0.45)
        }
        .padding()
        .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }
}

/// เส้นโค้ง input → output ของ compressor (ก่อน makeup)
struct CompressorCurveView: View {
    let settings: CompressorSettings

    var body: some View {
        Canvas { ctx, size in
            let lo: Float = -60, hi: Float = 0
            func px(_ db: Float) -> CGFloat { CGFloat((db - lo) / (hi - lo)) * size.width }
            func py(_ db: Float) -> CGFloat { size.height * (1 - CGFloat((db - lo) / (hi - lo))) }

            for db in stride(from: Float(-60), through: 0, by: 12) {
                var v = Path(); v.move(to: CGPoint(x: px(db), y: 0)); v.addLine(to: CGPoint(x: px(db), y: size.height))
                var h = Path(); h.move(to: CGPoint(x: 0, y: py(db))); h.addLine(to: CGPoint(x: size.width, y: py(db)))
                ctx.stroke(v, with: .color(.white.opacity(0.1)), lineWidth: 0.5)
                ctx.stroke(h, with: .color(.white.opacity(0.1)), lineWidth: 0.5)
            }
            var diagonal = Path()
            diagonal.move(to: CGPoint(x: px(lo), y: py(lo)))
            diagonal.addLine(to: CGPoint(x: px(hi), y: py(hi)))
            ctx.stroke(diagonal, with: .color(.white.opacity(0.25)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

            var curve = Path()
            var first = true
            for x in stride(from: lo, through: hi, by: 1) {
                let gr = DynamicsMath.compressorReductionDB(levelDB: x, thresholdDB: settings.thresholdDB,
                                                            ratio: settings.ratio, kneeDB: settings.kneeDB)
                let pt = CGPoint(x: px(x), y: py(max(x - gr, lo)))
                if first { curve.move(to: pt); first = false } else { curve.addLine(to: pt) }
            }
            ctx.stroke(curve, with: .color(.accentColor), lineWidth: 2)

            var t = Path()
            t.move(to: CGPoint(x: px(settings.thresholdDB), y: 0))
            t.addLine(to: CGPoint(x: px(settings.thresholdDB), y: size.height))
            ctx.stroke(t, with: .color(.orange.opacity(0.6)), lineWidth: 1)
        }
        .frame(height: 140)
        .background(Color.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityHidden(true)
    }
}
