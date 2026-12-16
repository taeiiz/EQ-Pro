# ระบบเล่นเพลงสองแบบใน EQApp

## 1) YouTube Player
- เปิดเว็บไซต์ YouTube อย่างเป็นทางการภายในแอป
- เก็บ WKWebView ไว้ตลอดอายุ RootTabView เมื่อสลับแท็บจึงไม่สั่งปิดหน้าเว็บหรือโหลด about:blank
- มีปุ่มหยุด YouTube ชั่วคราว
- ไม่ดึงสตรีม ไม่แกะ URL เสียง และไม่ส่งเสียง YouTube เข้า DSP

## 2) DSP Player
- เป็นตัวเล่นแยก ใช้ AVAudioEngine ของ EQApp
- รองรับไฟล์จาก Library และแหล่งออนไลน์ที่แอปมีสิทธิ์เล่น เช่น Direct URL, Internet Archive และ Jamendo ตามเงื่อนไขของแต่ละแหล่ง
- เสียงที่เล่นผ่านเส้นทางนี้จึงผ่าน Graphic EQ, Parametric EQ, Dynamics, Effects, Limiter และ Analyzer ตามการตั้งค่า
- เมื่อเริ่มเล่น DSP ระบบจะสั่ง pause วิดีโอ YouTube ที่กำลังเล่น เพื่อลดปัญหาเสียงซ้อน

## ข้อจำกัดที่ต้องทราบ
- YouTube Player ไม่สามารถปรับ EQApp DSP ได้ เนื่องจากเสียง WebKit ไม่ได้ผ่าน AVAudioEngine
- การเล่น YouTube เบื้องหลังเมื่อปิดหน้าจอไม่รับประกัน ขึ้นอยู่กับ YouTube และ iOS
- DSP Player รองรับ background audio ผ่าน AVAudioSession และ UIBackgroundModes audio ที่ตั้งไว้ แต่ต้องทดสอบบน iPhone จริง
