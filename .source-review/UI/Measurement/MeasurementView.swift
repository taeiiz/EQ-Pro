import SwiftUI

/// หน้าวัดการตอบสนอง + ใช้ผลกับ Parametric EQ
struct MeasurementView: View {
    @EnvironmentObject private var measure: MeasurementEngine
    @EnvironmentObject private var parametric: ParametricEQNode
    @EnvironmentObject private var graphic: GraphicEQNode
    @Environment(\.dismiss) private var dismiss

    @State private var showApplyConfirm = false

    var body: some View {
        NavigationStack {
            Form {
                modeSection
                signalSection
                actionSection
                resultSection
                disclaimer
            }
            .navigationTitle("วัดเสียง / AutoEQ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("ปิด") { dismiss() }
                }
            }
            .confirmationDialog("ใช้ค่าชดเชยกับ Parametric EQ?", isPresented: $showApplyConfirm, titleVisibility: .visible) {
                Button("ใช้ (แทนที่แบนด์ปัจจุบัน)") { applySuggested(replace: true) }
                Button("ผสมกับแบนด์ปัจจุบัน") { applySuggested(replace: false) }
                Button("ยกเลิก", role: .cancel) {}
            }
        }
    }

    private var modeSection: some View {
        Section {
            Picker("โหมด", selection: $measure.mode) {
                ForEach(MeasurementMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
            Text(measure.mode.detail)
                .font(.footnote)
                .foregroundStyle(.secondary)
        } header: {
            Text("เลือกโหมดก่อนเริ่มวัด")
        }
    }

    private var signalSection: some View {
        Section("สัญญาณทดสอบ") {
            Picker("ชนิด", selection: $measure.signalKind) {
                ForEach(TestSignalKind.allCases) { Text($0.title).tag($0) }
            }
            HStack {
                Text("ความยาว")
                Spacer()
                Text("\(Int(measure.duration)) วินาที").foregroundStyle(.secondary)
            }
            Slider(value: $measure.duration, in: 4...16, step: 1)
            HStack {
                Text("ระดับผสม")
                Spacer()
                Text(String(format: "%.0f dB", measure.mixLevelDB)).foregroundStyle(.secondary)
            }
            Slider(value: $measure.mixLevelDB, in: -40...(-12), step: 1)
            Text("เพลงที่กำลังเล่นจะไม่หยุด — สัญญาณทดสอบผสมทับที่ระดับเบา")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var actionSection: some View {
        Section {
            switch measure.phase {
            case .idle, .failed:
                Button {
                    measure.start()
                } label: {
                    Label(measure.mode == .room ? "เริ่มวัดห้อง" : "เริ่ม (โปรไฟล์)", systemImage: "mic.fill")
                }
                .buttonStyle(.borderedProminent)
                if case .failed(let msg) = measure.phase {
                    Text(msg).font(.footnote).foregroundStyle(.red)
                }
            case .preparing:
                HStack { ProgressView(); Text("กำลังเตรียม…") }
            case .measuring(let p):
                VStack(alignment: .leading, spacing: 8) {
                    ProgressView(value: p)
                    Text("กำลังวัด… \(Int(p * 100))% — อย่าขยับไมค์/ลำโพง")
                        .font(.footnote)
                    Button("ยกเลิก", role: .destructive) { measure.cancel() }
                }
            case .processing:
                HStack { ProgressView(); Text("กำลังวิเคราะห์…") }
            case .done:
                Label("วัดเสร็จแล้ว", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Button("วัดใหม่") { measure.cancel(); measure.start() }
            }
        } header: {
            Text("การวัด")
        }
    }

    @ViewBuilder
    private var resultSection: some View {
        if case .done(let result) = measure.phase {
            Section("ผลวัด — \(result.name)") {
                MeasurementCurveView(points: result.points)
                    .frame(height: 160)
                Text(result.notes)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("ใช้ค่าชดเชยกับ Parametric EQ") {
                    showApplyConfirm = true
                }
                .buttonStyle(.borderedProminent)
            }
        } else if let result = measure.lastResult, case .idle = measure.phase {
            Section("ผลล่าสุด — \(result.name)") {
                MeasurementCurveView(points: result.points)
                    .frame(height: 140)
                Button("ใช้ค่าชดเชยกับ Parametric EQ") {
                    showApplyConfirm = true
                }
            }
        }
    }

    private var disclaimer: some View {
        Section {
            Text("โหมดห้องใช้ไมค์ iPhone ได้ผลแบบสัมพัทธ์เท่านั้น ไม่เทียบเท่าไมค์วัดระดับแล็บ\nโหมดหูฟังควรใช้โปรไฟล์จาก AutoEq หรือไฟล์วัดจากไมค์ภายนอก — ไมค์โทรศัพท์วัดหูฟังที่สวมใส่ไม่ได้")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func applySuggested(replace: Bool) {
        let bands: [BandConfig]
        if case .done(let r) = measure.phase {
            bands = r.suggestedBands
        } else if let r = measure.lastResult {
            bands = r.suggestedBands
        } else {
            return
        }
        if replace {
            parametric.applyImportedBands(bands)
        } else {
            // ผสม: เพิ่ม gain ของแบนด์ที่ความถี่ใกล้กัน
            var current = parametric.bands
            for s in bands {
                if let idx = current.firstIndex(where: { abs(log2(Double($0.frequency / s.frequency))) < 0.35 }) {
                    current[idx].gainDB = max(-12, min(12, current[idx].gainDB + s.gainDB * 0.5))
                } else if current.count < BandConfig.maxBands {
                    current.append(s)
                }
            }
            parametric.applyImportedBands(current)
        }
        graphic.setPreamp(db: 0)
    }
}

/// กราฟ curve ง่าย ๆ จากจุดความถี่
struct MeasurementCurveView: View {
    let points: [FrequencyPoint]

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let minDB = -18.0
            let maxDB = 18.0
            Path { path in
                guard points.count > 1,
                      let first = points.first,
                      let last = points.last,
                      last.frequency > first.frequency else { return }
                for (i, p) in points.enumerated() {
                    let x = log(p.frequency / first.frequency) / log(last.frequency / first.frequency) * w
                    let y = (1 - (p.magnitudeDB - minDB) / (maxDB - minDB)) * h
                    if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                    else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            .stroke(Color.cyan, lineWidth: 2)

            // เส้น 0 dB
            Path { path in
                let y0 = (1 - (0 - minDB) / (maxDB - minDB)) * h
                path.move(to: CGPoint(x: 0, y: y0))
                path.addLine(to: CGPoint(x: w, y: y0))
            }
            .stroke(Color.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        }
        .background(Color.black.opacity(0.25))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}
