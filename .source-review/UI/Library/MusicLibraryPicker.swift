import MediaPlayer
import SwiftUI

/// เลือกเพลงจากคลังเพลงในเครื่อง (เฉพาะเพลงที่ไม่มี DRM จะถูกเพิ่มเข้า Library)
struct MusicLibraryPicker: UIViewControllerRepresentable {
    let onPick: ([MPMediaItem]) -> Void

    func makeUIViewController(context: Context) -> MPMediaPickerController {
        let picker = MPMediaPickerController(mediaTypes: .music)
        picker.allowsPickingMultipleItems = true
        picker.showsCloudItems = false           // เฉพาะเพลงที่อยู่ในเครื่อง
        picker.prompt = "เลือกเพลง (เพลง DRM จะเล่นผ่านอีคิวไม่ได้)"
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: MPMediaPickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, MPMediaPickerControllerDelegate {
        let onPick: ([MPMediaItem]) -> Void
        init(onPick: @escaping ([MPMediaItem]) -> Void) { self.onPick = onPick }

        func mediaPicker(_ mediaPicker: MPMediaPickerController, didPickMediaItems mediaItemCollection: MPMediaItemCollection) {
            onPick(mediaItemCollection.items)
            mediaPicker.dismiss(animated: true)
        }

        func mediaPickerDidCancel(_ mediaPicker: MPMediaPickerController) {
            mediaPicker.dismiss(animated: true)
        }
    }
}
