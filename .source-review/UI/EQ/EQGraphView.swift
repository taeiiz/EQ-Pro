import SwiftUI

/// ระบบพิกัดของกราฟ: แกน X ความถี่แบบ log 20 Hz–20 kHz, แกน Y ±24 dB
struct GraphGeometry {
    let size: CGSize
    static let minF = 20.0
    static let maxF = 20_000.0
    static let maxDB = 24.0

    func x(forFrequency f: Double) -> CGFloat {
        let t = log(min(max(f, Self.minF), Self.maxF) / Self.minF) / log(Self.maxF / Self.minF)
        return CGFloat(t) * size.width
    }

    func frequency(forX x: CGFloat) -> Double {
        let t = Double(min(max(x / max(size.width, 1), 0), 1))
        return Self.minF * pow(Self.maxF / Self.minF, t)
    }

    func y(forDB db: Double) -> CGFloat {
        let t = (min(max(db, -Self.maxDB), Self.maxDB) + Self.maxDB) / (2 * Self.maxDB)
        return size.height * CGFloat(1 - t)
    }

    func db(forY y: CGFloat) -> Double {
        let t = 1 - Double(min(max(y / max(size.height, 1), 0), 1))
        return t * 2 * Self.maxDB - Self.maxDB
    }
}

extension BandConfig {
    /// ตำแหน่งจุดจับบนกราฟ (ชนิดที่ไม่มี gain อยู่ที่ 0 dB)
    func handlePoint(in g: GraphGeometry) -> CGPoint {
        CGPoint(x: g.x(forFrequency: Double(frequency)),
                y: g.y(forDB: type.usesGain ? Double(gainDB) : 0))
    }
}

func bandColor(index: Int) -> Color {
    Color(hue: Double(index % BandConfig.maxBands) / Double(BandConfig.maxBands),
          saturation: 0.65, brightness: 0.95)
}

/// กราฟ Frequency Response แบบเรียลไทม์ + ลากจุดด้วยนิ้ว
/// - ลากจุด: ปรับความถี่ (ซ้าย–ขวา) และ gain (ขึ้น–ลง)
/// - pinch: ปรับ Q ของแบนด์ที่เลือก
/// - แตะสองครั้งที่จุด: รีเซ็ต gain และ Q
struct EQGraphView: View {
    @ObservedObject var eq: ParametricEQNode
    /// Live dBFS spectrum from the post-DSP Analyzer; kept visually distinct from the EQ response.
    var spectrum: [Float] = []

    @State private var dragBandID: UUID?
    @State private var dragStartHandle: CGPoint = .zero
    @State private var pinchStartQ: Float?

    private let hitRadius: CGFloat = 30
    private let curvePoints = 240

    var body: some View {
        GeometryReader { geo in
            let g = GraphGeometry(size: geo.size)
            Canvas { ctx, size in
                draw(ctx: ctx, size: size)
            }
            .contentShape(Rectangle())
            .gesture(dragGesture(g))
            .simultaneousGesture(pinchGesture)
            .simultaneousGesture(
                SpatialTapGesture(count: 2).onEnded { value in
                    if let id = nearestBand(to: value.location, geometry: g) {
                        eq.selectedBandID = id
                        eq.commitBand(id) { b in
                            b.gainDB = 0
                            b.q = b.type.defaultQ
                        }
                    }
                }
            )
        }
        .frame(height: 210)
        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("กราฟการตอบสนองความถี่ของอีคิว")
        .accessibilityHint("ใช้ตัวปรับค่าด้านล่างเพื่อแก้ไขแต่ละแบนด์")
    }

    // MARK: - Gestures

    private func dragGesture(_ g: GraphGeometry) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if dragBandID == nil {
                    guard let id = nearestBand(to: value.startLocation, geometry: g),
                          let band = eq.bands.first(where: { $0.id == id }) else { return }
                    dragBandID = id
                    dragStartHandle = band.handlePoint(in: g)
                    eq.selectedBandID = id
                    eq.beginEdit()
                }
                guard let id = dragBandID else { return }
                // ลากแบบ relative จากตำแหน่งจุดเดิม จุดจึงไม่กระโดดตามนิ้ว
                let px = dragStartHandle.x + value.translation.width
                let py = dragStartHandle.y + value.translation.height
                let freq = Float(g.frequency(forX: px))
                let gain = Float((g.db(forY: py) * 10).rounded() / 10)
                eq.editBand(id) { b in
                    b.frequency = freq
                    if b.type.usesGain { b.gainDB = gain }
                }
            }
            .onEnded { _ in
                if dragBandID != nil { eq.endEdit() }
                dragBandID = nil
            }
    }

    private var pinchGesture: some Gesture {
        MagnificationGesture()
            .onChanged { scale in
                guard let id = eq.selectedBandID,
                      let band = eq.bands.first(where: { $0.id == id }) else { return }
                if pinchStartQ == nil {
                    pinchStartQ = band.q
                    eq.beginEdit()
                }
                guard let start = pinchStartQ, scale > 0 else { return }
                // ถ่างนิ้ว = แบนด์กว้างขึ้น (Q ลดลง)
                let newQ = start / Float(scale)
                eq.editBand(id) { $0.q = newQ }
            }
            .onEnded { _ in
                if pinchStartQ != nil { eq.endEdit() }
                pinchStartQ = nil
            }
    }

    private func nearestBand(to point: CGPoint, geometry g: GraphGeometry) -> UUID? {
        var best: (id: UUID, dist: CGFloat)?
        for band in eq.bands {
            let h = band.handlePoint(in: g)
            let d = hypot(h.x - point.x, h.y - point.y)
            if d <= hitRadius, d < (best?.dist ?? .infinity) { best = (band.id, d) }
        }
        return best?.id
    }

    // MARK: - วาด

    private func draw(ctx: GraphicsContext, size: CGSize) {
        let g = GraphGeometry(size: size)
        let grid = Color.white.opacity(0.12)
        let label = Color.white.opacity(0.5)

        // เส้นความถี่
        for f in [20.0, 50, 100, 200, 500, 1_000, 2_000, 5_000, 10_000, 20_000] {
            let x = g.x(forFrequency: f)
            var p = Path()
            p.move(to: CGPoint(x: x, y: 0))
            p.addLine(to: CGPoint(x: x, y: size.height))
            ctx.stroke(p, with: .color(grid), lineWidth: 0.5)
            let text = f >= 1_000 ? String(format: "%gk", f / 1_000) : String(Int(f))
            ctx.draw(Text(text).font(.system(size: 9)).foregroundColor(label),
                     at: CGPoint(x: min(max(x + 2, 12), size.width - 8), y: size.height - 8), anchor: .leading)
        }
        // เส้น dB
        for db in stride(from: -24.0, through: 24.0, by: 6.0) {
            let y = g.y(forDB: db)
            var p = Path()
            p.move(to: CGPoint(x: 0, y: y))
            p.addLine(to: CGPoint(x: size.width, y: y))
            ctx.stroke(p, with: .color(db == 0 ? Color.white.opacity(0.35) : grid), lineWidth: db == 0 ? 1 : 0.5)
            if Int(db) % 12 == 0 {
                ctx.draw(Text(String(format: "%+.0f", db)).font(.system(size: 9)).foregroundColor(label),
                         at: CGPoint(x: 3, y: y - 7), anchor: .leading)
            }
        }

        // Live spectrum uses its own dBFS vertical scale (−90…0 dBFS), shown in cyan.
        // The EQ response below uses ±24 dB, so the two traces are intentionally not conflated.
        if spectrum.count > 1 {
            var live = Path()
            for (index, db) in spectrum.enumerated() {
                let t = Double(index) / Double(spectrum.count - 1)
                let frequency = GraphGeometry.minF * pow(GraphGeometry.maxF / GraphGeometry.minF, t)
                let normalized = min(max((Double(db) + 90.0) / 90.0, 0), 1)
                let point = CGPoint(x: g.x(forFrequency: frequency),
                                    y: size.height * CGFloat(1 - normalized))
                if index == 0 { live.move(to: point) } else { live.addLine(to: point) }
            }
            ctx.stroke(live, with: .color(Color.cyan.opacity(0.82)),
                       style: StrokeStyle(lineWidth: 1.25, lineCap: .round, lineJoin: .round, dash: [3, 2]))
            ctx.draw(Text("LIVE dBFS").font(.system(size: 9, weight: .semibold)).foregroundColor(.cyan.opacity(0.9)),
                     at: CGPoint(x: size.width - 6, y: 10), anchor: .topTrailing)
        }

        let freqs = BiquadMath.logFrequencies(count: curvePoints)
        let hasSplit = eq.bands.contains { $0.channel != .both && $0.isEnabled }

        // ถ้ามีแบนด์แยก L/R วาดเส้นซ้าย (ฟ้า) และขวา (ส้ม) คู่กัน
        if hasSplit && !eq.isBypassed {
            let leftBands = eq.bands(forGraph: .left)
            let rightBands = eq.bands(forGraph: .right)
            ctx.stroke(curvePath(bands: leftBands, freqs: freqs, g: g),
                       with: .color(Color.cyan.opacity(0.85)), lineWidth: 1.5)
            ctx.stroke(curvePath(bands: rightBands, freqs: freqs, g: g),
                       with: .color(Color.orange.opacity(0.85)), lineWidth: 1.5)
            ctx.draw(Text("L").font(.system(size: 10, weight: .bold)).foregroundColor(.cyan),
                     at: CGPoint(x: 14, y: 12), anchor: .center)
            ctx.draw(Text("R").font(.system(size: 10, weight: .bold)).foregroundColor(.orange),
                     at: CGPoint(x: 28, y: 12), anchor: .center)
        }

        let enabledBands = eq.isBypassed ? [] : eq.bands(forGraph: eq.graphChannel)

        // กราฟของแบนด์ที่เลือก (บาง ๆ)
        if let sel = eq.selectedBandID, let idx = eq.bands.firstIndex(where: { $0.id == sel }), !eq.isBypassed {
            let one = [eq.bands[idx]]
            ctx.stroke(curvePath(bands: one, freqs: freqs, g: g),
                       with: .color(bandColor(index: idx).opacity(0.7)), lineWidth: 1)
        }

        // กราฟรวมของช่องที่เลือกดู
        let total = curvePath(bands: enabledBands, freqs: freqs, g: g)
        var fill = total
        fill.addLine(to: CGPoint(x: size.width, y: g.y(forDB: 0)))
        fill.addLine(to: CGPoint(x: 0, y: g.y(forDB: 0)))
        fill.closeSubpath()
        ctx.fill(fill, with: .color(Color.accentColor.opacity(0.18)))
        ctx.stroke(total, with: .color(eq.isBypassed ? Color.gray : Color.accentColor), lineWidth: hasSplit ? 1.25 : 2)

        // จุดจับ
        for (i, band) in eq.bands.enumerated() {
            let pt = band.handlePoint(in: g)
            let selected = band.id == eq.selectedBandID
            let r: CGFloat = selected ? 12 : 9
            let color = band.isEnabled ? bandColor(index: i) : Color.gray
            let rect = CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)
            ctx.fill(Path(ellipseIn: rect), with: .color(color.opacity(selected ? 1 : 0.8)))
            if selected {
                ctx.stroke(Path(ellipseIn: rect.insetBy(dx: -3, dy: -3)), with: .color(.white), lineWidth: 1.5)
            }
            ctx.draw(Text("\(i + 1)").font(.system(size: 10, weight: .bold)).foregroundColor(.black),
                     at: pt, anchor: .center)
        }
    }

    private func curvePath(bands: [BandConfig], freqs: [Double], g: GraphGeometry) -> Path {
        var path = Path()
        for (i, f) in freqs.enumerated() {
            let db = BiquadMath.totalResponseDB(bands: bands, frequency: f, sampleRate: eq.displaySampleRate)
            let pt = CGPoint(x: g.x(forFrequency: f), y: g.y(forDB: db))
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        return path
    }
}
