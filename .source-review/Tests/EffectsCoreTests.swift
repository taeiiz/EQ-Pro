import XCTest
@testable import EQApp

final class EffectsCoreTests: XCTestCase {
    private let sr = TestDSP.sampleRate
    private var tail: Int { Int(sr * 0.2) }

    private func settle(_ n: Int = 9_600) -> [Float] { [Float](repeating: 0, count: n) }

    // MARK: ทั่วไป

    func testAllOffIsTransparent() {
        let l = TestDSP.sine(freq: 440, amplitude: 0.5, count: 9_600)
        let r = TestDSP.sine(freq: 660, amplitude: 0.4, count: 9_600)
        let out = TestDSP.runEffects(EffectsSettings(), left: l, right: r)
        XCTAssertEqual(out.left, l)
        XCTAssertEqual(out.right, r)
    }

    func testOrderValidation() {
        XCTAssertEqual(EffectsSettings.validOrder([0, 1, 2, 3, 4, 5, 6, 7]), [0, 1, 2, 3, 4, 5, 6, 7])
        XCTAssertEqual(EffectsSettings.validOrder([7, 6, 5, 4, 3, 2, 1, 0]), [7, 6, 5, 4, 3, 2, 1, 0])
        XCTAssertEqual(EffectsSettings.validOrder([0, 0, 2, 3, 4, 5, 6, 7]), EffectsSettings.defaultOrder)
        XCTAssertEqual(EffectsSettings.validOrder([0, 1, 2]), EffectsSettings.defaultOrder)
        XCTAssertEqual(EffectsSettings.validOrder([0, 1, 2, 3, 4, 5, 6, 9]), EffectsSettings.defaultOrder)
    }

    func testSettingsClampAndCodable() throws {
        var s = EffectsSettings()
        s.reverb.roomSize = 9
        s.delay.feedback = .nan
        s.timePitch.rate = 100
        s.order = [1, 1, 1]
        let c = s.clamped()
        XCTAssertEqual(c.reverb.roomSize, 1)
        XCTAssertEqual(c.delay.feedback, 0.35)
        XCTAssertEqual(c.timePitch.rate, 2)
        XCTAssertEqual(c.order, EffectsSettings.defaultOrder)
        let data = try JSONEncoder().encode(c)
        XCTAssertEqual(try JSONDecoder().decode(EffectsSettings.self, from: data), c)
    }

    func testHeadphoneCrossfeedPresetCarriesEffects() throws {
        let preset = try XCTUnwrap(Preset.builtIn.first { $0.name == "Headphone Crossfeed" })
        XCTAssertEqual(preset.effects?.crossfeed.isEnabled, true)
        XCTAssertTrue(preset.bandGains.allSatisfy { $0 == 0 })
        let data = try JSONEncoder().encode(preset)
        XCTAssertEqual(try JSONDecoder().decode(Preset.self, from: data).effects?.crossfeed.isEnabled, true)
        // preset เดิมที่ไม่มี effects ต้องยังถอดรหัสได้
        let old = #"{"name":"Old","bandGains":[0,0,0,0,0,0,0,0,0,0]}"#.data(using: .utf8) ?? Data()
        XCTAssertNil(try JSONDecoder().decode(Preset.self, from: old).effects)
    }

    func testMonoAndMultichannelDoNotCrash() {
        var s = EffectsSettings()
        s.bass.isEnabled = true; s.stereo.isEnabled = true; s.crossfeed.isEnabled = true
        s.chorus.isEnabled = true; s.flanger.isEnabled = true; s.phaser.isEnabled = true
        s.delay.isEnabled = true; s.reverb.isEnabled = true
        let x = TestDSP.noise(count: 9_600, amplitude: 0.3)
        for channels in [1, 2, 6] {
            let core = EffectsCore()
            core.prepare(sampleRate: sr, maxFrames: 512)
            core.apply(EffectsParams.make(from: s))
            let out = TestDSP.process(x, channelCount: channels) { ch, c, f in
                core.process(channels: ch, channelCount: c, frames: f)
            }
            XCTAssertEqual(out.count, x.count)
            XCTAssertTrue(out.allSatisfy { $0.isFinite && abs($0) < 20 }, "channels=\(channels)")
        }
    }

    // MARK: Stereo / Mid-Side

    func testStereoNeutralIsTransparent() {
        var s = EffectsSettings()
        s.stereo.isEnabled = true
        let l = TestDSP.sine(freq: 440, amplitude: 0.5, count: 19_200)
        let r = TestDSP.sine(freq: 660, amplitude: 0.4, count: 19_200)
        let out = TestDSP.runEffects(s, left: l, right: r)
        for i in (l.count - 4_800)..<l.count {
            XCTAssertEqual(out.left[i], l[i], accuracy: 1e-4)
            XCTAssertEqual(out.right[i], r[i], accuracy: 1e-4)
        }
    }

    func testWidthZeroMakesMono() {
        var s = EffectsSettings()
        s.stereo = StereoToolsSettings(isEnabled: true, widthPercent: 0, midGainDB: 0, sideGainDB: 0)
        let l = TestDSP.sine(freq: 440, amplitude: 0.5, count: 19_200)
        let r = TestDSP.sine(freq: 660, amplitude: 0.4, count: 19_200)
        let out = TestDSP.runEffects(s, left: l, right: r)
        for i in (l.count - 4_800)..<l.count {
            XCTAssertEqual(out.left[i], out.right[i], accuracy: 1e-4)
        }
    }

    func testSideGainScalesPureSideSignal() {
        var s = EffectsSettings()
        s.stereo = StereoToolsSettings(isEnabled: true, widthPercent: 100, midGainDB: 0, sideGainDB: -12)
        let l = TestDSP.sine(freq: 500, amplitude: 0.5, count: 19_200)
        let r = l.map { -$0 }                                  // ด้านข้างล้วน (L = −R)
        let out = TestDSP.runEffects(s, left: l, right: r)
        let gain = TestDSP.db(TestDSP.rms(out.left.suffix(tail)) / TestDSP.rms(l.suffix(tail)))
        XCTAssertEqual(gain, -12, accuracy: 0.2)
    }

    // MARK: Crossfeed

    func testCrossfeedBleedsIntoOppositeChannel() {
        var s = EffectsSettings()
        s.crossfeed = CrossfeedSettings(isEnabled: true, cutoffHz: 700, feedDB: -6)
        let l = TestDSP.sine(freq: 200, amplitude: 0.5, count: 19_200)
        let r = settle(19_200)
        let out = TestDSP.runEffects(s, left: l, right: r)
        XCTAssertGreaterThan(TestDSP.rms(out.right.suffix(tail)), 0.05)
        XCTAssertLessThan(TestDSP.rms(out.right.suffix(tail)), TestDSP.rms(out.left.suffix(tail)))
    }

    func testCrossfeedKeepsLowFrequencyMonoLevel() {
        var s = EffectsSettings()
        s.crossfeed = CrossfeedSettings(isEnabled: true, cutoffHz: 700, feedDB: -6)
        let x = TestDSP.sine(freq: 100, amplitude: 0.5, count: 19_200)
        let out = TestDSP.runEffects(s, left: x, right: x)
        XCTAssertEqual(TestDSP.db(TestDSP.rms(out.left.suffix(tail)) / TestDSP.rms(x.suffix(tail))), 0, accuracy: 0.4)
    }

    // MARK: Bass enhancer

    func testBassEnhancerAddsHarmonics() {
        let x = TestDSP.sine(freq: 60, amplitude: 0.5, count: 48_000)
        var off = EffectsSettings(); off.bass = BassEnhancerSettings(isEnabled: false)
        var on = EffectsSettings(); on.bass = BassEnhancerSettings(isEnabled: true, frequencyHz: 60, drive: 1, amount: 1)
        let outOff = TestDSP.runEffects(off, left: x, right: x).left
        let outOn = TestDSP.runEffects(on, left: x, right: x).left
        // ใช้หน้าต่างยาวครบรอบ (24000 ตัวอย่างท้าย) วัดฮาร์มอนิกที่ 3 = 180 Hz
        let harmonicOff = TestDSP.amplitude(of: outOff.suffix(24_000), atFrequency: 180)
        let harmonicOn = TestDSP.amplitude(of: outOn.suffix(24_000), atFrequency: 180)
        XCTAssertLessThan(harmonicOff, 0.001)
        XCTAssertGreaterThan(harmonicOn, 0.05)
    }

    // MARK: Delay

    func testDelayEchoTimingAndFeedback() {
        var s = EffectsSettings()
        s.delay = DelaySettings(isEnabled: true, timeMS: 100, feedback: 0.5, lowpassHz: 16_000, mix: 1)
        var l = settle(24_000)
        l[4_800] = 1                                              // impulse (หลัง fade เปิดโมดูลเสร็จ)
        let out = TestDSP.runEffects(s, left: l, right: l).left
        XCTAssertEqual(out[4_800 + 4_800], 1, accuracy: 0.02)     // echo แรก ที่ 100 ms
        XCTAssertEqual(out[4_800 + 2_400], 0, accuracy: 1e-4)     // ก่อนถึง echo ต้องเงียบ
        let second = out[4_800 + 9_600 - 2...4_800 + 9_600 + 2].map { abs($0) }.max() ?? 0
        XCTAssertGreaterThan(second, 0.2)                         // echo ที่สองจาก feedback
        XCTAssertLessThan(second, 0.55)
    }

    // MARK: Chorus / Flanger / Phaser

    func testModulationWithZeroMixIsTransparent() {
        var s = EffectsSettings()
        s.chorus = ChorusSettings(isEnabled: true, rateHz: 1, delayMS: 20, depthMS: 3, mix: 0)
        s.flanger = FlangerSettings(isEnabled: true, rateHz: 0.5, delayMS: 3, depthMS: 2, feedback: 0.5, mix: 0)
        s.phaser = PhaserSettings(isEnabled: true, rateHz: 0.5, depth: 0.7, centerHz: 700, feedback: 0.4, mix: 0)
        let x = TestDSP.sine(freq: 440, amplitude: 0.5, count: 19_200)
        let out = TestDSP.runEffects(s, left: x, right: x)
        for i in (x.count - 4_800)..<x.count { XCTAssertEqual(out.left[i], x[i], accuracy: 1e-4) }
    }

    func testFlangerWithHighFeedbackStaysBounded() {
        var s = EffectsSettings()
        s.flanger = FlangerSettings(isEnabled: true, rateHz: 0.3, delayMS: 2, depthMS: 1.5, feedback: 0.95, mix: 1)
        let x = TestDSP.noise(count: 48_000 * 3, amplitude: 0.3)
        let out = TestDSP.runEffects(s, left: x, right: x).left
        XCTAssertTrue(out.allSatisfy { $0.isFinite && abs($0) < 15 })
    }

    func testChorusAltersSignalAndStaysFinite() {
        var s = EffectsSettings()
        s.chorus = ChorusSettings(isEnabled: true, rateHz: 1.5, delayMS: 20, depthMS: 5, mix: 1)
        let x = TestDSP.noise(count: 48_000, amplitude: 0.3)
        let out = TestDSP.runEffects(s, left: x, right: x)
        var diff: Float = 0
        for i in 24_000..<48_000 { diff += abs(out.left[i] - x[i]) }
        XCTAssertGreaterThan(diff, 1)
        XCTAssertTrue(out.left.allSatisfy { $0.isFinite && abs($0) < 2 })
        XCTAssertNotEqual(out.left[40_000], out.right[40_000], "ช่อง L/R มอดูเลตเฟสต่างกัน")
    }

    func testPhaserCreatesNotchAtCenterFrequency() {
        // depth 0 = ไม่กวาด: all-pass 6 ขั้นหมุนเฟส −270° ที่ความถี่กลาง → dry+wet หักล้างกัน (notch)
        var s = EffectsSettings()
        s.phaser = PhaserSettings(isEnabled: true, rateHz: 0.2, depth: 0, centerHz: 800, feedback: 0, mix: 1)
        let notch = TestDSP.sine(freq: 800, amplitude: 0.5, count: 48_000)
        let passed = TestDSP.sine(freq: 100, amplitude: 0.5, count: 48_000)
        let outNotch = TestDSP.runEffects(s, left: notch, right: notch).left
        let outPassed = TestDSP.runEffects(s, left: passed, right: passed).left
        XCTAssertLessThan(TestDSP.rms(outNotch.suffix(tail)) / TestDSP.rms(notch.suffix(tail)), 0.05)
        XCTAssertGreaterThan(TestDSP.rms(outPassed.suffix(tail)) / TestDSP.rms(passed.suffix(tail)), 0.5)
    }

    // MARK: Reverb

    func testReverbPreDelayAndDecay() {
        var s = EffectsSettings()
        s.reverb = ReverbSettings(isEnabled: true, roomSize: 0.5, damping: 0.5, preDelayMS: 50, mix: 1)
        var x = settle(4_800)
        x.append(1)
        x += settle(96_000)
        let out = TestDSP.runEffects(s, left: x, right: x).left
        let impulseAt = 4_800
        for k in 1..<2_300 { XCTAssertEqual(out[impulseAt + k], 0, accuracy: 1e-5, "ก่อนจบ pre-delay k=\(k)") }
        func energy(_ a: Int, _ b: Int) -> Float { out[a..<b].reduce(0) { $0 + $1 * $1 } }
        let early = energy(impulseAt + 2_400, impulseAt + 2_400 + 24_000)
        let late = energy(impulseAt + 72_000, impulseAt + 96_000)
        XCTAssertGreaterThan(early, 1e-4)
        XCTAssertLessThan(late, early * 0.1, "หางเสียงต้องค่อย ๆ จางลง")
    }

    func testReverbMaxRoomIsStable() {
        var s = EffectsSettings()
        s.reverb = ReverbSettings(isEnabled: true, roomSize: 1, damping: 0, preDelayMS: 0, mix: 1)
        var x = TestDSP.noise(count: 24_000, amplitude: 0.5)
        x += settle(48_000 * 4)
        let out = TestDSP.runEffects(s, left: x, right: x).left
        XCTAssertTrue(out.allSatisfy { $0.isFinite && abs($0) < 10 })
        func energy(_ a: Int, _ b: Int) -> Float { out[a..<b].reduce(0) { $0 + $1 * $1 } }
        XCTAssertLessThan(energy(24_000 + 144_000, 24_000 + 192_000), energy(24_000, 24_000 + 48_000) * 0.5)
    }

    func testReverbDryWetMixZeroIsDry() {
        var s = EffectsSettings()
        s.reverb = ReverbSettings(isEnabled: true, roomSize: 0.8, damping: 0.3, preDelayMS: 10, mix: 0)
        let x = TestDSP.sine(freq: 330, amplitude: 0.5, count: 19_200)
        let out = TestDSP.runEffects(s, left: x, right: x).left
        for i in (x.count - 4_800)..<x.count { XCTAssertEqual(out[i], x[i], accuracy: 1e-4) }
    }

    // MARK: ลำดับโมดูล / เปิด-ปิดต้องไม่คลิก

    func testModuleOrderChangesTheResult() {
        var a = EffectsSettings()
        a.delay = DelaySettings(isEnabled: true, timeMS: 80, feedback: 0.4, lowpassHz: 8_000, mix: 0.8)
        a.reverb = ReverbSettings(isEnabled: true, roomSize: 0.6, damping: 0.4, preDelayMS: 0, mix: 0.8)
        var b = a
        b.order = [0, 1, 2, 3, 4, 5, 7, 6]            // reverb ก่อน delay
        var x = settle(4_800)
        x.append(1)
        x += settle(48_000)
        let outA = TestDSP.runEffects(a, left: x, right: x).left
        let outB = TestDSP.runEffects(b, left: x, right: x).left
        var diff: Float = 0
        for i in 0..<outA.count { diff += abs(outA[i] - outB[i]) }
        XCTAssertGreaterThan(diff, 0.01)
    }

    func testTogglingModuleOnDoesNotClick() {
        // เปิด Stereo width=0 กลางเพลง: ค่าต่างกันต้องไหลเข้าอย่างนุ่ม (ไม่กระโดดระหว่างตัวอย่างติดกันเกิน threshold)
        let l = TestDSP.sine(freq: 220, amplitude: 0.5, count: 19_200)
        let r = TestDSP.sine(freq: 220, amplitude: -0.5, count: 19_200)       // L = −R
        let core = EffectsCore()
        core.prepare(sampleRate: sr, maxFrames: 512)
        let off = EffectsSettings()
        var on = EffectsSettings(); on.stereo = StereoToolsSettings(isEnabled: true, widthPercent: 0, midGainDB: 0, sideGainDB: 0)
        core.apply(EffectsParams.make(from: off))
        var processed = 0
        let out = TestDSP.processStereo(left: l, right: r) { ch, c, f in
            if processed == 9_216 { core.apply(EffectsParams.make(from: on)) }   // สลับเปิดกลางสัญญาณ
            core.process(channels: ch, channelCount: c, frames: f)
            processed += f
        }
        var maxStep: Float = 0
        for i in 1..<out.left.count { maxStep = max(maxStep, abs(out.left[i] - out.left[i - 1])) }
        // sine 220 Hz แอมพลิจูด 0.5: ก้าวสูงสุดตามธรรมชาติ ≈ 0.5·2π·220/48000 ≈ 0.0144 → เผื่อไม่เกิน 0.05
        XCTAssertLessThan(maxStep, 0.05)
    }
}
