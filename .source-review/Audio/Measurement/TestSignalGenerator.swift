import AVFoundation
import Foundation

/// สร้างสัญญาณทดสอบสำหรับวัด (sweep / pink noise) เป็น buffer stereo
/// ใช้ผสมทับเพลงด้วยระดับเบา โดยไม่หยุดการเล่นหลัก
enum TestSignalKind: String, CaseIterable, Identifiable {
    case logSweep
    case pinkNoise

    var id: String { rawValue }
    var title: String {
        switch self {
        case .logSweep: return "Log Sweep (20 Hz–20 kHz)"
        case .pinkNoise: return "Pink Noise"
        }
    }
}

enum TestSignalGenerator {

    /// สร้าง buffer ความยาว `duration` วินาที ที่ sampleRate ที่กำหนด
    static func makeBuffer(kind: TestSignalKind,
                           sampleRate: Double,
                           duration: TimeInterval,
                           levelDB: Float = -24) -> AVAudioPCMBuffer? {
        let frames = max(1, Int((sampleRate * duration).rounded()))
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else {
            return nil
        }
        buffer.frameLength = AVAudioFrameCount(frames)
        guard let ch0 = buffer.floatChannelData?[0],
              let ch1 = buffer.floatChannelData?[1] else { return nil }

        let amp = pow(10.0, Double(levelDB) / 20.0)
        switch kind {
        case .logSweep:
            // Exponential (log) chirp 20 Hz → 20 kHz
            let f0 = 20.0
            let f1 = min(20_000.0, sampleRate * 0.45)
            let t1 = duration
            let k = pow(f1 / f0, 1.0 / t1)
            for i in 0..<frames {
                let t = Double(i) / sampleRate
                let phase = 2.0 * Double.pi * f0 * (pow(k, t) - 1.0) / log(k)
                let s = Float(sin(phase) * amp)
                // Fade in/out 20 ms กันคลิก
                let fade = fadeFactor(i: i, frames: frames, sampleRate: sampleRate)
                ch0[i] = s * fade
                ch1[i] = s * fade
            }
        case .pinkNoise:
            // Voss-McCartney approximation (ง่าย เสถียร)
            var white: [Double] = Array(repeating: 0, count: 7)
            var total: Double = 0
            for i in 0..<frames {
                total = 0
                for j in 0..<7 {
                    if i % (1 << j) == 0 {
                        white[j] = Double.random(in: -1...1)
                    }
                    total += white[j]
                }
                let s = Float((total / 7.0) * amp)
                let fade = fadeFactor(i: i, frames: frames, sampleRate: sampleRate)
                ch0[i] = s * fade
                ch1[i] = s * fade
            }
        }
        return buffer
    }

    private static func fadeFactor(i: Int, frames: Int, sampleRate: Double) -> Float {
        let fadeSamples = max(1, Int(0.02 * sampleRate))
        if i < fadeSamples {
            return Float(i) / Float(fadeSamples)
        }
        if i > frames - fadeSamples {
            return Float(frames - i) / Float(fadeSamples)
        }
        return 1
    }
}
