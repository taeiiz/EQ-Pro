# EQApp (เฟส 1–9)

แอพ iOS เล่นเสียงผ่าน AVAudioEngine เตรียมไว้ต่อยอด EQ / Dynamics / Effects ในเฟสถัดไป

## ข้อจำกัด
- EQ จะทำงานเฉพาะเสียงที่เล่นในแอพนี้เท่านั้น (iOS ไม่อนุญาตให้ปรับเสียงทั้งระบบ)
- ไม่มีการดึงเสียงจาก YouTube และไม่มี DRM bypass เพลง DRM จะเปิดไม่ได้และแอพแจ้งเตือน
- ต้อง build ด้วย Xcode 15+ บน Mac (iOS 16.0+)

## วิธีเปิดโปรเจค

### วิธี A: XcodeGen (เร็วสุด)
```
brew install xcodegen
cd EQApp
xcodegen generate
open EQApp.xcodeproj
```
จากนั้นใน Xcode: Target EQApp → Signing & Capabilities → เลือก Team ของคุณ

### วิธี B: สร้างเอง
1. Xcode → File → New → Project → iOS App ชื่อ `EQApp` (Interface: SwiftUI, Language: Swift), Minimum iOS 16.0
2. ลบ `ContentView.swift` และ `EQAppApp.swift` ที่ Xcode สร้างให้
3. ลากโฟลเดอร์ `App`, `Audio`, `Models`, `Services`, `Sources`, `UI`, `Resources` เข้าโปรเจค (โฟลเดอร์ `Tests` ให้เพิ่มใน Unit Testing Bundle target ชื่อ `EQAppTests`) (ติ๊ก Copy items if needed, Create groups, Add to target EQApp)
4. Signing & Capabilities → **+ Capability → Background Modes → ติ๊ก Audio, AirPlay, and Picture in Picture**
5. เลือก Team ของคุณ

## วิธีทดสอบเฟส 1 (ควรทดสอบบนเครื่องจริง)
1. รันแอพ → แท็บ Library → แตะ **+** → เลือกไฟล์เสียงจาก Files (เลือกหลายไฟล์ได้)
2. แตะเพลง → เล่นทันที ลอง play/pause, เลื่อน slider (seek), next/previous, shuffle, repeat
3. สลับไปแท็บ Queue → ลากเรียง, ปัด/Edit เพื่อลบ
4. กดปุ่มล็อกเครื่อง → เสียงต้องไม่ดับ → ควบคุมจาก Lock screen / Control Center ได้ (play/pause/next/prev/เลื่อนตำแหน่ง)
5. ระหว่างเล่น ให้โทรเข้า (หรือเปิด Siri) → เสียงหยุด แล้วเล่นต่อเมื่อจบ / ถอดหูฟัง → เสียงหยุดเอง
6. ปิดแอพแล้วเปิดใหม่ → เพลงใน Library ยังอยู่ และเล่นได้ (bookmark)

## สถานะเฟส
| เฟส | สถานะ |
|---|---|
| 1 โครงพื้นฐาน | เสร็จ |
| 2 Graphic EQ + Preset | เสร็จ |
| 3 Parametric EQ + กราฟ | เสร็จ |
| 4 Dynamics | เสร็จ |
| 5 Effects | เสร็จ |
| 6 Analyzer | เสร็จ |
| 7 แหล่งเสียงออนไลน์ + YouTube | เสร็จ (รอทดสอบบนเครื่องจริง) |
| 8 Settings + Loudness tools | รวมโค้ดและเชื่อมต่อแล้ว · ต้องทดสอบบนเครื่องจริง |
| 9 Linear-phase EQ | รวมโค้ดและเชื่อมต่อแล้ว · ต้องทดสอบ latency/เสียงบนเครื่องจริง |

## เฟส 2 – Graphic EQ 10 band + Preset

**สายสัญญาณ:** player → Preamp → Graphic EQ 10 band → mixer → output
- แบนด์: 31, 63, 125, 250, 500, 1k, 2k, 4k, 8k, 16k Hz (กว้างแบนด์ละ 1 octave), ±12 dB
- Preamp: −24 ถึง +12 dB
- Bypass: ramp ทุกค่าเป็น 0 dB แล้วค่อยปิดหน่วย จึงไม่มีเสียงคลิก
- ParameterSmoother: ทุกค่าไหลเข้าเป้าแบบ exponential (~60 ms) กัน zipper noise
- Preset: บันทึก/โหลด/ลบ/เปลี่ยนชื่อ/แชร์เป็น JSON/นำเข้าจาก Files, ค่า EQ ล่าสุดถูกจำไว้เมื่อเปิดแอพใหม่
- สำเร็จรูป 10 ชุด (Headphone Crossfeed จะเพิ่มในเฟส 5 เพราะต้องมี Crossfeed)

### วิธีทดสอบเฟส 2
1. เล่นเพลงที่มีเบสชัด ไปแท็บ EQ → เลือก **Bass Boost** → ต้องได้ยินเบสเพิ่มทันที แล้วเลือก **Flat** เพื่อเทียบ
2. ลากสไลเดอร์ขณะเล่น → เสียงเปลี่ยนต่อเนื่อง ไม่มีเสียงคลิก/แตก (ลองลากเร็ว ๆ และลากแบนด์ต่ำ ๆ)
3. สลับ **Bypass EQ** ไปมาขณะเล่น → เสียงเปลี่ยนนุ่ม ไม่คลิก
4. boost หลายแบนด์ให้เสียงแตก แล้วลด Preamp → เสียงต้องหายแตก
5. แตะสองครั้งที่แบนด์ → กลับเป็น 0 dB
6. กด "บันทึก" ตั้งชื่อ → ไปแท็บ Presets → เห็นใน "พรีเซ็ตของฉัน" → กดค้างเพื่อแชร์/เปลี่ยนชื่อ/ลบ, ปัดซ้ายเพื่อลบ
7. แชร์ไฟล์ JSON ไปที่ Files แล้วนำเข้ากลับด้วยปุ่มนำเข้า
8. ปิดแอพแล้วเปิดใหม่ → ค่า EQ เดิมยังอยู่
9. Unit test: Product → Test (⌘U) → `ParameterSmootherTests`, `PresetTests`

## เฟส 3 – Parametric EQ + กราฟ

**สายสัญญาณ:** player → Preamp → Graphic EQ → **Parametric EQ** → mixer → output
(สองตัวทำงานต่อกันพร้อมกัน ถ้าใช้ Parametric อย่างเดียวให้ Bypass Graphic ไว้)

- Parametric EQ เป็น **AUv3 ที่เขียนเอง** (`ParametricEQAudioUnit` + `ParametricEQKernel`) ไม่ใช้ `AVAudioUnitEQ`
  เพราะต้องการ Q จริง, all-pass, slope 48 dB และให้ "กราฟตรงกับเสียง" — ใช้สัมประสิทธิ์ชุดเดียวกับ `BiquadMath`
- 1–16 แบนด์ (เริ่มต้น 8): Peak, Low/High-shelf, LPF, HPF, Notch, Band-pass, All-pass
- Freq 20–20k Hz, Gain ±24 dB, Q 0.1–18, Slope HPF/LPF 12/24/48 dB/oct (24/48 ใช้ Butterworth จึงไม่ใช้ Q)
- กราฟ log-scale: ลากจุด (ซ้าย-ขวา = Freq, ขึ้น-ลง = Gain), pinch = Q, แตะสองครั้ง = รีเซ็ต Gain/Q
- Undo/Redo 100 ขั้น (ลาก 1 ครั้ง = 1 ขั้น), A/B compare, ค่าล่าสุดถูกจำไว้
- เปลี่ยนค่าขณะเล่น: ramp สัมประสิทธิ์ทุก 32 เฟรม (~21 ms) กัน zipper noise

### วิธีทดสอบเฟส 3
1. แท็บ EQ → Parametric → เล่นเพลง → ลากจุดที่ 4 (1 kHz) ขึ้น +12 dB → ต้องได้ยินย่านกลางเด่นขึ้นทันทีและกราฟยกตรงจุด
2. ฟังเทียบ: เปลี่ยนชนิดเป็น HPF ที่ 1 kHz ชัน 48 dB → เสียงทุ้มต้องหายเกือบหมด กราฟต้องตกชันตรงกัน
3. ลากเร็ว ๆ ขณะเล่น → ต้องไม่มีเสียงคลิก/ป๊อป
4. ถ่าง/หนีบสองนิ้วบนกราฟ → Q ของแบนด์ที่เลือกเปลี่ยน (ดูค่า Q ใต้กราฟ)
5. แตะสองครั้งที่จุด → Gain และ Q กลับค่าเริ่มต้น
6. กดย้อนกลับ/ทำซ้ำหลายครั้ง, เพิ่มแบนด์จน 16/16 (ปุ่ม + ต้องปิด), ลบแบนด์
7. ปรับค่า → กด A/B → ปรับอีกชุด → สลับ A/B ไปมาเปรียบเทียบ
8. Bypass Parametric → กราฟเป็นเส้นตรง เสียงกลับเป็นต้นฉบับแบบไม่คลิก
9. Unit test (⌘U): `BiquadMathTests` (เทียบสัมประสิทธิ์อ้างอิง 8 ชนิด, ตรวจ response/เสถียรภาพ/slope), `EditHistoryTests`

**หมายเหตุด้านเสียงแบบ real-time:** render block ไม่ allocate และไม่รอ lock; รับค่าจาก main thread ด้วย
`os_unfair_lock_trylock` (ไม่ block ถ้าชน จะใช้ค่าเดิมต่ออีก 1 buffer)

## เฟส 4 – Dynamics

**สายสัญญาณ:** player → Preamp → Graphic EQ → Parametric EQ → **Dynamics** → *(Effects เฟส 5)* → **Limiter** → mixer
- **Dynamics (AUv3 ตัวเดียว):** Gate/Expander → De-esser → Compressor → Multiband (ทุกตัว stereo-linked, เปิด/ปิดแยก)
  - Compressor: threshold, ratio, attack, release, knee, makeup, Peak/RMS, กราฟ transfer curve, มิเตอร์ GR
  - Multiband 3–5 ย่านด้วย Linkwitz-Riley LR4 (ชดเชยเฟสด้วย all-pass → ผลรวมราบ), compressor แยกต่อย่าน + มิเตอร์รายย่าน
  - Gate/Expander: threshold, ratio, attack, hold, release, range
  - De-esser: ลดเฉพาะย่านรอบ frequency ที่เลือก (split-band)
- **Limiter (AUv3 แยก ท้ายสายเสมอ):** brickwall แบบ lookahead 5 ms, ceiling −12…0 dBFS, release 10–1000 ms
  รับประกันไม่เกิน ceiling (หน้าต่าง min + moving average + hard clamp สุดท้าย)
- ค่าทั้งหมดถูกจำไว้; มิเตอร์วาด 30 fps เฉพาะตอนหน้าจอ Dynamics แสดงอยู่

### วิธีทดสอบเฟส 4
1. **เกณฑ์ผ่านหลัก:** แท็บ EQ → Graphic ตั้ง Preamp +12 dB และดัน Bass Boost → เล่นเพลงที่ดัง → เสียงต้องไม่แตก (Limiter เปิดอยู่) แล้วลองปิด Limiter เพื่อเทียบ (ต้องแตก)
2. แท็บ Dynamics → เปิด Compressor (threshold −30, ratio 4) → เห็นแท่ง GR ขยับตามจังหวะเพลง, ลอง attack/release ต่างกัน
3. เปิด Multiband 3 ย่าน → ปรับ threshold ย่านต่ำให้บีบเบสแรง ๆ → เบสนิ่งขึ้นแต่เสียงสูงไม่ถูกบีบ; ปิด compression ทุกย่านแล้วเสียงต้องเหมือนเดิม (ราบ)
4. Gate: ตั้ง threshold สูงจนช่วงเบาเงียบลง; De-esser: ใช้กับเสียงร้อง ตั้งความถี่ ~6–8 kHz
5. ลากสไลเดอร์ขณะเล่นต้องไม่มีเสียงคลิก
6. Unit test (⌘U): `DynamicsMathTests`, `DynamicsCoreTests`, `MultibandSplitterTests`, `LimiterCoreTests`
   (รวมเทสต์ "boost +12 dB แล้วไม่เกิน ceiling" และ "ผลรวม LR4 ราบ ±0.1 dB")

**หมายเหตุ:** Limiter เป็น sample-peak (ไม่ใช่ true-peak) ceiling เริ่มต้น −1 dBFS เผื่อ inter-sample peak;
Limiter เพิ่มความหน่วง 5 ms (ไม่กระทบเวลาเล่น/seek)

## เฟส 5 – Effects

**สายสัญญาณ:** player → Preamp → Graphic EQ → Parametric EQ → Dynamics → **Effects** → **Pitch/Time** → Limiter → mixer
- **Effects (AUv3 ตัวเดียว เขียนเอง)** 8 โมดูล เรียงลำดับใหม่ได้จากหน้า "ลำดับโมดูลในสาย":
  Bass Enhancer · Stereo Widener/Mid-Side · Crossfeed · Chorus · Flanger · Phaser · Delay/Echo · Reverb
  - เปิด/ปิดแต่ละโมดูลแบบ crossfade 10 ms (ไม่คลิก) และล้างหางเสียงเก่าเมื่อเปิดใหม่
  - ทุกพารามิเตอร์ไหลแบบ slew ~20 ms ขณะเล่น
  - Delay: time สูงสุด 2 วินาที + low-pass ใน feedback · Reverb: room/damping/pre-delay/mix
  - Crossfeed: low-pass + หน่วง ~0.3 ms ผสมช่องตรงข้าม (mono ความถี่ต่ำคงระดับเดิม)
- **Pitch / Time-stretch:** `AVAudioUnitTimePitch` (ความเร็ว 0.5–2× และพิตช์ ±2400 cents) ปิดอัตโนมัติเมื่อเป็นค่ากลาง
- **Preset "Headphone Crossfeed"** (เพิ่มจากเฟส 2): preset ตอนนี้ฝังค่าเอฟเฟกต์ได้ (ฟิลด์ `effects` เป็น optional ไฟล์ preset เก่ายังใช้ได้)
  preset ที่มี effects จะ **แทนที่** ค่าเอฟเฟกต์ทั้งหมด ส่วน preset ที่ไม่มีจะไม่แตะเอฟเฟกต์

### วิธีทดสอบเฟส 4→5
1. แท็บ Effects → เปิด Reverb (mix 0.3) → ต้องได้ยินเสียงก้อง เปิด/ปิดขณะเล่นต้องไม่คลิกและหางเสียงไม่ค้าง
2. Delay: ตั้ง 350 ms feedback 0.4 → ได้ยินเสียงสะท้อนค่อย ๆ นุ่มลง; ลากสไลเดอร์ Time ขณะเล่นต้องไม่คลิก (ได้เสียงยืด/หดแบบเทป)
3. Chorus / Flanger / Phaser: เปิดทีละตัวแล้วฟังการกวาด; Flanger feedback 0.95 ต้องไม่ระเบิด (Limiter ท้ายสายช่วยอีกชั้น)
4. Stereo: Width 0% = โมโน, 200% = กว้างมาก; ใส่หูฟังเปิด Crossfeed เทียบ
5. ลำดับโมดูล: ย้าย Reverb ไปก่อน Delay → เสียงสะท้อนต่างกัน
6. Pitch/Time: speed 0.8× หรือ pitch +200 cents; เวลาบน Player จะเดินตามความเร็ว
7. แท็บ EQ/Presets → เลือก "Headphone Crossfeed" → Crossfeed ในหน้า Effects ต้องเปิดเอง
8. ฟังเพลงเปิดทุกเอฟเฟกต์พร้อมกัน ตรวจ CPU (Xcode → Debug navigator) — เกณฑ์ผ่านคือไม่สะดุดบนเครื่องจริง
9. Unit test (⌘U): `EffectsCoreTests` (transparent, M/S, crossfeed, harmonics, echo timing, phaser notch, reverb pre-delay/decay/stability, ลำดับโมดูล, เปิดโมดูลต้องไม่คลิก)

**หมายเหตุ:** Reverb เป็น Freeverb แบบเขียนเอง (ไม่ใช่ `AVAudioUnitReverb`) เพื่อให้มี pre-delay และเทสต์ offline ได้;
เอฟเฟกต์ประมวลผลเป็น stereo (ช่อง 3 ขึ้นไปปล่อยผ่าน)

## เฟส 6 – Analyzer

อยู่ในแท็บ **Player** (เลื่อนลงใต้ปุ่มควบคุม) สาย: mainMixerNode → **tap** → AnalyzerEngine (ไม่ได้อยู่ในเส้นทางเสียงหลัก จึงไม่เพิ่ม latency)
- **Spectrum:** FFT 4096/8192 (vDSP, หน้าต่าง Hann), แกน log 20 Hz–20 kHz 160 จุด, แสดงแบบ Bar/Line, ปรับ smoothing ได้ (เมนู ⚙︎)
  ค่าเป็น dBFS (sine แอมพลิจูด 1.0 = 0 dBFS)
- **มิเตอร์ระดับ L/R:** RMS (~300 ms) + Peak + Peak hold 1.5 วินาที, ไฟ Clip, **True-peak** (oversample 4× จึงจับ inter-sample peak) พร้อม TP max
- **LUFS (ITU-R BS.1770 / EBU R128):** Momentary (400 ms), Short-term (3 s), Integrated (gating −70 LUFS และ −10 LU) ด้วย K-weighting
- **Phase/Stereo correlation** (−1 … +1)
- **ประหยัดพลังงาน:** ติดตั้ง tap เฉพาะเมื่อแผง Analyzer มองเห็นอยู่ **และ** แอพอยู่ foreground (ถอด tap ทันทีเมื่อไม่ใช่) และหยุดวาด 60 fps เมื่อไม่ได้เล่น
  → ค่า Integrated LUFS วัดเฉพาะช่วงที่ Analyzer ทำงาน (กดรีเซ็ตเพื่อเริ่มวัดใหม่)

### วิธีทดสอบเฟส 6
1. เล่นเพลง → แท็บ Player → เลื่อนลงเห็นแผง Analyzer: สเปกตรัมต้องขยับตามเพลงและลื่น (Xcode → Debug navigator ดู FPS/CPU บนเครื่องจริง)
2. เล่น sine 1 kHz (ไฟล์ทดสอบ) → ยอดสเปกตรัมต้องอยู่ที่ ~1 kHz; ตั้ง Preamp ใน EQ แล้วดูมิเตอร์ขยับตรงกัน
3. เล่นเพลงดัง ๆ โดยปิด Limiter (แท็บ Dynamics) → ไฟ Clip ติด/TP max เกิน 0; เปิด Limiter → TP max ไม่เกิน ceiling (ประมาณ −1)
4. สลับ FFT 4096/8192, Bar/Line, Smoothing ต่ำ/กลาง/สูง ผ่านเมนู ⚙︎
5. ปิดจอ/สลับไปแอพอื่น → การคำนวณหยุด (CPU ลดลง); กลับมา → เริ่มใหม่เอง
6. เพลงที่มี mastering มาตรฐาน (~ −14 ถึง −9 LUFS) ปล่อยเล่นสักครู่ แล้วดู Integrated ว่าสมเหตุสมผล
7. Unit test (⌘U): `FFTAnalyzerTests` (แอมพลิจูดถูกต้อง −6.02 dBFS, bin ตรง, mapper, engine ครบวงจร), `LevelMeterTests`
   (K-weighting ตรงตารางมาตรฐาน, **sine 997 Hz −23 dBFS = −23.0 LUFS**, gating, true-peak จับ inter-sample peak, peak hold, correlation)

**หมายเหตุ:** ผมตรวจสูตร K-weighting และค่า −23.0 LUFS ด้วย Python แยกต่างหากแล้วก่อนเขียนเทสต์ ส่วนมิเตอร์ที่ผ่าน tap
ปรับตามขนาด buffer ที่ระบบส่งมา (ขอ 1024 เฟรม ประมาณ 47 ครั้ง/วินาที) ส่วน UI วาดที่ ~60 fps

## เฟส 7 – แหล่งเสียงออนไลน์ + แท็บ YouTube

แท็บ **Library** มี 4 มุมมอง: Library · Queue · **Online** · **YouTube** และปุ่ม **+** เพิ่มได้ทั้งจาก Files และ **คลังเพลงในเครื่อง**

**หลักการ:** เพลงออนไลน์ถูกดาวน์โหลดลงแคช (`DownloadCache`) แล้วเล่นด้วย `AVAudioPlayerNode` + `AVAudioFile` → ผ่าน EQ/Dynamics/Effects ครบ
- **DownloadCache:** https เท่านั้น, แถบความคืบหน้า, ยกเลิกได้เมื่อเปลี่ยนเพลง, ตรวจว่าเล่นได้จริงก่อนใช้ (ไฟล์เสีย/หน้าเว็บถูกปฏิเสธและลบทิ้ง), จำกัดขนาดไฟล์ 400 MB, เก็บแบบ LRU รวมไม่เกิน 1 GB
  เนื้อหาที่ห้ามเก็บถาวรจะเก็บเป็น **ไฟล์ชั่วคราว** (ลบเมื่อเปลี่ยนเพลงและเมื่อเปิดแอพใหม่)
- **แหล่งที่มี:**
  | แหล่ง | หมายเหตุ |
  |---|---|
  | ไฟล์ในเครื่อง (Files) | เฟส 1 · ใช้ bookmark |
  | คลังเพลงในเครื่อง (`MPMediaPickerController`) | เฉพาะเพลงที่ `assetURL != nil` และไม่มี DRM · เพลง Apple Music แบบสมัครสมาชิกจะถูกข้ามพร้อมข้อความแจ้ง · ต้องอนุญาตการเข้าถึงคลังเพลง (`NSAppleMusicUsageDescription` ใส่ให้แล้วใน `project.yml`) |
  | ลิงก์เสียงตรง | วางลิงก์ https ของไฟล์ mp3/m4a/aac/wav/flac/aiff · **ไม่รองรับ .m3u8 (HLS)** เพราะ engine ที่ผ่าน DSP อ่านได้เฉพาะไฟล์ (แอพแจ้งข้อความชัดเจน) |
  | Internet Archive | ไม่ต้องใช้ key · ค้นหา → เปิดรายการเพลงในอัลบั้ม · ค่าเริ่มต้นแสดงเฉพาะเนื้อหาที่ระบุสิทธิ์เปิด (CC / Public Domain / LibriVox) ปิดได้ · เลือกไฟล์ MP3 ก่อน (FLAC/AAC รอง; Ogg เล่นไม่ได้จึงข้าม) |
  | Jamendo | ต้องใส่ **client_id ของคุณเอง** (สมัครฟรีที่ developer.jamendo.com; ฟรีสำหรับการใช้งานที่ไม่ใช่เชิงพาณิชย์) แอพไม่ฝังคีย์ใด ๆ · แสดงใบอนุญาต CC ของแต่ละเพลง |
  | Free Music Archive | **ไม่ได้ทำ** — ผมหา API สาธารณะที่ยังเปิดใช้งานและมีเงื่อนไขชัดเจนไม่เจอ (เว็บเปลี่ยนเจ้าของในปี 2019) จึงไม่เสี่ยงทำตามสเปคข้อ "ตรวจสอบเงื่อนไข API ก่อนใช้" |
- **เครดิต/ใบอนุญาต:** เพลงออนไลน์แสดงชื่อใบอนุญาต (เช่น CC BY-SA 4.0) ในรายการและหน้า Player พร้อมลิงก์ไปหน้าต้นทาง
- **แท็บ YouTube:** `WKWebView` เปิด youtube.com ตามปกติ มีป้าย **"เสียงจากแท็บนี้ไม่ผ่าน DSP"** · ไม่มีการดึง/แกะสตรีม ไม่แทรกสคริปต์ · เมื่อเข้าแท็บนี้แอพจะพักเสียงของตัวเอง และออกจากแท็บ = วิดีโอหยุด

### วิธีทดสอบเฟส 7 (ต้องมีอินเทอร์เน็ต)
1. Library → Online → Internet Archive → ค้นหา เช่น `jazz` → เปิดอัลบั้ม → แตะเพลง: แถบ "กำลังโหลด…" ขึ้น แล้วเสียงเล่น **และ EQ มีผล** (ลองลาก EQ ขณะเล่น)
2. เพิ่มเพลงออนไลน์ลง Library → ปิดแอพเปิดใหม่ → เล่นซ้ำได้ (รอบสองเล่นจากแคช ไม่โหลดใหม่)
3. Jamendo: ใส่ client_id → ค้นหา → เล่น; ลองเพลงที่ไม่อนุญาตดาวน์โหลด (ไฟล์ชั่วคราว)
4. วางลิงก์ตรง https://…/x.mp3 → "เล่น"; ลอง http:// และ .m3u8 → ต้องมีข้อความอธิบาย
5. + → คลังเพลงในเครื่อง → เลือกเพลงที่ซื้อ/ซิงก์ไว้ (เล่นได้) และเพลง Apple Music แบบสมัครสมาชิก (ต้องถูกข้ามพร้อมแจ้งเตือน)
6. YouTube: ป้ายเตือนต้องเห็นชัด, เล่นวิดีโอแล้วปรับ EQ → เสียงไม่เปลี่ยน (ตามที่ออกแบบ)
7. เปลี่ยนเพลงขณะกำลังโหลด → การโหลดเดิมต้องถูกยกเลิก ไม่ค้างแถบโหลด
8. Unit test (⌘U): `DownloadCacheTests` (จำลองเซิร์ฟเวอร์ด้วย URLProtocol: ดาวน์โหลด/แคช/HTTP error/HTML/ไฟล์เสีย/ไฟล์ใหญ่/LRU/ไฟล์ชั่วคราว), `OnlineCatalogTests` (parse JSON ของ Internet Archive/Jamendo, เลือกรูปแบบไฟล์, ใบอนุญาต, ลิงก์ตรง, Track เก่าอ่านได้)

**หมายเหตุ:** ผมตรวจ endpoint ของ Internet Archive (advancedsearch / metadata / download) และ Jamendo (`/v3.0/tracks`, `client_id`, `audio`, `audiodownload_allowed`) จากเอกสารสาธารณะแล้ว แต่ **ยังไม่ได้เรียกใช้จริง** (ไม่มีเครือข่ายในสภาพแวดล้อมของผม) — รูปแบบ JSON ที่ใช้ทำเทสต์เป็นตัวอย่างที่ผมสร้างตามเอกสาร ถ้า API ตอบต่างไปให้บอกผมแก้ parser
เมนูล้างแคช/ตั้งขนาดแคชจะอยู่ในหน้า Settings (เฟส 8)


## เฟส 8 – Settings, Loudness tools และ Sleep timer

- **Settings tab** เชื่อมกับหน้าตั้งค่าจริง: ภาษา, IO buffer, Loudness normalize, Loudness compensation, Sleep timer, EQ ต่อเพลง, ขนาด/ล้างแคช และ About
- **Loudness normalize:** วิเคราะห์ไฟล์เสียงแบบ offline ตาม LUFS/K-weighting แล้วจำผลต่อเพลงใน `Application Support/loudness.json`; ตั้ง gain ก่อนเริ่มเล่นเพื่อไม่ให้ระดับเสียงกระโดดหลังเริ่มเพลง; เลือก target −23/−18/−16/−14 LUFS; จำกัด boost สูงสุด +12 dB และลดสูงสุด −20 dB; ป้องกัน clipping ด้วย sample peak ceiling −1 dBFS
- **Loudness compensation:** เส้นโค้ง ISO 226:2003, ปรับระดับฟัง 40–85 phon แบบกำหนดเองหรือประมาณจาก output volume; fit เป็น Parametric EQ 10 แบนด์บน background thread
- **Sleep timer:** 15/30/45/60/90 นาที หรือหยุดเมื่อจบเพลง; cosine fade 10 วินาทีสุดท้าย; ยกเลิกได้จาก Settings หรือ Player toolbar
- **Per-track EQ:** จำ Graphic EQ/Preamp แยกตามเพลง และ restore เมื่อเปลี่ยนกลับมาเล่นเพลงเดิม
- **Cache settings:** เลือก 250/500/1000/2000 MB และล้างแคชเพลงออนไลน์

### วิธีทดสอบเฟส 8
1. เปิด Settings → Loudness normalize → เล่นเพลงที่มีระดับเสียงต่างกัน: gain ต้องถูกตั้งก่อนเริ่มเล่น และเปลี่ยน target ระหว่างเล่นแล้วค่อย ๆ ปรับโดยไม่มีเสียงคลิก
2. เปิด prevent clipping แล้วตรวจเพลงที่มี peak ใกล้ 0 dBFS: gain boost ต้องไม่ทำให้ sample peak เกิน −1 dBFS (ยังมี Limiter ท้ายสายเป็นด่านสุดท้าย)
3. เปิด Loudness compensation แล้วปรับ 40/60/80 phon: ย่านเบส/แหลมต้องเสริมตามความแรง; 1 kHz เป็นจุดอ้างอิง 0 dB
4. ตั้ง Sleep timer 15 นาที: เหลือ 10 วินาทีสุดท้ายเสียงต้องค่อย ๆ เบาลงและหยุด; ทดสอบ “จบเพลงนี้แล้วหยุด” และยกเลิก
5. เปิด EQ ต่อเพลง ปรับค่าเพลง A และ B สลับไปมา: แต่ละเพลงต้องคืนค่า Graphic EQ/Preamp ของตัวเอง
6. เปลี่ยนขนาดแคชและล้างแคช: ยอดขนาดแคชต้องอัปเดต
7. Unit tests: `Phase89Tests` (Normalization gain/clipping, ISO 226, Sleep fade)

**หมายเหตุ:** Loudness normalize วิเคราะห์ทั้งไฟล์ (ไม่จำกัด 10 นาที) และใช้ K-weighted Integrated LUFS จาก meter ใน Phase 6; รองรับการประเมินเสียง mono/stereo ตาม channel input ที่ meter รับได้ 1–2 ช่อง. Peak protection เป็น sample-peak ไม่ใช่ true-peak; Limiter ท้ายสายยังคงจำเป็น

## เฟส 9 – Linear-phase Parametric EQ

- เพิ่มโหมด **Minimum-phase / Linear-phase 2048 / Linear-phase 4096** ในหน้า Parametric EQ
- ออกแบบ FIR แบบ symmetric จาก magnitude response ของ Parametric EQ จริง (`BiquadMath`) โดย cosine-sum inverse transform และ Hann window; งานออกแบบทำบน background task และ debounce 40 ms ขณะลากจุด
- ประมวลผลด้วย partitioned FFT convolution (partition 512, สูงสุด 4096 taps, สูงสุด 8 ช่อง) ใน AU ที่เขียนเอง; render path ไม่ allocate และใช้ try-lock สำหรับเปลี่ยน filter
- สลับฟิลเตอร์ด้วย crossfade 1 block; UI แสดง latency โดยรวม block latency + FIR group delay; ถ้า AU/FIR สร้างไม่สำเร็จจะกลับไป Minimum-phase และปิดตัวเลือก Linear-phase
- บันทึก phase mode พร้อม snapshot ของ Parametric EQ

### วิธีทดสอบเฟส 9
1. เล่นเพลงใน Minimum-phase แล้วสลับ Linear-phase 2048/4096: เสียงต้องผ่าน EQ และ UI แสดง latency ที่ sample rate ปัจจุบัน
2. ตั้ง Flat: response ของ FIR ต้องใกล้ 0 dB ตลอดย่านที่ทดสอบ และ impulse response ต้องสมมาตร
3. ตั้ง Peak +6 dB ที่ 1 kHz: วัด response ของ FIR เทียบกับ `BiquadMath.totalResponseDB` ที่ความถี่ทดสอบหลายจุด; ตรวจ ripple/ความคลาดเคลื่อนจาก finite taps
4. เปลี่ยนค่า EQ ระหว่างเล่น: filter ใหม่ต้อง crossfade โดยไม่เกิด click; สลับโหมดและ seek ตรวจว่าบัฟเฟอร์ไม่ค้างจากเพลงก่อน
5. ทดสอบ 44.1/48/96 kHz, mono/stereo และไฟล์หลาย channel; ตรวจ latency และ CPU บนอุปกรณ์จริง
6. Unit tests: `Phase89Tests` (FIR symmetry/unity response, latency), ร่วมกับ `BiquadMathTests`

**ข้อจำกัดที่ต้องทราบ:** FIR linear-phase เพิ่ม latency จริงและ CPU มากกว่า Minimum-phase; การสลับโหมด reset history buffer จึงอาจมีเสียงเงียบสั้น ๆ. การชดเชย latency สำหรับ video sync/AV sync ยังไม่ได้ทำ. ค่า latency ที่ UI แสดงเป็นค่าคำนวณจาก partition/group delay ไม่ใช่การวัด end-to-end ของ hardware route. ต้องยืนยันบน iPhone/iPad จริงก่อนถือว่าผ่านเกณฑ์ใช้งานจริง

## สถานะการตรวจสอบชุดส่งมอบ

**ขอบเขต Phase 9:** archive ที่ได้รับไม่มีเอกสารแยกอธิบาย Phase 9; การจัด Phase 9 เป็น Linear-phase EQ อ้างอิงจากไฟล์ `LinearPhaseEQ.swift`, `LinearPhaseDesigner.swift`, `FIRConvolver.swift` และการเชื่อมต่อที่มีอยู่ในชุดไฟล์ ไม่ได้อ้างว่าเป็นข้อกำหนด Phase 9 ฉบับต้นฉบับ

- รวม source Phase 1–7 จาก `EQApp_Phase7.zip` กับไฟล์ Phase 8–9 ใน archive และผสานไฟล์ที่มีชื่อซ้ำเป็นเวอร์ชันล่าสุด
- เชื่อม Settings tab, NormalizationService และ SleepTimer เข้ากับ PlayerViewModel; เชื่อม sample rate ให้ Loudness compensation; เพิ่ม fallback เมื่อ Linear-phase AU ใช้งานไม่ได้
- เพิ่ม `Phase89Tests.swift`
- ตรวจ syntax ของไฟล์ Swift ทั้งโปรเจกต์ด้วย Swift parser แล้ว **ผ่าน**
- **ยังไม่ได้ build หรือรัน XCTest ด้วย Xcode** เนื่องจากสภาพแวดล้อมนี้ไม่มี Xcode/iOS SDK และไม่สามารถทดสอบ AVAudioEngine/AudioUnit บนอุปกรณ์จริงได้. จึงไม่อ้างว่า build/test บนอุปกรณ์ผ่านแล้ว


## รายงานการตรวจสอบ

ดูรายละเอียดผลตรวจและข้อจำกัดที่ยังต้องทดสอบได้ที่ [`Docs/Verification.md`](Docs/Verification.md)

รันตรวจไวยากรณ์ Swift ทั้งโปรเจกต์ด้วย `./Scripts/validate-source.sh` (เป็น syntax check เท่านั้น ไม่แทน Xcode build หรือ XCTest)


## Library improvements (added)

- Search the local library and listening history by title or artist.
- Filter the library by All, Favorites, and Recently Played.
- Sort visible tracks by recently added, title, artist, or duration.
- Favorite tracks are persisted independently from the main library list.
- Listening history stores up to 100 unique tracks and is restored after relaunch.
- Removing a local library track also removes its favorite/history metadata to avoid stale entries.

## Important platform notes

- EQ/DSP processing applies only to audio routed through EQApp's own AVAudioEngine. iOS does not provide a public API for system-wide EQ.
- The YouTube web tab is a web view and its audio is not routed through EQApp's DSP.
- Apple Music subscription-protected items may not be playable as local files; import DRM-free files or use supported sources.
- A successful source/package validation is not the same as a signed IPA. Device installation still requires a valid Apple signing identity and provisioning profile for the selected distribution method.

## Visual identity update

- Replaced the app icon with a 1024×1024 EQApp neon spectrum/waveform artwork in `Assets.xcassets/AppIcon.appiconset`.
- Added a shared SwiftUI EQApp equalizer brand mark and premium artwork for the Player screen and Mini Player.
- Added a branded Precision Equalizer status header and updated the app accent color to cyan.
- The artwork is vector-like SwiftUI for in-app views; the app icon is a raster PNG asset.

## Upload readiness

This package is structured for upload to the existing GitHub repository. The iOS Simulator validation workflow can check compilation on GitHub Actions. A successful source upload does not itself produce a signed installable IPA; Apple signing credentials, a valid team, and the appropriate provisioning profile/device registration are still required for device distribution.

## Local music import reliability update

- Files imports are copied into the app's `Application Support/ImportedAudio` folder after security-scoped access and coordinated reading. This avoids depending on an external Files/iCloud URL after the import sheet closes.
- Imported files are validated with `AVAudioFile` before they are added to the Library and remain available for the EQApp DSP playback pipeline.
- Import feedback reports successful and failed files with the underlying error.
- The Music library picker only imports locally available, non-DRM assets. Subscription-protected Apple Music tracks cannot be routed through EQApp's DSP engine.

## DSP Digital Sound Console

A new `Console` tab provides a live control surface inspired by digital sound consoles. It reuses the existing audio engine nodes rather than creating a parallel or simulated DSP chain:

- MIX: live left/right peak and true-peak readouts, EQ/Dynamics/limiter quick controls, master preamp and limiter ceiling.
- EQ: direct 10-band Graphic EQ gain sliders and preamp/headroom control.
- PARAM / FX / SAVED: shortcuts to the existing Parametric EQ, Effects Rack and Presets screens.
- DYN: compressor threshold/ratio, Dynamics bypass and output limiter controls.
- SPACE: stereo width and mid/side gain controls.
- SIGNAL: displays the actual configured audio-chain order.

The analyzer tap is enabled only while the Console is visible and is removed when leaving the screen. The console does not claim to process system-wide audio or YouTube WebView audio; only audio routed through EQApp's AVAudioEngine is processed.

## Dual playback architecture (YouTube + DSP Player)

- **YouTube Player** remains the official YouTube website in a persistent `WKWebView`. Switching to other app tabs no longer destroys the web view or navigates it to `about:blank`. The user can pause YouTube using the pause control in the YouTube toolbar.
- **DSP Player** is the separate in-app audio player. Local files and supported licensed/direct online audio are resolved through `PlayerViewModel` and played by `AVAudioEngine`, so the app's EQ, dynamics, effects, limiter and analyzer can process those sources.
- Starting DSP playback requests a pause of any active YouTube HTML video to avoid two sources playing at once. This does not capture, extract, or reroute YouTube audio.
- YouTube audio is **not** processed by EQApp DSP. Background playback of YouTube inside `WKWebView` is subject to YouTube and iOS behavior and is not guaranteed; DSP Player background audio is the supported background path.


## 1.6 integration notes
- ClearView-style safe third-party domain filtering and optional YouTube cosmetic hiding are implemented natively with WebKit. This does not guarantee blocking in-stream YouTube ads.
- ReEQ-inspired 11-band Parametric EQ layout and live spectrum overlay are native Swift/AVAudioEngine features.
- See `Docs/RELEASE_1_6_TH.md` for exact scope and validation limits.


## Release 1.7
- Import flow now uses SwiftUI fileImporter, coordinated File Provider reads, sandbox copies, and relative local paths.
- See `Docs/RELEASE_1_7_TH.md` for the YouTube DSP limitation and validation status.


## 1.8 Import permission repair
- Security-scoped access is started synchronously inside the fileImporter callback and held through coordinated copying.
- Imported audio is copied into the app Documents sandbox and checked before adding to Library.
- See `Docs/RELEASE_1_8_TH.md`.


## 1.9 update
- Visible Library import button, original filenames preserved, expanded audio type picker.
- Native YouTube Music mini-player controls inspired by YT-Music-Mini-Player; PiP/background behavior depends on WebKit/iOS/YouTube.
