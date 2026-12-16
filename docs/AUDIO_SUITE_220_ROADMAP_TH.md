# EQApp Audio Suite — 220 ฟังก์ชันใหม่ (Backlog และเกณฑ์รับงาน)

เอกสารนี้เป็นแผนเพิ่มความสามารถใหม่ต่อจากฐาน EQApp ที่มี Player, Graphic/Parametric EQ, Dynamics, Effects, Analyzer, Loudness tools, Online Library และ Preset อยู่แล้ว ไม่ใช่คำกล่าวอ้างว่าฟังก์ชันทั้งหมดถูกพัฒนาแล้ว

**กติกาการนับ:** 1 รายการต้องมีพฤติกรรมที่ผู้ใช้เรียกใช้ได้ มีพารามิเตอร์/สถานะที่ชัดเจน เชื่อมกับ signal path ที่ถูกต้อง และมี test หรือขั้นตอนทดสอบเฉพาะ ห้ามนับการเปลี่ยนสี ปุ่มลัด หรือการเปลี่ยนชื่อเป็นฟังก์ชันใหม่

**สถานะ ณ เริ่มงาน:** รายการ 220 รายการด้านล่างเป็น Planned ทั้งหมด จนกว่าจะเปลี่ยนสถานะเป็น Implemented + Unit-tested + Xcode-built + Device-verified ตามหลักฐานจริง

## แหล่งอ้างอิงการสำรวจฟังก์ชัน

- Neutron Music Player: PEQ/GEQ, per-channel processing, AutoEQ, loudness, crossfeed, compressor/limiter, speaker delay, reverb, resampling, polarity, mono, analyzers และ network sources.
- Poweramp Equalizer: configurable graphic/parametric bands, bass/treble, limiter, preamp, compressor และ balance.
- Wavelet: headphone AutoEQ, limiter, channel balance, virtualizer และ reverb.
- Logic Pro for iPad: compressor, multiband compressor, expander, limiter, noise gate, DeEsser, channel/linear-phase EQ และ metering.
- Audio Evolution Mobile Studio: real-time effects, parallel routing, sidechain, automation, MIDI remote และ multitrack workflows.

การสำรวจนี้ใช้เพื่อกำหนดหมวดความสามารถและแนวทาง UX เท่านั้น ไม่คัดลอกโค้ดหรือทรัพย์สินทางปัญญาของแอปอื่น

## ข้อจำกัดแพลตฟอร์มที่ต้องออกแบบตามจริง

- iOS ให้ EQApp ประมวลผลเฉพาะเสียงที่ผ่าน AudioEngine ของ EQApp; ไม่สามารถทำ system-wide EQ กับเสียงจากแอปอื่นหรือ YouTube WebView ได้
- อินพุตไมโครโฟน, Bluetooth route, USB audio และจำนวนช่องสัญญาณขึ้นกับ AVAudioSession, อุปกรณ์ และ API ที่ iOS เปิดให้
- ฟังก์ชันหลายเอาต์พุต/Crossover ต้องตรวจ hardware route จริงก่อนเปิดใช้งาน ห้ามแสดงว่ามี output แยกถ้าอุปกรณ์ไม่ได้เปิด route นั้น
- Room correction ต้องมีการวัดที่มีคุณภาพและไมโครโฟนที่เหมาะสม; ค่าที่คำนวณจากไมค์ iPhone ไม่ใช่การสอบเทียบ SPL ระดับห้องแบบมืออาชีพโดยอัตโนมัติ
- True-peak, THD, RT60 และ impulse response ต้องระบุว่าเป็น Estimate หรือ Measurement ตามวิธีวัดจริง

## รายการ 220 ฟังก์ชันใหม่

## ระบบไมโครโฟนและอินพุต (01–22)
- [ ] **001. เลือกแหล่งอินพุตไมโครโฟนตาม Audio Route ที่ iOS อนุญาต** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **002. แสดงชนิดไมโครโฟนที่เชื่อมต่อและสถานะ permission** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **003. ปรับ Input Trim แยกซ้ายและขวา** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **004. สลับ Mono / Stereo สำหรับอินพุต** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **005. เลือก Monitoring แบบ Off / Direct / DSP** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **006. ปรับ Direct Monitor Mix ระหว่างเสียงสดกับเสียงเล่น** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **007. ตั้ง High-pass สำหรับไมค์แบบอิสระจาก EQ เพลง** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **008. ตั้ง Low-pass สำหรับไมค์เพื่อตัดเสียงย่านสูง** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **009. Noise Gate เฉพาะช่องไมค์พร้อม Hold และ Hysteresis** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **010. Expander เฉพาะช่องไมค์พร้อม Soft Knee** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **011. Mic Compressor พร้อม Auto Makeup แบบเลือกได้** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **012. Mic De-esser แยกย่านเสียงซ่า** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **013. Mic Presence Enhancer แบบเปิดปิดได้** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **014. Mic Proximity Compensation ลดบวมระยะใกล้** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **015. Mic Plosive Filter สำหรับเสียงลม P/B** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **016. Mic Hum Notch 50 Hz** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **017. Mic Hum Notch 60 Hz** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **018. Mic Feedback Detector แสดงความถี่ที่เริ่มหอน** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **019. Mic Feedback Suppressor แบบ notch จำกัดจำนวนย่าน** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **020. Mic Ducking ลดเพลงเมื่อมีเสียงพูด** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **021. Mic Talkover พร้อม Threshold และ Release** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **022. Mic Input Calibration บันทึกระดับอ้างอิงของอุปกรณ์** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน

## Channel Strip และ Mixer (23–44)
- [ ] **023. Channel Strip อิสระต่อแหล่งเสียงแต่ละช่อง** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **024. ตั้งชื่อและสีประจำช่อง** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **025. ปรับ Fader แบบ dB พร้อมค่า numeric** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **026. Pan ซ้ายขวาแบบ constant-power** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **027. ปุ่ม Mute แยกต่อช่อง** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **028. ปุ่ม Solo แยกต่อช่อง** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **029. Solo แบบ PFL ก่อน Fader** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **030. Solo แบบ AFL หลัง Fader** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **031. Trim ก่อน Fader แยกจาก Fader** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **032. Meter Pre-Fader และ Post-Fader** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **033. Peak Hold และ Clip Reset ต่อช่อง** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **034. Phase Invert ต่อช่อง** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **035. Stereo Link สองช่องเป็นคู่** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **036. Channel Copy / Paste Settings** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **037. Channel Reset แบบยืนยัน** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **038. Channel Preset บันทึก Strip ทั้งชุด** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **039. Group Bus รวมหลายช่อง** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **040. VCA Group ควบคุมระดับหลายช่องโดยไม่รวมสัญญาณ** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **041. Subgroup Bus พร้อม Insert Processing** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **042. Aux Send แบบ Pre-Fader** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **043. Aux Send แบบ Post-Fader** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **044. FX Return แยกจากช่องต้นทาง** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน

## Routing และ Signal Flow (45–66)
- [ ] **045. แผนผัง Signal Flow แบบแตะดูแต่ละ Node** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **046. ลากเปลี่ยนลำดับ Insert Processor** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **047. จุด Insert แบบ Pre-EQ / Post-EQ / Pre-Fader / Post-Fader** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **048. ส่งสัญญาณแยกไป Main และ Aux** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **049. กำหนด Output Bus ตาม Route ที่ระบบเปิดให้** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **050. Channel-to-Bus Matrix พร้อม Mute รายเส้นทาง** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **051. เลือก Stereo Pair สำหรับ Output** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **052. Downmix Matrix สำหรับไฟล์หลาย Channel** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **053. Upmix Stereo เป็น Layout ที่รองรับโดยไม่สร้างช่องปลอม** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **054. Mono Sum พร้อมป้องกันระดับเพิ่มเกิน** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **055. เลือก L-only Monitor** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **056. เลือก R-only Monitor** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **057. สลับ L/R สำหรับตรวจสาย** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **058. Mid-only Monitor** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **059. Side-only Monitor** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **060. Mid/Side Encode และ Decode พร้อมตรวจ null** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **061. Polarity Check ระหว่างสองช่อง** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **062. Latency Compensation ระหว่าง Bus** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **063. Delay Compensation สำหรับ Insert ภายในแอป** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **064. Feedback Loop Guard ในกราฟ Routing** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **065. แสดงสถานะ Node ที่ Bypass หรือ Offline** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **066. Export Signal Flow เป็นภาพและ JSON** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน

## Crossover และ Speaker Management (67–88)
- [ ] **067. 2-way Crossover สำหรับ Main/Sub** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **068. 3-way Crossover สำหรับ Low/Mid/High** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **069. 4-way Crossover สำหรับระบบหลายทาง** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **070. 5-way Crossover สำหรับระบบลำโพงหลายทาง** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **071. เลือก Linkwitz-Riley 12/24/36/48 dB ต่อ Octave** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **072. เลือก Butterworth 6/12/18/24/36/48 dB ต่อ Octave** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **073. เลือก Bessel Crossover** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **074. ปรับจุดตัดแยกต่อ Output** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **075. ปรับ Gain แยกต่อย่าน Crossover** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **076. ปรับ Polarity แยกต่อ Output** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **077. ปรับ Delay เป็น ms แยกต่อ Output** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **078. คำนวณ Delay จากระยะลำโพงเป็นเมตร/ฟุต** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **079. คำนวณระยะจากค่า Delay** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **080. Subwoofer Low-pass และ Main High-pass Link** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **081. ปรับ Subwoofer Level แยกจาก Master** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **082. ตั้ง Subsonic Protection ต่อ Subwoofer** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **083. ตั้ง High-frequency Driver Protection** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **084. แสดงผลรวม Acoustic Crossover Curve** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **085. แสดงผลรวม Electrical Crossover Curve** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **086. Alignment View สำหรับเทียบ Phase รอบจุดตัด** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **087. Preset ลำโพงแยกตามรุ่นและผู้ใช้สร้างเอง** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **088. Speaker Output Mute / Solo สำหรับตรวจทีละทาง** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน

## Advanced EQ และ Tone Tools (89–110)
- [ ] **089. Dynamic EQ ที่ Gain เปลี่ยนตาม Threshold** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **090. Dynamic EQ แยก Upward / Downward** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **091. Dynamic EQ Sidechain External ภายใน Mixer** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **092. Dynamic EQ Sidechain Internal จากย่านเดียวกัน** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **093. Auto Notch จาก Peak ที่ผู้ใช้เลือกใน Spectrum** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **094. Notch Tracking สำหรับ Feedback แบบจำกัดย่าน** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **095. Spectral Tilt EQ ปรับความเอียงทั้งย่าน** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **096. Low Shelf / High Shelf แบบเลือก Slope** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **097. Band Solo Audition ฟังเฉพาะย่านที่เลือก** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **098. Band Difference Audition เปรียบเทียบก่อนและหลังย่าน** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **099. EQ Match จาก Reference Track** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **100. EQ Match แบบ Strength 0–100 เปอร์เซ็นต์** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **101. Target Curve Editor พร้อมจุดควบคุม** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **102. Headphone Target Curve แยกอุปกรณ์** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **103. Speaker Target Curve แยกห้อง** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **104. Auto Gain Match ระหว่าง EQ Bypass และ Active** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **105. EQ Snapshot A/B/C/D** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **106. EQ Lock Frequency ป้องกันเลื่อนจุดโดยไม่ตั้งใจ** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **107. EQ Band Link สำหรับแก้หลาย Band พร้อมกัน** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **108. EQ Band Group พร้อม Copy / Paste** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **109. EQ Response Difference Graph** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **110. EQ Parameter Export เป็น CSV และ JSON** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน

## Dynamics และ Mastering (111–132)
- [ ] **111. Transient Shaper แยก Attack และ Sustain** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **112. Transient Shaper แบบ Multiband** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **113. Upward Compressor สำหรับยกเสียงเบา** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **114. Parallel Compression พร้อม Blend** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **115. New York Compression Preset ที่ปรับค่าได้** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **116. Peak Compressor แยกจาก RMS Compressor** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **117. Lookahead Compressor ปรับเวลาได้** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **118. Auto Release ตามจังหวะสัญญาณ** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **119. Sidechain Filter สำหรับ Compressor** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **120. External Sidechain จาก Bus ภายใน** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **121. Multiband Gate** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **122. Multiband Expander** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **123. Multiband De-esser** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **124. Dynamic Bass Control ป้องกันเบสพุ่ง** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **125. Vocal Rider แบบปรับ Gain ช้า ๆ อัตโนมัติ** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **126. Auto Makeup Gain พร้อมเพดานสูงสุด** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **127. True-Peak Limiter Oversampling เลือก 2x/4x/8x** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **128. Clipper แบบ Soft / Hard / Diode** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **129. Lookahead Clipper พร้อม Oversampling** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **130. Headroom Monitor ต่อ Stage** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **131. Crest Factor Meter ต่อช่วงเวลา** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **132. Mastering Chain Preset พร้อม Gain Staging Guide** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน

## Effects และ Spatial Audio (133–154)
- [ ] **133. Tube Saturation แบบ 2nd Harmonic** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **134. Transformer Saturation แบบ Harmonic Profile** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **135. Tape Saturation พร้อม Bias** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **136. Tape Wow และ Flutter** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **137. Soft Clipper แบบเลือก Curve** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **138. Hard Clipper แบบกำหนด Ceiling** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **139. Exciter แยก Low / High Band** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **140. Stereo Delay แบบซ้ายขวาอิสระ** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **141. Ping-Pong Delay แบบ Sync Tempo** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **142. Multi-tap Delay สูงสุด 8 Tap** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **143. Convolution Reverb จาก Impulse Response** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **144. IR Browser พร้อม Preview** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **145. Cabinet Simulator ด้วย IR** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **146. Room Simulator แบบ Early Reflections** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **147. Early Reflection Editor** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **148. 3D Binaural Panner สำหรับไฟล์ Stereo** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **149. Stereo Rotation แบบคง Mono Center** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **150. Mid/Side Width Automation** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **151. Frequency-dependent Stereo Width** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **152. Low-frequency Mono Maker พร้อม Crossover** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **153. Headphone Crossfeed Profiles หลายแบบ** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **154. Effect Rack Parallel Chain และ Wet/Dry Bus** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน

## Room / Speaker Measurement และ Calibration (155–176)
- [ ] **155. Measurement Wizard แนะนำขั้นตอนก่อนวัด** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **156. ตรวจระดับ Input ก่อนเริ่ม Sweep** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **157. ตรวจ Noise Floor ก่อนวัด** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **158. Log Sweep Generator พร้อมระดับปลอดภัย** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **159. Pink Noise Generator แบบ Calibrated Level** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **160. White Noise Generator แบบ Calibrated Level** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **161. Impulse Response Capture** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **162. Impulse Response Peak และ Arrival-Time Detection** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **163. Frequency Response Smoothing 1/6 Octave** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **164. Frequency Response Smoothing 1/12 Octave** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **165. Frequency Response Smoothing 1/24 Octave** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **166. RTA Averaging แบบ Slow / Medium / Fast** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **167. หลายตำแหน่งวัดแล้วหาค่า Spatial Average** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **168. Room Mode Calculator จากขนาดห้อง** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **169. Room Mode Overlay บนกราฟ Response** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **170. RT60 Estimator จาก Impulse Response** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **171. ETC Energy-Time Curve** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **172. Waterfall Decay Plot** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **173. Speaker Distance and Delay Assistant** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **174. Before / After Measurement Overlay** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **175. Auto Correction จำกัด Boost/Cut ตาม Safety Limit** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **176. Measurement Report Export เป็น PDF/CSV** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน

## Analyzer และ Monitoring (177–198)
- [ ] **177. Real-time Oscilloscope แบบ Waveform** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **178. XY Lissajous Stereo Scope** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **179. Goniometer พร้อม Persistence** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **180. Spectrogram แบบ Waterfall** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **181. Spectrogram แบบ Scrolling** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **182. Peak Frequency Tracker** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **183. Fundamental Frequency Detector** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **184. Harmonic Distortion Estimator** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **185. THD Estimate จาก Test Tone** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **186. Noise Floor Trend Graph** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **187. RMS History Graph** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **188. Peak History Graph** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **189. True-Peak History Graph** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **190. LUFS Short-term History Graph** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **191. LUFS Range / LRA Estimator** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **192. Phase Correlation History** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **193. Stereo Width Meter ตามความถี่** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **194. Clipping Event Counter พร้อม Timestamp** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **195. Dropout / Buffer Underrun Counter** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **196. Audio Route Change Log** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **197. Sample Rate / Channel Count Monitor** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **198. CPU / Render-Time Budget Monitor** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน

## Workflow, Presets และ Device Profiles (199–220)
- [ ] **199. Scene Snapshot บันทึก Mixer/EQ/FX/Routing ทั้งชุด** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **200. Scene Recall แบบ Crossfade** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **201. Scene A/B Compare** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **202. Scene Import / Export JSON** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **203. Scene Backup พร้อม Version Schema** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **204. Undo / Redo ระดับ Mixer ทั้งระบบ** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **205. Automation Lane สำหรับ Fader** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **206. Automation Lane สำหรับ EQ Gain** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **207. Automation Lane สำหรับ Effect Mix** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **208. Automation Lane สำหรับ Crossover Output** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **209. Automation Playback Sync กับเพลง** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **210. Tap Tempo สำหรับ Delay** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **211. Tempo Map สำหรับเพลงที่เปลี่ยน BPM** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **212. External MIDI Learn สำหรับ Parameter** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **213. กำหนด MIDI CC ต่อ Control** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **214. รองรับ Bluetooth MIDI Controller ที่ iOS มองเห็น** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **215. Accessibility Labels สำหรับทุก DSP Control** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **216. VoiceOver Value Announcement สำหรับ Meter** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **217. Preset Tag / Search / Favorite** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **218. Preset Compare พร้อม Loudness Match** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **219. Device Profile แยกตามหูฟัง/ลำโพง/USB DAC** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน
- [ ] **220. Export Session Diagnostics สำหรับรายงานปัญหา** — Planned; ยังไม่ถือว่าใช้งานได้จนกว่าจะมีโค้ดและ Test ผ่าน


## เกณฑ์ตรวจ 20 รอบก่อนพิจารณา Merge เข้า main

1. ตรวจว่าไม่มีรายการซ้ำกับความสามารถเดิมใน Source/README
2. ตรวจ API availability ตาม iOS deployment target
3. ตรวจ Swift syntax ของทุกไฟล์ที่เปลี่ยน
4. ตรวจ XcodeGen project generation
5. Xcode build สำหรับ iOS Simulator
6. Xcode build สำหรับ generic iOS device แบบไม่เซ็นชื่อ
7. รัน Unit Tests ทั้งหมด
8. รันทดสอบ DSP math ด้วยค่าขอบเขตและ reference vectors
9. ทดสอบ NaN, infinity, ค่าติดลบ และค่าที่เกินช่วง
10. ทดสอบ sample rate 44.1/48/96 kHz
11. ทดสอบ Mono, Stereo และ channel layout ที่อุปกรณ์รองรับ
12. ทดสอบ parameter smoothing และการเปลี่ยนค่าโดยไม่เกิด click/pop
13. ทดสอบ bypass, mute, solo, reset และ preset restore
14. ทดสอบ signal routing เพื่อยืนยันว่าไม่มี feedback loop
15. ทดสอบ headroom, clipping และ limiter ceiling
16. ทดสอบ interruption, route change, Bluetooth connect/disconnect
17. ทดสอบ background/foreground, lock screen และ memory lifecycle
18. ทดสอบ UI บน iPhone ขนาดหน้าจอเล็ก/ใหญ่และ Dynamic Type
19. ตรวจ CPU, render deadline, latency, memory และ battery usage
20. ตรวจ IPA artifact, Bundle IDs, embedded extensions, version/build และทำ regression test ซ้ำ

**กฎการผ่าน:** แต่ละรอบต้องบันทึกคำสั่ง/ผลลัพธ์/หลักฐาน หากรอบใด Fail ต้องแก้และเริ่มชุดตรวจที่ได้รับผลกระทบใหม่ ไม่อนุญาตให้สรุปว่า “ผ่าน 20 รอบ” จากการรันคำสั่งเดิมซ้ำโดยไม่ตรวจผล

## Release Gate

- ห้าม Merge PR หรืออัปเดต main หาก Xcode build, tests หรือ artifact verification ยัง Fail/Pending
- ห้ามทำเครื่องหมายฟังก์ชันว่าใช้งานได้จริงหากมีเพียง UI หรือ stub
- ฟังก์ชันที่ต้องใช้ hardware ต้องระบุ Hardware-tested แยกจาก Simulator-tested
- การสร้าง Unsigned IPA สำเร็จไม่ได้หมายถึงติดตั้งบน iPhone ได้ทันที; การติดตั้งต้องผ่าน signing/provisioning ที่ถูกต้อง
