# Pro Console (v3.3)

แท็บ Console เดิมถูกแทนด้วย `ProConsoleView` (โค้ดใน `modules/v37/Console`, ติดตั้งโดย `scripts/patch_v37.py`)

| แท็บ | ต่อกับ DSP จริง |
|---|---|
| EQ RACK | Graphic EQ 5–60 แบนด์ แยก L/R, LINK L/R, LED จากสเปกตรัม/VU, กดค้างเทียบก่อน-หลัง, INPUT (preamp), CEILING (limiter), มิเตอร์ OUT/GR |
| PARAM | ParametricEQView เดิม |
| DYNAMICS / XOVER | Multiband 3–5 ย่าน, Compressor, Gate, Limiter, จุดตัดความถี่ |
| FX RACK | Bass, Widener, De-esser, Reverb, Delay, Chorus |
| SPATIAL | Balance, ระดับ L/R, โหมดช่อง, Mid/Side |
| SIGNAL / RTA | ผังสัญญาณ + เส้นทางเสียงจริง, สเปกตรัม, VU เข็ม |
| ตู้ BT | ตั้งต้นรูปทรงเบสตามขนาดดอกลำโพง (เขียนทับแบนด์ <400 Hz) |
| พรีเซ็ต / แชร์สูตร / รับสูตร | สูตร `EQAPP1.…` (QR/ข้อความ) เก็บ EQ L/R + Dynamics + Limiter + FX + Channel; สแกนด้วยกล้อง/รูป/วางข้อความ |

ยังไม่มี: Subsonic, Tube Drive, 8D Pan, Mic Lab, Adv FX (ต้องเพิ่ม DSP kernel ใหม่), สูตรยังไม่รวมแบนด์ Parametric
ต้อง build บน Xcode และทดสอบบน iPhone จริง (CPU ของ Rack 60 แบนด์ × 2, กล้องสแกน QR)
