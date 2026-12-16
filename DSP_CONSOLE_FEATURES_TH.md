# DSP Digital Sound Console (ภาษาไทย)

เพิ่มแท็บ Console เป็นหน้าควบคุม DSP แบบ Digital Sound Console โดยเชื่อมกับ DSP Nodes เดิมของ EQApp

- MIX: มิเตอร์ Peak ซ้าย/ขวา, True Peak, Clip indicator, EQ/Dynamics/Limiter quick toggles, Master Preamp และ Limiter Ceiling
- EQ: Graphic EQ 5–60 แบนด์ แยก Left/Right, Preamp/Headroom และกราฟตอบสนอง
- PARAM: ทางลัดไป Parametric EQ เดิม
- FX: ทางลัดไป Effects Rack เดิม
- DYN: Dynamics bypass, Compressor Threshold/Ratio และ Limiter
- SPACE: Stereo Widener, Width, Mid Gain, Side Gain
- SAVED: ทางลัดไป Presets
- SIGNAL: แสดงลำดับสัญญาณจริงตาม AudioEngineManager

ข้อจำกัด: DSP ทำงานเฉพาะเสียงที่เล่นผ่าน AVAudioEngine ของ EQApp ไม่ใช่เสียงระบบหรือเสียงจาก YouTube WKWebView
\n## v2.7 — Stereo Presets and DSP State
- Export/import ไฟล์ JSON ชุดเดียวที่เก็บ Gain/Mute ของ L/R พร้อม Preamp และจำนวนแบนด์
- Undo/Redo เก็บสถานะ Stereo ทั้งสองช่อง
- การ Apply Preset, Reset และเปลี่ยนจำนวนแบนด์ ส่งการตั้งค่าใหม่เข้า DSP kernel

## v2.6 — Stereo Graphic EQ\n- EQ L / EQ R ปรับกราฟแยกช่องเสียงซ้ายและขวาจริงผ่าน channel-aware DSP kernel\n- MUTE ลด gain ของ band ลง -60 dB\n- 60 Graphic bands ต่อช่องรวมกับ Parametric EQ ได้สูงสุด 124 biquad sections ต่อช่อง\n- ต้องทดสอบ latency/CPU และฟัง A/B บนอุปกรณ์ iPhone จริงก่อน Release\n