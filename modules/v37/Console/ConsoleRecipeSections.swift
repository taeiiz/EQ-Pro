import PhotosUI
import SwiftUI
import UIKit

// MARK: - พรีเซ็ต

struct ConsolePresetsSection: View {
    @EnvironmentObject private var style: ConsoleStyle
    @EnvironmentObject private var eq: GraphicEQNode
    @EnvironmentObject private var effects: EffectsNode
    @EnvironmentObject private var dynamics: DynamicsNode
    @EnvironmentObject private var limiter: LimiterNode
    @EnvironmentObject private var presets: PresetStore
    @EnvironmentObject private var recipes: ConsoleRecipeStore
    @ObservedObject var matrix: ChannelMatrixNode

    @State private var newName = ""
    @State private var message = ""

    var body: some View {
        VStack(spacing: 12) {
            ConsolePanel(title: "พรีเซ็ตสำเร็จรูป", subtitle: "แตะเพื่อใช้กับทั้ง L และ R") {
                presetGrid(presets.builtInPresets)
            }
            if !presets.userPresets.isEmpty {
                ConsolePanel(title: "พรีเซ็ตของฉัน", subtitle: "จากแท็บ Presets เดิม (10 แบนด์)") {
                    presetGrid(presets.userPresets)
                }
            }
            ConsolePanel(title: "สูตรของฉัน", subtitle: "บันทึกค่าทั้งหมด (EQ L/R · Dynamics · FX · Channel) แล้วเรียกกลับได้") {
                HStack(spacing: 8) {
                    TextField("ตั้งชื่อสูตร", text: $newName)
                        .textFieldStyle(.roundedBorder)
                    Button("บันทึก") { saveCurrent() }
                        .buttonStyle(.borderedProminent)
                        .tint(style.skin.accent)
                }
                if recipes.items.isEmpty {
                    Text("ยังไม่มีสูตรที่บันทึกไว้")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.55))
                }
                ForEach(recipes.items) { item in
                    HStack {
                        Button {
                            applySaved(item)
                        } label: {
                            Label(item.name, systemImage: "star.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        Button(role: .destructive) {
                            recipes.delete(item)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(10)
                    .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
                }
                if !message.isEmpty {
                    Text(message).font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
                }
            }
        }
    }

    private func presetGrid(_ list: [Preset]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(list) { preset in
                Button {
                    apply(preset)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: preset.isBuiltIn ? "star.fill" : "bookmark.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.yellow)
                        Text(preset.name)
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 11)
                    .background(eq.activePresetName == preset.name ? Color.red.opacity(0.2) : Color.black.opacity(0.25),
                                in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10)
                        .stroke(eq.activePresetName == preset.name ? Color.red.opacity(0.9) : style.skin.stroke, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func apply(_ preset: Preset) {
        let current = eq.selectedBank
        eq.selectBank(.a)
        eq.applyPreset(preset)
        eq.selectBank(.b)
        eq.applyPreset(preset)
        eq.selectBank(current)
        effects.apply(preset: preset)
    }

    private func saveCurrent() {
        let recipe = ConsoleRecipe.capture(name: newName, eq: eq, dynamics: dynamics, limiter: limiter,
                                           effects: effects, matrix: matrix)
        guard let code = try? recipe.encoded() else {
            message = "บันทึกไม่สำเร็จ"
            return
        }
        recipes.add(name: recipe.name, code: code)
        newName = ""
        message = "บันทึกสูตร \"\(recipe.name)\" แล้ว"
    }

    private func applySaved(_ item: SavedConsoleRecipe) {
        do {
            let recipe = try ConsoleRecipe.decode(from: item.code)
            recipe.apply(eq: eq, dynamics: dynamics, limiter: limiter, effects: effects, matrix: matrix)
            message = "ใช้สูตร \"\(item.name)\" แล้ว"
        } catch {
            message = error.localizedDescription
        }
    }
}

// MARK: - แชร์สูตร

struct ConsoleShareSection: View {
    @EnvironmentObject private var style: ConsoleStyle
    @EnvironmentObject private var eq: GraphicEQNode
    @EnvironmentObject private var effects: EffectsNode
    @EnvironmentObject private var dynamics: DynamicsNode
    @EnvironmentObject private var limiter: LimiterNode
    @ObservedObject var matrix: ChannelMatrixNode

    @State private var name = ""
    @State private var copied = false

    var body: some View {
        let recipe = ConsoleRecipe.capture(name: name, eq: eq, dynamics: dynamics, limiter: limiter,
                                           effects: effects, matrix: matrix)
        let code = (try? recipe.encoded()) ?? ""
        let qr = code.isEmpty ? nil : ConsoleQR.image(from: code)
        return VStack(spacing: 12) {
            ConsolePanel(title: "แชร์เป็น QR CODE",
                         subtitle: "ให้เพื่อนสแกนหรือส่งโค้ดข้อความ แอปนี้จะตั้งค่าเสียงตามให้ทันที") {
                TextField("ชื่อสูตร (เว้นว่างได้)", text: $name)
                    .textFieldStyle(.roundedBorder)
                if let qr {
                    Image(uiImage: qr)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .padding(12)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 14))
                        .frame(maxWidth: 340)
                        .frame(maxWidth: .infinity)
                } else {
                    Text("ข้อมูลมากเกินกว่าจะทำ QR ได้ — ใช้โค้ดข้อความด้านล่างแทน")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
                Text(recipe.name)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text(recipe.summary)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.65))
            }
            ConsolePanel(title: "โค้ดข้อความ", subtitle: "คัดลอกไปวางใน LINE / แชทได้") {
                Text(code)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(Color.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
                HStack(spacing: 8) {
                    Button {
                        UIPasteboard.general.string = code
                        copied = true
                    } label: {
                        Label(copied ? "คัดลอกแล้ว" : "คัดลอกโค้ด", systemImage: "doc.on.doc")
                            .font(.system(size: 12, weight: .bold))
                    }
                    .buttonStyle(.bordered)
                    .tint(style.skin.accent)
                    .disabled(code.isEmpty)
                    if !code.isEmpty {
                        ShareLink(item: "สูตรเสียง EQApp: \(recipe.name)\n\(code)") {
                            Label("แชร์", systemImage: "square.and.arrow.up")
                                .font(.system(size: 12, weight: .bold))
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(style.skin.accent)
                    }
                }
                Text("สูตรยังไม่รวมแบนด์ของ Parametric EQ")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
    }
}

// MARK: - รับสูตร

private struct ConsoleScannerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onCode: (String) -> Void
    @State private var failure: String?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            ConsoleScannerView(onCode: { code in
                onCode(code)
                dismiss()
            }, onFailure: { failure = $0 })
                .ignoresSafeArea()
            Button("ปิด") { dismiss() }
                .buttonStyle(.borderedProminent)
                .padding()
            if let failure {
                Text(failure)
                    .padding()
                    .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 10))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color.black.ignoresSafeArea())
    }
}

struct ConsoleReceiveSection: View {
    @EnvironmentObject private var style: ConsoleStyle
    @EnvironmentObject private var eq: GraphicEQNode
    @EnvironmentObject private var effects: EffectsNode
    @EnvironmentObject private var dynamics: DynamicsNode
    @EnvironmentObject private var limiter: LimiterNode
    @EnvironmentObject private var recipes: ConsoleRecipeStore
    @ObservedObject var matrix: ChannelMatrixNode

    @State private var text = ""
    @State private var decoded: ConsoleRecipe?
    @State private var status = ""
    @State private var statusIsError = false
    @State private var showScanner = false
    @State private var photoItem: PhotosPickerItem?

    var body: some View {
        VStack(spacing: 12) {
            ConsolePanel(title: "รับสูตรจาก QR CODE",
                         subtitle: "สแกนด้วยกล้อง หรือเลือกรูป QR ที่ได้รับ") {
                HStack(spacing: 8) {
                    Button {
                        showScanner = true
                    } label: {
                        Label("สแกน QR ด้วยกล้อง", systemImage: "qrcode.viewfinder")
                            .font(.system(size: 12, weight: .bold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(style.skin.accent)
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label("เลือกรูป QR", systemImage: "photo")
                            .font(.system(size: 12, weight: .bold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(style.skin.accent)
                }
            }
            ConsolePanel(title: "หรือวางโค้ดข้อความ", subtitle: "รับโค้ดที่ขึ้นต้นด้วย EQAPP1. (ข้อความอื่นปนอยู่ได้)") {
                TextEditor(text: $text)
                    .font(.system(size: 11, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .frame(height: 90)
                    .padding(6)
                    .background(Color.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
                HStack(spacing: 8) {
                    Button {
                        text = UIPasteboard.general.string ?? ""
                    } label: {
                        Label("วางจากคลิปบอร์ด", systemImage: "doc.on.clipboard")
                            .font(.system(size: 12, weight: .bold))
                    }
                    .buttonStyle(.bordered)
                    .tint(style.skin.accent)
                    Button {
                        decode(text)
                    } label: {
                        Text("ถอดรหัส").font(.system(size: 12, weight: .bold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(style.skin.accent)
                    .disabled(text.isEmpty)
                }
                if !status.isEmpty {
                    Text(status)
                        .font(.system(size: 11))
                        .foregroundStyle(statusIsError ? Color.orange : Color.green)
                }
            }
            if let decoded {
                ConsolePanel(title: decoded.name.isEmpty ? "สูตรที่ได้รับ" : decoded.name, subtitle: decoded.summary) {
                    HStack(spacing: 8) {
                        Button {
                            decoded.apply(eq: eq, dynamics: dynamics, limiter: limiter, effects: effects, matrix: matrix)
                            status = "ใช้สูตรแล้ว"
                            statusIsError = false
                        } label: {
                            Label("ใช้สูตรนี้", systemImage: "checkmark.circle")
                                .font(.system(size: 12, weight: .bold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                        Button {
                            if let code = try? decoded.encoded() {
                                recipes.add(name: decoded.name, code: code)
                                status = "บันทึกไว้ในสูตรของฉันแล้ว"
                                statusIsError = false
                            }
                        } label: {
                            Label("บันทึก", systemImage: "star")
                                .font(.system(size: 12, weight: .bold))
                        }
                        .buttonStyle(.bordered)
                        .tint(style.skin.accent)
                    }
                    Text("การใช้สูตรจะเปลี่ยนค่า EQ, Dynamics, Effects และ Channel ปัจจุบัน (ย้อนกลับ EQ ได้ด้วยปุ่ม Undo ในแท็บ EQ)")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
        }
        .sheet(isPresented: $showScanner) {
            ConsoleScannerSheet { code in
                text = code
                decode(code)
            }
        }
        .onChange(of: photoItem) { item in
            guard let item else { return }
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                await MainActor.run {
                    photoItem = nil
                    if let data, let code = ConsoleQR.decode(imageData: data) {
                        text = code
                        decode(code)
                    } else {
                        status = "ไม่พบ QR ในรูปนี้"
                        statusIsError = true
                    }
                }
            }
        }
    }

    private func decode(_ source: String) {
        do {
            decoded = try ConsoleRecipe.decode(from: source)
            status = "ถอดรหัสสำเร็จ — ตรวจสอบแล้วกด \"ใช้สูตรนี้\""
            statusIsError = false
        } catch {
            decoded = nil
            status = error.localizedDescription
            statusIsError = true
        }
    }
}

// MARK: - ช่วยเหลือ

struct ConsoleHelpSection: View {
    private let items: [(String, String)] = [
        ("EQ RACK", "ลากบนแท็บเพื่อปรับ Graphic EQ ได้หลายแบนด์ในนิ้วเดียว · ดับเบิลแตะ = รีเซ็ตแบนด์ · LINK L/R = ปรับซ้ายขวาพร้อมกัน · กดค้าง \"ฟังก่อน-หลัง\" เพื่อเทียบเสียงกับตอนปิด EQ"),
        ("LED / ไฟ / สกิน", "LED เลือกว่าแสงบนเฟเดอร์มาจากสเปกตรัมหรือระดับรวม ไฟ = สี LED สกิน = ธีมสีหน้านี้ (จำค่าไว้)"),
        ("PARAM", "Parametric EQ เต็มรูปแบบ: Freq / Gain / Q, AutoEq, โหมดวัดเสียง"),
        ("DYNAMICS · XOVER", "Compressor, Gate, Limiter และ Multiband 3–5 ย่าน · จุดตัดความถี่ปรับในแท็บ XOVER"),
        ("FX RACK · SPATIAL", "เบส, ความกว้างเวที, De-esser, รีเวิร์บ/เอคโค่/คอรัส · Balance และระดับ L/R"),
        ("RTA", "สเปกตรัมและมิเตอร์ VU เข็ม (0 VU ≈ −14 dBFS RMS)"),
        ("แชร์สูตร / รับสูตร", "สร้าง QR จากค่าเสียงปัจจุบัน หรือรับสูตรจากเพื่อนด้วยกล้อง/รูป/ข้อความ"),
        ("ข้อจำกัด", "DSP ทำงานกับเสียงที่เล่นผ่านเครื่องเล่นในแอปนี้เท่านั้น ไม่รวมเสียงจากแท็บ YouTube หรือแอปอื่น")
    ]

    var body: some View {
        VStack(spacing: 12) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                ConsolePanel(title: item.0) {
                    Text(item.1)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.8))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
