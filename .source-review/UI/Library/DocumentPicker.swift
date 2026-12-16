import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// เปิด Files ด้วยโหมด copy เพื่อให้ไฟล์ที่เลือกถูกส่งเข้าพื้นที่ชั่วคราวของแอป
/// ลดปัญหา security-scoped URL หมดอายุ/ File Provider ค้างหลังปิด picker
struct DocumentPicker: UIViewControllerRepresentable {
    let onPick: ([URL]) -> Void

    static var supportedTypes: [UTType] {
        // Standard audio types plus common extensions supported by AVFoundation/CoreAudio.
        let extensions = ["mp3", "m4a", "mp4", "aac", "wav", "wave", "aiff", "aif", "caf", "flac", "alac"]
        var types: [UTType] = [.audio]
        types.append(contentsOf: extensions.compactMap { UTType(filenameExtension: $0) })
        var seen = Set<String>()
        return types.filter { seen.insert($0.identifier).inserted }
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        // asCopy=true ให้ iOS จัดการ File Provider/iCloud copy ก่อนส่ง URL กลับ
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: Self.supportedTypes, asCopy: true)
        picker.allowsMultipleSelection = true
        picker.shouldShowFileExtensions = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let onPick: ([URL]) -> Void
        init(onPick: @escaping ([URL]) -> Void) { self.onPick = onPick }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            // UIDocumentPicker ปิดตัวเองตาม lifecycle ของ SwiftUI sheet อยู่แล้ว
            // ไม่เรียก dismiss ซ้ำ เพราะอาจชนกับ presentation controller และทำให้ sheet ค้าง
            guard !urls.isEmpty else { return }
            onPick(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {}
    }
}
