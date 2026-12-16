# EQApp iOS — Complete Source + Cloud Build

โปรเจกต์นี้รวม Source Code EQApp Phase 1–9, Asset Catalog, XcodeGen project spec และ GitHub Actions + Fastlane สำหรับสร้าง Ad Hoc IPA บน macOS runner โดยใช้ Bundle ID เดิม:

`com.eqapp.player.taeiiz`

## สิ่งที่รวมไว้
- Swift source ทั้ง App / Audio / DSP / EQ / Effects / Dynamics / Analyzer / Player / Library / Presets / Services / Tests
- `project.yml` สำหรับสร้าง `EQApp.xcodeproj` ด้วย XcodeGen
- `Assets.xcassets` พร้อม Accent Color และ App Icon EQApp แบบ Neon Spectrum 1024×1024 PNG
- กราฟิกแบรนด์ EQApp สำหรับหน้า Player, Mini Player และหัวหน้า Graphic EQ
- `.github/workflows/ios-adhoc.yml`
- `Gemfile` และ `fastlane/Fastfile`
- คู่มือตั้งค่าและตรวจสอบ Source

## Build IPA จาก GitHub Actions
1. อัปโหลดเนื้อหาทั้งหมดใน ZIP นี้ไปไว้ที่ root ของ repository (ต้องเห็น `.github/workflows/ios-adhoc.yml` ที่ root)
2. สร้าง App ID `com.eqapp.player.taeiiz` ใน Apple Developer และลงทะเบียน UDID ของ iPhone 15
3. สร้าง private Git repository สำหรับ Fastlane Match storage
4. สร้าง App Store Connect API key ที่มีสิทธิ์จัดการ signing resources
5. เพิ่ม GitHub Actions Secrets:
   - `ASC_KEY_ID`
   - `ASC_ISSUER_ID`
   - `ASC_KEY_P8_BASE64` (เนื้อหาไฟล์ .p8 ที่แปลง Base64)
   - `APPLE_TEAM_ID`
   - `MATCH_GIT_URL`
   - `MATCH_PASSWORD`
   - `MATCH_GIT_BASIC_AUTHORIZATION` (Base64 ของ username:token สำหรับ private HTTPS match repo)
   - Optional variable `MATCH_GIT_BRANCH` (ค่าเริ่มต้น main)
6. ไป Actions → EQApp Ad Hoc IPA → Run workflow
7. เมื่อสำเร็จ ดาวน์โหลด artifact `EQApp-iOS-AdHoc` แล้วติดตั้ง IPA ผ่านช่องทาง Ad Hoc ที่รองรับ

## ข้อจำกัดที่ต้องทราบ
- การเปลี่ยนจาก `ad-hoc` เป็น `development` ไม่ได้สร้าง provisioning profile ให้เอง ทั้งสองแบบต้องมี signing assets ที่ตรงกับ Bundle ID และอุปกรณ์
- Workflow นี้ใช้ Fastlane Match เพื่อสร้าง/ดึง Apple Distribution certificate และ Ad Hoc provisioning profile แต่ Apple Developer ต้องอนุญาตบัญชี/API key ให้จัดการ App IDs, certificates และ profiles ได้ และ App ID ต้องลงทะเบียนได้ก่อน
- ถ้าหน้า Certificates, Identifiers & Profiles ของ Apple ยังแสดง Access Unavailable ต้องแก้สิทธิ์บัญชีหรือให้ Apple Developer Support ตรวจสอบก่อน; การ Build จะยังไม่ผ่าน signing
- Ad Hoc profile ต้องมี UDID ของ iPhone 15 อยู่ใน profile
- GitHub Actions สร้าง IPA บน macOS cloud; ไม่ต้องมี Mac ส่วนตัว แต่ต้องตั้งค่า Apple signing และ GitHub secrets ให้ครบ
- ZIP นี้ผ่านการตรวจ Swift syntax ด้วย `swiftc -frontend -parse` ในสภาพแวดล้อมที่มี Swift parser เท่านั้น ยังไม่ได้ยืนยัน Xcode build หรือการติดตั้งบน iPhone จริง เพราะไม่มี Xcode/iOS SDK และ signing credentials ในสภาพแวดล้อมนี้

## หมายเหตุ Asset Catalog
ไฟล์ JSON ที่ส่งมาได้รับการวางไว้เป็น:
- `Assets.xcassets/Contents.json`
- `Assets.xcassets/AccentColor.colorset/Contents.json`
- `Assets.xcassets/AppIcon.appiconset/Contents.json`

ไฟล์ AppIcon manifest อ้างถึง `icon-1024.png` ซึ่งรวมอยู่ใน ZIP นี้แล้ว ขนาด 1024×1024 PNG และตรวจสอบชื่อไฟล์ตรงกับ manifest แล้ว


## การนำเข้าเพลงและปุ่มคำอธิบาย
- ไปที่ Library → `+` → `ไฟล์จากแอพ Files` แล้วเลือกไฟล์เสียงที่เครื่องรองรับ
- แอปคัดลอกไฟล์เข้า Application Support ก่อนเพิ่มลง Library เพื่อลดปัญหาสิทธิ์เข้าถึงไฟล์ภายนอกหลังปิดแอป
- แตะไอคอน `ⓘ` ข้างชื่อโมดูลเพื่ออ่านวิธีทำงาน วิธีปรับ ต้นทาง/ปลายทางสัญญาณ และข้อควรระวัง
- YouTube WebView เป็นเส้นทางเสียงแยก ไม่ผ่าน DSP ของ EQApp
