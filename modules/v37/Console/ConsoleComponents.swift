import SwiftUI

// MARK: - Panel / Pill

/// แผงมีกรอบ พร้อมหัวข้อ (ใช้ร่วมกันทุกแท็บ)
struct ConsolePanel<Content: View>: View {
    @EnvironmentObject private var style: ConsoleStyle
    private let title: String?
    private let subtitle: String?
    private let content: Content

    init(title: String? = nil, subtitle: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15, weight: .black, design: .rounded))
                        .foregroundStyle(style.skin.accent)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                }
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(style.skin.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(style.skin.stroke, lineWidth: 1))
    }
}

/// ป้ายปุ่มแบบแคปซูลมีจุดไฟสถานะ
struct ConsolePillLabel: View {
    @EnvironmentObject private var style: ConsoleStyle
    let title: String
    var dot: Color = .green
    var highlighted = false

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(dot).frame(width: 8, height: 8)
            Text(title)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(1)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.28), in: Capsule())
        .overlay(Capsule().stroke(highlighted ? Color.red.opacity(0.85) : style.skin.stroke, lineWidth: 1))
    }
}

/// ปุ่มแคปซูล (กดสลับ)
struct ConsolePill: View {
    let title: String
    var dot: Color = .green
    var highlighted = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ConsolePillLabel(title: title, dot: dot, highlighted: highlighted)
        }
        .buttonStyle(.plain)
    }
}

/// ตารางเฟเดอร์ N คอลัมน์
struct ConsoleFaderGrid<Content: View>: View {
    private let columns: Int
    private let content: Content

    init(columns: Int, @ViewBuilder content: () -> Content) {
        self.columns = columns
        self.content = content()
    }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: max(1, columns)),
                  alignment: .center, spacing: 12) {
            content
        }
    }
}

// MARK: - Vertical strip fader

/// เฟเดอร์แนวตั้งพร้อมค่าตัวเลข (ดับเบิลแตะ = ค่าเริ่มต้น)
struct ConsoleStripFader: View {
    @EnvironmentObject private var style: ConsoleStyle
    private let title: String
    @Binding private var value: Float
    private let range: ClosedRange<Float>
    private let defaultValue: Float?
    private let logScale: Bool
    private let height: CGFloat
    private let format: (Float) -> String

    init(_ title: String, value: Binding<Float>, range: ClosedRange<Float>, defaultValue: Float? = nil,
         logScale: Bool = false, height: CGFloat = 112, format: @escaping (Float) -> String) {
        self.title = title
        self._value = value
        self.range = range
        self.defaultValue = defaultValue
        self.logScale = logScale && range.lowerBound > 0
        self.height = height
        self.format = format
    }

    private var fraction: Double {
        let lo = Double(range.lowerBound)
        let hi = Double(range.upperBound)
        let v = Double(min(max(value, range.lowerBound), range.upperBound))
        guard hi > lo else { return 0 }
        if logScale { return Foundation.log(v / lo) / Foundation.log(hi / lo) }
        return (v - lo) / (hi - lo)
    }

    private func setValue(fromY y: CGFloat, height h: CGFloat) {
        let usable = max(1, h - 8)
        let f = 1 - Double(min(max((y - 4) / usable, 0), 1))
        let lo = Double(range.lowerBound)
        let hi = Double(range.upperBound)
        let raw = logScale ? lo * pow(hi / lo, f) : lo + (hi - lo) * f
        value = Float(min(max(raw, lo), hi))
    }

    var body: some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.system(size: 9, weight: .heavy, design: .rounded))
                .foregroundStyle(.white.opacity(0.72))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            GeometryReader { proxy in
                Canvas { ctx, size in
                    let cx = size.width / 2
                    let usable = size.height - 8
                    let handleY = 4 + (1 - CGFloat(fraction)) * usable
                    let track = CGRect(x: cx - 3, y: 4, width: 6, height: usable)
                    ctx.fill(Path(roundedRect: track, cornerRadius: 3), with: .color(Color.black.opacity(0.5)))
                    let fillRect = CGRect(x: cx - 3, y: handleY, width: 6, height: max(0, track.maxY - handleY))
                    ctx.fill(Path(roundedRect: fillRect, cornerRadius: 3), with: .color(style.skin.accent.opacity(0.9)))
                    for i in 0...4 {
                        let ty = 4 + usable * CGFloat(i) / 4
                        ctx.fill(Path(CGRect(x: cx + 9, y: ty - 0.5, width: 5, height: 1)),
                                 with: .color(Color.white.opacity(0.25)))
                    }
                    let handle = CGRect(x: cx - 15, y: handleY - 7, width: 30, height: 14)
                    ctx.fill(Path(roundedRect: handle, cornerRadius: 4), with: .color(Color(white: 0.80)))
                    ctx.fill(Path(CGRect(x: handle.minX + 4, y: handleY - 0.75, width: handle.width - 8, height: 1.5)),
                             with: .color(Color.black.opacity(0.55)))
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                    setValue(fromY: g.location.y, height: proxy.size.height)
                })
                .onTapGesture(count: 2) {
                    if let d = defaultValue { value = d }
                }
            }
            .frame(height: height)
            Text(format(value))
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(style.skin.accent)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .background(Color.black.opacity(0.38), in: RoundedRectangle(cornerRadius: 6))
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Knob

/// ปุ่มหมุน (ลากขึ้น/ลง, ดับเบิลแตะ = ค่าเริ่มต้น)
struct ConsoleKnob: View {
    @EnvironmentObject private var style: ConsoleStyle
    let title: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    let defaultValue: Float
    let format: (Float) -> String

    @State private var startValue: Float?

    private var angle: Double {
        let span = Double(range.upperBound - range.lowerBound)
        guard span > 0 else { return -135 }
        let f = Double(min(max(value, range.lowerBound), range.upperBound) - range.lowerBound) / span
        return -135 + 270 * f
    }

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(RadialGradient(colors: [Color(white: 0.30), Color(white: 0.07)],
                                             center: .topLeading, startRadius: 2, endRadius: 46))
                Circle().stroke(style.skin.accent.opacity(0.7), lineWidth: 2)
                Capsule().fill(Color.white).frame(width: 3, height: 13).offset(y: -14)
                    .rotationEffect(.degrees(angle))
            }
            .frame(width: 48, height: 48)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in
                    if startValue == nil { startValue = value }
                    let span = range.upperBound - range.lowerBound
                    let delta = Float(-g.translation.height / 150) * span
                    let next = (startValue ?? value) + delta
                    value = min(max(next, range.lowerBound), range.upperBound)
                }
                .onEnded { _ in startValue = nil })
            .onTapGesture(count: 2) { value = defaultValue }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white.opacity(0.7))
                Text(format(value))
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundStyle(style.skin.accent)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Meters

/// มิเตอร์แนวนอนแบบ LED (ใช้กับระดับสัญญาณและ Gain Reduction)
struct ConsoleMeterBar: View {
    @EnvironmentObject private var style: ConsoleStyle
    let label: String
    let fraction: Double
    let valueText: String
    var isReduction = false

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 10, weight: .heavy, design: .rounded))
                .foregroundStyle(.white.opacity(0.65))
                .frame(width: 30, alignment: .leading)
            Canvas { ctx, size in
                let segs = 40
                let gap: CGFloat = 1.5
                let w = (size.width - gap * CGFloat(segs - 1)) / CGFloat(segs)
                let lit = Int((min(max(fraction, 0), 1) * Double(segs)).rounded())
                for s in 0..<segs {
                    let rect = CGRect(x: CGFloat(s) * (w + gap), y: 0, width: w, height: size.height)
                    var color = Color.white.opacity(0.08)
                    if s < lit {
                        color = isReduction ? Color.red.opacity(0.9)
                                            : style.light.color(at: Double(s) / Double(segs - 1))
                    }
                    ctx.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(color))
                }
            }
            .frame(height: 10)
            Text(valueText)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.8))
                .frame(width: 50, alignment: .trailing)
        }
    }
}

/// เข็ม VU แบบอนาล็อก (0 VU = −14 dBFS RMS ตามระดับเพลงสตรีมมิง)
struct ConsoleVUMeter: View {
    let title: String
    /// RMS dBFS
    let rmsDB: Float
    let peakHot: Bool

    private static let minVU: Double = -20
    private static let maxVU: Double = 3

    private func needleAngle() -> Double {
        let vu = min(max(Double(rmsDB) + 14, Self.minVU), Self.maxVU)
        let f = (vu - Self.minVU) / (Self.maxVU - Self.minVU)
        return -45 + 90 * f
    }

    var body: some View {
        Canvas { ctx, size in
            let face = CGRect(origin: .zero, size: size)
            ctx.fill(Path(roundedRect: face, cornerRadius: 12),
                     with: .linearGradient(Gradient(colors: [Color(red: 0.97, green: 0.92, blue: 0.74),
                                                             Color(red: 0.86, green: 0.78, blue: 0.55)]),
                                           startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: size.height)))
            ctx.stroke(Path(roundedRect: face, cornerRadius: 12), with: .color(Color.black.opacity(0.5)), lineWidth: 3)

            let cx = size.width / 2
            let cy = size.height * 1.02
            let radius = size.height * 0.86

            func point(_ degrees: Double, _ r: CGFloat) -> CGPoint {
                let rad = degrees * .pi / 180
                return CGPoint(x: cx + r * CGFloat(sin(rad)), y: cy - r * CGFloat(cos(rad)))
            }
            func angle(forVU vu: Double) -> Double {
                -45 + 90 * (vu - Self.minVU) / (Self.maxVU - Self.minVU)
            }

            // ส่วนสเกลหลัก
            var arc = Path()
            var first = true
            var vu = Self.minVU
            while vu <= 0.001 {
                let p = point(angle(forVU: vu), radius)
                if first { arc.move(to: p); first = false } else { arc.addLine(to: p) }
                vu += 0.25
            }
            ctx.stroke(arc, with: .color(Color.black.opacity(0.85)), lineWidth: 2)

            // โซนแดง 0..+3
            var red = Path()
            var firstRed = true
            vu = 0
            while vu <= Self.maxVU + 0.001 {
                let p = point(angle(forVU: vu), radius)
                if firstRed { red.move(to: p); firstRed = false } else { red.addLine(to: p) }
                vu += 0.25
            }
            ctx.stroke(red, with: .color(Color(red: 0.80, green: 0.10, blue: 0.10)), lineWidth: 5)

            // ขีดและตัวเลข
            let marks: [Double] = [-20, -10, -7, -5, -3, -2, -1, 0, 1, 2, 3]
            for m in marks {
                let a = angle(forVU: m)
                var tick = Path()
                tick.move(to: point(a, radius))
                tick.addLine(to: point(a, radius - 9))
                ctx.stroke(tick, with: .color(m > 0 ? Color(red: 0.80, green: 0.10, blue: 0.10) : Color.black.opacity(0.85)),
                           lineWidth: 1.5)
                let label = m == 0 ? "0" : String(format: "%d", Int(abs(m)))
                ctx.draw(Text(label).font(.system(size: 10, weight: .bold)).foregroundColor(Color.black.opacity(0.8)),
                         at: point(a, radius - 20), anchor: .center)
            }
            ctx.draw(Text("VU").font(.system(size: 22, weight: .black, design: .serif)).foregroundColor(Color.black.opacity(0.75)),
                     at: CGPoint(x: cx, y: size.height * 0.58), anchor: .center)
            ctx.draw(Text(title).font(.system(size: 14, weight: .black)).foregroundColor(Color.black.opacity(0.7)),
                     at: CGPoint(x: 18, y: size.height - 16), anchor: .center)

            // PEAK lamp
            let lamp = CGRect(x: size.width - 26, y: size.height - 26, width: 12, height: 12)
            ctx.fill(Path(ellipseIn: lamp), with: .color(peakHot ? Color.red : Color(red: 0.45, green: 0.10, blue: 0.10)))
            ctx.draw(Text("PEAK").font(.system(size: 7, weight: .bold)).foregroundColor(Color.black.opacity(0.7)),
                     at: CGPoint(x: size.width - 20, y: size.height - 34), anchor: .center)

            // เข็ม
            var needle = Path()
            needle.move(to: point(needleAngle(), 0))
            needle.addLine(to: point(needleAngle(), radius + 4))
            ctx.stroke(needle, with: .color(Color.black.opacity(0.9)), lineWidth: 2)
            ctx.fill(Path(ellipseIn: CGRect(x: cx - 9, y: cy - 9, width: 18, height: 18)), with: .color(Color.black.opacity(0.85)))
        }
        .aspectRatio(1.9, contentMode: .fit)
    }
}

// MARK: - Graphic EQ rack (วาดทั้งแถวใน Canvas เดียว เบาแม้ 60 แบนด์ × 2 ช่อง)

struct ConsoleRackCanvas: View {
    @EnvironmentObject private var style: ConsoleStyle
    let gains: [Float]
    let muted: [Bool]
    let frequencies: [Float]
    /// ระดับไฟ LED ต่อแบนด์ 0...1 (ว่าง = ไม่แสดงไฟ)
    let glow: [Float]
    let height: CGFloat
    let onSet: (Int, Float) -> Void
    let onReset: (Int) -> Void

    private var labelH: CGFloat { 14 }
    private var topPad: CGFloat { 6 }

    private func plotHeight(_ size: CGSize) -> CGFloat { max(1, size.height - labelH - topPad) }

    private func bandIndex(x: CGFloat, width: CGFloat, count: Int) -> Int {
        guard count > 0, width > 0 else { return 0 }
        return min(max(Int(x / (width / CGFloat(count))), 0), count - 1)
    }

    private func handleDrag(at point: CGPoint, size: CGSize) {
        let n = min(gains.count, frequencies.count)
        guard n > 0 else { return }
        let index = bandIndex(x: point.x, width: size.width, count: n)
        let frac = 1 - Float(min(max((point.y - topPad) / plotHeight(size), 0), 1))
        var db = -12 + 24 * frac
        db = (db * 2).rounded() / 2
        if abs(db) < 0.4 { db = 0 }
        onSet(index, db)
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let n = min(gains.count, frequencies.count)
        guard n > 0 else { return }
        let plotH = plotHeight(size)
        let slotW = size.width / CGFloat(n)
        let barW = max(2, min(slotW * 0.42, 7))
        let handleW = max(4, min(slotW * 0.92, 16))
        let segCount = 18
        let segH = plotH / CGFloat(segCount)
        let zeroY = topPad + plotH / 2

        // LED
        var dim = Path()
        var lit = Array(repeating: Path(), count: segCount)
        for i in 0..<n {
            let x = (CGFloat(i) + 0.5) * slotW - barW / 2
            let level = i < glow.count ? min(max(glow[i], 0), 1) : 0
            let litCount = Int((Double(level) * Double(segCount)).rounded())
            for s in 0..<segCount {
                let y = topPad + plotH - CGFloat(s + 1) * segH + 0.5
                let rect = CGRect(x: x, y: y, width: barW, height: max(1, segH - 1))
                dim.addRect(rect)
                if s < litCount { lit[s].addRect(rect) }
            }
        }
        ctx.fill(dim, with: .color(Color.white.opacity(0.07)))
        for s in 0..<segCount {
            ctx.fill(lit[s], with: .color(style.light.color(at: Double(s) / Double(segCount - 1))))
        }

        // เส้น 0 dB
        ctx.fill(Path(CGRect(x: 0, y: zeroY - 0.5, width: size.width, height: 1)),
                 with: .color(Color.red.opacity(0.85)))

        // เส้นโค้ง + หัวเฟเดอร์
        var curve = Path()
        for i in 0..<n {
            let g = min(max(gains[i], -12), 12)
            let cx = (CGFloat(i) + 0.5) * slotW
            let cy = topPad + plotH * CGFloat(1 - (g + 12) / 24)
            if i == 0 { curve.move(to: CGPoint(x: cx, y: cy)) } else { curve.addLine(to: CGPoint(x: cx, y: cy)) }
        }
        ctx.stroke(curve, with: .color(Color.red.opacity(0.55)), lineWidth: 1.5)
        for i in 0..<n {
            let g = min(max(gains[i], -12), 12)
            let cx = (CGFloat(i) + 0.5) * slotW
            let cy = topPad + plotH * CGFloat(1 - (g + 12) / 24)
            let isMuted = i < muted.count ? muted[i] : false
            let rect = CGRect(x: cx - handleW / 2, y: cy - 2.5, width: handleW, height: 5)
            ctx.fill(Path(roundedRect: rect, cornerRadius: 2),
                     with: .color(isMuted ? Color(white: 0.35) : Color(white: 0.92)))
        }

        // ป้ายความถี่
        let step: Int
        switch n {
        case ..<16: step = 1
        case ..<31: step = 3
        case ..<46: step = 4
        default: step = 6
        }
        for i in 0..<n where i % step == 0 {
            let x = (CGFloat(i) + 0.5) * slotW
            let label = GraphicEQNode.label(for: frequencies[i])
            ctx.draw(Text(label).font(.system(size: 7, weight: .bold)).foregroundColor(Color.white.opacity(0.6)),
                     at: CGPoint(x: x, y: size.height - labelH / 2), anchor: .center)
        }
    }

    var body: some View {
        GeometryReader { proxy in
            Canvas { ctx, size in
                draw(&ctx, size)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                handleDrag(at: g.location, size: proxy.size)
            })
            .simultaneousGesture(SpatialTapGesture(count: 2).onEnded { e in
                let n = min(gains.count, frequencies.count)
                guard n > 0 else { return }
                onReset(bandIndex(x: e.location.x, width: proxy.size.width, count: n))
            })
        }
        .frame(height: height)
    }
}
