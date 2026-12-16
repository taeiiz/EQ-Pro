# EQApp — รายการฟีเจอร์และสถานะ (อัปเดต phase C)

## ฟีเจอร์ที่มีอยู่ใน Source Code

### เครื่องเล่นและคลังเพลง
- นำเข้าไฟล์เสียงจาก Files ผ่าน Document Picker และเก็บ Security-Scoped Bookmark
- นำเข้ารายการจากคลังเพลงของ iOS โดยรายการที่ติด DRM อาจเล่นไม่ได้
- เล่น / หยุดชั่วคราว / หยุด / เลื่อนตำแหน่งเพลง
- คิวเพลง: เพิ่ม, เล่นถัดไป, ลบ, จัดลำดับ
- Shuffle และ Repeat: ปิด / ทั้งคิว / เพลงเดียว
- Previous / Next และควบคุมผ่าน Lock Screen / Control Center
- แคชเพลงออนไลน์และแสดงความคืบหน้าการดาวน์โหลด
- แหล่งเพลงออนไลน์ที่ผ่าน DSP: Direct URL, Internet Archive, Jamendo, **Audius**, **ccMixter**, **Freesound**
- แท็บ YouTube เป็น WKWebView แยกจากสาย DSP (เสียงไม่ผ่าน EQ)

### EQ และเสียง
- Graphic EQ 5 / 7 / 10 / 15 / 30 / 35 / 45 / 60 แบนด์ พร้อม Preamp, Bypass และแยกปรับซ้าย/ขวา (L/R) ผ่าน DSP channel-aware kernel
- Parametric EQ พร้อมกราฟตอบสนอง + **แบนด์แยกซ้าย/ขวา/ทั้งสอง** (L / R / L+R)
- Linear-phase FIR EQ พร้อมค่าหน่วงที่คำนวณจากตัวกรอง
- **AutoEq ออนไลน์**: ค้นหาหูฟังจากฐานข้อมูล AutoEq → ใช้กับ Parametric (แม่น) หรือ Graphic 10 แบนด์ / บันทึกเป็นพรีเซ็ต
- นำเข้าไฟล์ AutoEq GraphicEQ.txt จาก Files
- Preset สำเร็จรูปและ Preset ผู้ใช้: บันทึก, เปลี่ยนชื่อ, ลบ, นำเข้า/ส่งออก JSON
- จำค่า Graphic EQ/Preamp แยกตามเพลง
- Dynamics และ Multiband processing
- Effects ที่รองรับโดยโมดูล DSP ในโปรเจกต์
- Limiter และการป้องกัน clipping
- Loudness normalization โดยเก็บผลวิเคราะห์
- Loudness compensation อ้างอิง ISO 226
- Spectrum Analyzer, RMS/Peak meters และ Loudness display
- Sleep timer แบบนับถอยหลังพร้อม fade และหยุดเมื่อจบเพลง
- Undo/Redo (จำกัดขั้น) ในหน้าปรับ EQ
- **โหมดวัดเสียง**: เล่น sweep/pink ผสมทับเพลง (ไม่หยุดเพลง) + บันทึกจากไมค์ + แนะนำแบนด์ชดเชยใส่ Parametric
- กราฟ EQ แสดงเส้น L/R แยกเมื่อมีแบนด์ที่ไม่ใช่ทั้งสองข้าง

### ฟีเจอร์คลังเพลง
- ค้นหาเพลงจากชื่อหรือศิลปิน
- ตัวกรอง: ทั้งหมด / รายการโปรด / เล่นล่าสุด
- เรียงตาม: เพิ่มล่าสุด / ชื่อเพลง / ศิลปิน / ความยาว
- บันทึกรายการโปรดข้ามการเปิดแอปใหม่
- ประวัติการฟังล่าสุดสูงสุด 100 เพลงและไม่บันทึกเพลงซ้ำ
- ไฟล์เก็บใน Documents/EQApp Music (เห็นในแอป Files)

## ข้อจำกัดที่ต้องเข้าใจ
- iOS ไม่อนุญาตให้แอปทั่วไปปรับ EQ ให้เสียงของแอปอื่นทั้งระบบ — EQApp ประมวลผลเฉพาะเสียงที่เล่นผ่าน AudioEngine ภายในแอป
- เสียงจาก YouTube WebView **ไม่ผ่าน DSP**
- Apple Music แบบสมาชิกอาจมี DRM และเล่นผ่าน AudioEngine ไม่ได้
- Graphic EQ L/R ใช้ peak-filter mapping ใน DSP kernel ร่วมกับ Parametric EQ; ต้องทดสอบ CPU และการตอบสนองบน iPhone จริงก่อน Release
- โหมดวัดด้วยไมโครโฟน (Room / Headphone) ยังไม่มี
- Online API ต้องทดสอบกับเครือข่ายจริงและเงื่อนไขของผู้ให้บริการ
- ต้อง Build ด้วย Xcode/iOS SDK และทดสอบบน iPhone จริงก่อนระบุว่า Release Ready

## v2.7 — Stereo workflow and DSP synchronization
- Stereo Graphic EQ preset JSON เก็บจำนวนแบนด์, Gain L/R, Mute L/R และ Preamp ในไฟล์เดียว
- นำเข้า/ส่งออก Stereo Preset จากหน้า Graphic EQ
- Undo/Redo เก็บสถานะทั้งสองช่อง L/R แทนการเก็บเฉพาะ Bank ที่เลือก
- การ rebuild ค่า EQ จาก preset, band count และ reset แจ้ง DSP kernel เพื่ออัปเดตเสียงจริง

## v2.6 — Stereo Graphic EQ\n- Bank A = Left (L), Bank B = Right (R)\n- Graphic EQ ใช้ channel-aware DSP kernel ไม่ต่อ AVAudioUnitEQ แบบ stereo-linked สี่ชุด\n- Linear-phase Parametric EQ ยังคงให้ Graphic EQ ทำงานใน minimum-phase path\n- Stereo preset schema v1 รองรับ Gain/Mute L/R และ Preamp; ยังต้องทดสอบ import/export และ migration บนอุปกรณ์จริง\n\n## CI
- `ios-validation.yml`: Build สำหรับ iOS Simulator โดยไม่ต้อง Signing
- `ios-adhoc.yml`: Build Ad Hoc IPA (ต้องตั้งค่า secrets ให้ครบ)
