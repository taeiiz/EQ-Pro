import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

enum ConsoleRecipeError: LocalizedError {
    case notRecipe
    case corrupt
    case unsupported

    var errorDescription: String? {
        switch self {
        case .notRecipe: return "ไม่พบโค้ดสูตรของ EQApp ในข้อความนี้"
        case .corrupt: return "โค้ดสูตรเสียหายหรือไม่ครบ"
        case .unsupported: return "สูตรนี้ใช้จำนวนแบนด์ที่แอปไม่รองรับ"
        }
    }
}

/// สูตรเสียงที่แชร์ได้ (QR / ข้อความ) — เก็บ Graphic EQ L/R + Dynamics + Limiter + Effects + Channel
/// ค่า gain เก็บเป็นจำนวนเต็มครึ่ง dB เพื่อให้โค้ดสั้นพอทำ QR ได้
/// หมายเหตุ: ยังไม่รวมแบนด์ของ Parametric EQ
struct ConsoleRecipe: Codable, Equatable {
    var v: Int = 1
    var name: String
    var bands: Int
    var gl: [Int]
    var gr: [Int]
    var pre: Float
    var dyn: DynamicsSettings?
    var lim: LimiterSettings?
    var fx: EffectsSettings?
    var mx: ChannelMatrixSettings?

    static let prefix = "EQAPP1."
    static let supportedBands = [5, 7, 10, 15, 30, 35, 45, 60]

    // MARK: - Encode / Decode

    func encoded() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let json = try encoder.encode(self)
        let packed = try (json as NSData).compressed(using: .zlib) as Data
        return Self.prefix + Self.base64URL(packed)
    }

    /// ถอดรหัสจากข้อความใด ๆ ที่มีโค้ด `EQAPP1.…` ปนอยู่ (เช่น ข้อความจาก LINE)
    static func decode(from text: String) throws -> ConsoleRecipe {
        guard let found = text.range(of: prefix) else { throw ConsoleRecipeError.notRecipe }
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        let payload = String(text[found.upperBound...].prefix(while: { allowed.contains($0) }))
        guard !payload.isEmpty, let packed = dataFromBase64URL(payload) else { throw ConsoleRecipeError.corrupt }
        guard let raw = try? (packed as NSData).decompressed(using: .zlib) as Data,
              raw.count < 400_000 else { throw ConsoleRecipeError.corrupt }
        guard let recipe = try? JSONDecoder().decode(ConsoleRecipe.self, from: raw) else {
            throw ConsoleRecipeError.corrupt
        }
        return try recipe.validated()
    }

    /// ปรับค่าให้อยู่ในช่วงปลอดภัยก่อนนำไปใช้ (รับข้อมูลจากภายนอกจึงไม่เชื่อค่าใด ๆ)
    func validated() throws -> ConsoleRecipe {
        guard Self.supportedBands.contains(bands) else { throw ConsoleRecipeError.unsupported }
        var copy = self
        copy.name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64))
        copy.gl = (0..<bands).map { $0 < gl.count ? min(max(gl[$0], -24), 24) : 0 }
        copy.gr = (0..<bands).map { $0 < gr.count ? min(max(gr[$0], -24), 24) : 0 }
        copy.pre = pre.isFinite ? min(max(pre, -24), 12) : 0
        copy.dyn = dyn?.clamped()
        copy.lim = lim?.clamped()
        copy.fx = fx?.clamped()
        copy.mx = mx?.clamped()
        return copy
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func dataFromBase64URL(_ text: String) -> Data? {
        var base = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while base.count % 4 != 0 { base.append("=") }
        return Data(base64Encoded: base)
    }

    // MARK: - Capture / Apply

    @MainActor
    static func capture(name: String, eq: GraphicEQNode, dynamics: DynamicsNode, limiter: LimiterNode,
                        effects: EffectsNode, matrix: ChannelMatrixNode) -> ConsoleRecipe {
        let n = eq.bandCount
        func half(_ g: Float) -> Int { Int((g * 2).rounded()) }
        let left = (0..<n).map { half(eq.gainsA[$0]) }
        let right = (0..<n).map { half(eq.gainsB[$0]) }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return ConsoleRecipe(
            name: title.isEmpty ? (eq.activePresetName ?? "Custom") : title,
            bands: n, gl: left, gr: right, pre: eq.preampDB,
            dyn: dynamics.settings == DynamicsSettings() ? nil : dynamics.settings,
            lim: limiter.settings == LimiterSettings() ? nil : limiter.settings,
            fx: effects.settings == EffectsSettings() ? nil : effects.settings,
            mx: matrix.settings == ChannelMatrixSettings() ? nil : matrix.settings)
    }

    @MainActor
    func apply(eq: GraphicEQNode, dynamics: DynamicsNode, limiter: LimiterNode,
               effects: EffectsNode, matrix: ChannelMatrixNode) {
        eq.setBandCount(bands)
        for i in 0..<bands {
            eq.setGain(band: i, db: Float(i < gl.count ? gl[i] : 0) / 2, bank: .a)
            eq.setGain(band: i, db: Float(i < gr.count ? gr[i] : 0) / 2, bank: .b)
            eq.setBandMuted(i, muted: false, bank: .a)
            eq.setBandMuted(i, muted: false, bank: .b)
        }
        eq.setPreamp(db: pre)
        eq.markActivePreset(named: name.isEmpty ? "Imported" : name)
        let d = dyn ?? DynamicsSettings()
        dynamics.update { $0 = d }
        let l = lim ?? LimiterSettings()
        limiter.update { $0 = l }
        let f = fx ?? EffectsSettings()
        effects.update { $0 = f }
        let m = mx ?? ChannelMatrixSettings()
        matrix.update { $0 = m }
    }

    /// คำอธิบายสั้น ๆ สำหรับแสดงก่อนกดใช้
    var summary: String {
        var parts = ["EQ \(bands) แบนด์ L/R", String(format: "Preamp %+.1f dB", pre)]
        if dyn != nil { parts.append("Dynamics") }
        if lim != nil { parts.append("Limiter") }
        if fx != nil { parts.append("Effects") }
        if mx != nil { parts.append("Channel") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - สูตรที่บันทึกไว้

struct SavedConsoleRecipe: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var code: String
}

final class ConsoleRecipeStore: ObservableObject {
    @Published private(set) var items: [SavedConsoleRecipe] = []
    private let defaults: UserDefaults
    private static let key = "console.recipes.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode([SavedConsoleRecipe].self, from: data) {
            items = decoded
        }
    }

    func add(name: String, code: String) {
        let title = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64))
        items.append(SavedConsoleRecipe(name: title.isEmpty ? "สูตรของฉัน" : title, code: code))
        persist()
    }

    func delete(_ item: SavedConsoleRecipe) {
        items.removeAll { $0.id == item.id }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) { defaults.set(data, forKey: Self.key) }
    }
}

// MARK: - QR

enum ConsoleQR {
    static func image(from text: String, scale: CGFloat = 8) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let context = CIContext()
        guard let cg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    /// อ่าน QR จากข้อมูลรูปภาพ (รูปจากคลังภาพ)
    static func decode(imageData: Data) -> String? {
        guard let image = CIImage(data: imageData) else { return nil }
        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                                  options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        let features = detector?.features(in: image) ?? []
        for feature in features {
            if let qr = feature as? CIQRCodeFeature, let text = qr.messageString { return text }
        }
        return nil
    }
}

// MARK: - สแกน QR ด้วยกล้อง

final class ConsoleScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCode: ((String) -> Void)?
    var onFailure: ((String) -> Void)?
    private let session = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var finished = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        // ไม่ให้กล้องไปแตะ AVAudioSession ของเครื่องเล่นเพลง
        session.automaticallyConfiguresApplicationAudioSession = false
        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            DispatchQueue.main.async {
                guard let self else { return }
                if granted {
                    self.configure()
                } else {
                    self.onFailure?("ไม่ได้รับอนุญาตให้ใช้กล้อง — เปิดสิทธิ์ได้ที่ ตั้งค่า > EQApp > กล้อง")
                }
            }
        }
    }

    private func configure() {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            onFailure?("ไม่พบกล้องที่ใช้สแกนได้")
            return
        }
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else {
            onFailure?("เริ่มระบบสแกนไม่สำเร็จ")
            return
        }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: DispatchQueue.main)
        output.metadataObjectTypes = [.qr]
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        previewLayer = layer
        let running = session
        DispatchQueue.global(qos: .userInitiated).async { running.startRunning() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if session.isRunning { session.stopRunning() }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject],
                        from connection: AVCaptureConnection) {
        guard !finished,
              let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let value = object.stringValue else { return }
        finished = true
        onCode?(value)
    }
}

struct ConsoleScannerView: UIViewControllerRepresentable {
    let onCode: (String) -> Void
    let onFailure: (String) -> Void

    func makeUIViewController(context: Context) -> ConsoleScannerController {
        let controller = ConsoleScannerController()
        controller.onCode = onCode
        controller.onFailure = onFailure
        return controller
    }

    func updateUIViewController(_ uiViewController: ConsoleScannerController, context: Context) {}
}
