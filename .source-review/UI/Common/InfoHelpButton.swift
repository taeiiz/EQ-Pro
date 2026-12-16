import SwiftUI

/// ปุ่มอธิบายการทำงานของโมดูล DSP พร้อมเส้นทางสัญญาณต้นทางและปลายทาง
struct InfoHelpButton: View {
    let title: String
    let explanation: String
    @State private var isPresented = false

    var body: some View {
        Button { isPresented = true } label: {
            Image(systemName: "info.circle")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.cyan)
                .frame(minWidth: 32, minHeight: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("คำอธิบาย\(title)")
        .sheet(isPresented: $isPresented) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Label(title, systemImage: "waveform.path")
                            .font(.title2.bold())
                        Text(explanation)
                            .font(.body)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Divider()
                        Text("หมายเหตุ: เส้นทางนี้อธิบายเฉพาะเสียงที่ส่งผ่าน Audio Engine ของ EQApp เช่น ไฟล์เสียงที่นำเข้าหรือแหล่งเสียงที่รองรับ ไม่รวมเสียง YouTube ใน WebView")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                }
                .navigationTitle("วิธีใช้งาน")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("เสร็จสิ้น") { isPresented = false } } }
            }
            .presentationDetents([.medium, .large])
        }
    }
}

enum DSPHelpCatalog {
    static func description(for title: String) -> String {
        let key = title.lowercased()
        if key.contains("graphic") || key.contains("eq") || key.contains("equalizer") {
            return "ทำงานอย่างไร: EQ ปรับระดับสัญญาณตามย่านความถี่ โดยเพิ่มหรือลดเป็น dB\n\nปรับอย่างไร: เพิ่มค่าเพื่อเน้นย่านนั้น ลดค่าเพื่อลดย่านนั้น เริ่มจากการปรับทีละ 1–3 dB และลด Preamp เมื่อเพิ่มหลายย่าน\n\nต้นทาง: เสียงจาก Player/ไฟล์เพลง ผ่าน Normalization และ Preamp\n\nปลายทาง: Parametric EQ และขั้นประมวลผลถัดไป ก่อนส่งไปยัง Mixer/Output\n\nผลต่อเสียง: ย่านต่ำมีผลต่อเบส ย่านกลางมีผลต่อเนื้อเสียงและเสียงร้อง ย่านสูงมีผลต่อความใสและรายละเอียด"
        }
        if key.contains("compress") || key.contains("dynamics") || key.contains("limiter") || key.contains("gate") || key.contains("de-esser") {
            return "ทำงานอย่างไร: Dynamics ควบคุมระดับความดังตาม Threshold, Ratio และเวลา Attack/Release ส่วน Limiter จำกัดระดับสูงสุดเพื่อช่วยป้องกัน clipping\n\nปรับอย่างไร: Threshold กำหนดจุดเริ่มทำงาน, Ratio กำหนดความแรง, Attack/Release กำหนดความเร็วตอบสนอง และ Ceiling กำหนดระดับสูงสุด\n\nต้นทาง: สัญญาณหลัง EQ และ Loudness Compensation\n\nปลายทาง: Effects และ Limiter ท้ายสายตามลำดับที่กำหนด\n\nข้อควรระวัง: บีบอัดมากเกินไปทำให้เสียงแบนหรือหายใจปั๊มได้"
        }
        if key.contains("bass") || key.contains("stereo") || key.contains("crossfeed") || key.contains("chorus") || key.contains("flanger") || key.contains("phaser") || key.contains("delay") || key.contains("reverb") || key.contains("pitch") {
            return "ทำงานอย่างไร: โมดูลนี้เปลี่ยนลักษณะเสียงตามชนิดเอฟเฟกต์ เช่น เพิ่มฮาร์มอนิกเบส ขยายภาพสเตอริโอ ผสมเสียงสะท้อน หรือปรับเวลา/ระดับเสียง\n\nปรับอย่างไร: เปิดโมดูลก่อน แล้วค่อยปรับค่าทีละน้อย ใช้ Mix คุมสัดส่วนเสียงเอฟเฟกต์กับเสียงเดิม\n\nต้นทาง: สัญญาณจาก EQ และ Dynamics\n\nปลายทาง: โมดูล Effects ถัดไป แล้วส่งเข้า Limiter และ Main Mixer\n\nข้อควรระวัง: Stereo Width, Feedback และ Mix ที่สูงเกินไปอาจทำให้เสียงพร่า เฟสผิดเพี้ยน หรือเกิดเสียงสะสม"
        }
        return "ทำงานอย่างไร: ควบคุมส่วนของระบบเสียงตามชื่อฟังก์ชัน\n\nปรับอย่างไร: เปลี่ยนค่าทีละน้อยและฟังผลจากเพลงที่กำลังเล่น หากเสียงผิดปกติให้ปิดโมดูลหรือใช้ Reset\n\nต้นทาง: Player และไฟล์เสียงที่รองรับของ EQApp\n\nปลายทาง: ส่งต่อไปยังโมดูลถัดไปใน Audio Engine และสุดท้ายไปยัง Main Mixer / Output\n\nข้อจำกัด: เสียง YouTube ที่เล่นใน WebView ไม่ได้ผ่าน DSP chain นี้"
    }
}
