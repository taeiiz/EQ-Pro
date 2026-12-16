import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var compensation: LoudnessCompensationNode
    @EnvironmentObject private var sleepTimer: SleepTimerController
    @EnvironmentObject private var perTrack: PerTrackPresetStore
    @EnvironmentObject private var appState: AppState

    @State private var cacheBytes: Int64 = 0
    @State private var confirmClearCache = false
    @State private var confirmClearPerTrack = false
    @State private var showMeasurement = false

    private var compBinding: Binding<CompensationSettings> {
        Binding(get: { compensation.settings }, set: { new in compensation.update { $0 = new } })
    }

    var body: some View {
        NavigationStack {
            Form {
                languageSection
                playbackSection
                webProtectionSection
                normalizeSection
                compensationSection
                sleepSection
                perTrackSection
                measurementSection
                storageSection
                aboutSection
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .task { await refreshCache() }
            .sheet(isPresented: $showMeasurement) { MeasurementView() }
        }
    }

    // MARK: - ภาษา
    private var languageSection: some View {
        Section("ภาษา") {
            Picker("ภาษา", selection: $settings.language) {
                Text("ตามระบบ").tag(AppLanguage.system)
                Text(verbatim: "ไทย").tag(AppLanguage.thai)
                Text(verbatim: "English").tag(AppLanguage.english)
            }
        }
    }

    // MARK: - การเล่น
    private var playbackSection: some View {
        Section {
            Picker("ขนาด IO buffer", selection: $settings.bufferMS) {
                ForEach(AppSettings.bufferOptions, id: \.self) { Text(verbatim: "\($0) ms").tag($0) }
            }
        } header: {
            Text("การเล่น")
        } footer: {
            Text("buffer เล็ก = หน่วงน้อยลงแต่กินแบตมากขึ้น · ระบบอาจปรับค่าให้ใกล้เคียงตามอุปกรณ์เสียง")
        }
    }

    // MARK: - YouTube / ClearView
    private var webProtectionSection: some View {
        Section {
            Toggle("กรองโดเมนโฆษณา/ติดตามภายนอก", isOn: $settings.webProtectionEnabled)
            Toggle("ซ่อนกล่องและ Overlay โฆษณา YouTube", isOn: $settings.youtubeCosmeticsEnabled)
        } header: {
            Text("YouTube · ClearView Web Protection")
        } footer: {
            Text("ใช้ WKContentRuleList และ CSS สำหรับองค์ประกอบที่รู้จัก ไม่บล็อก googlevideo/media stream เพื่อไม่ให้วิดีโอเสีย และไม่สามารถรับประกันการบล็อกโฆษณาวิดีโอจาก YouTube ได้")
        }
    }

    // MARK: - Loudness normalize
    private var normalizeSection: some View {
        Section {
            Toggle("ปรับความดังเพลงให้เท่ากัน", isOn: $settings.normalizationEnabled)
            if settings.normalizationEnabled {
                Picker("ความดังเป้าหมาย", selection: $settings.normalizationTarget) {
                    ForEach(AppSettings.targetOptions, id: \.self) { Text(verbatim: "\(Int($0)) LUFS").tag($0) }
                }
                Toggle("ป้องกันเสียงแตกเมื่อเพิ่มความดัง", isOn: $settings.preventClipping)
            }
        } header: {
            Text("Loudness normalize")
        } footer: {
            Text("วัดความดังของแต่ละเพลงครั้งแรกที่เล่น (ตาม ITU-R BS.1770) แล้วจำผลไว้ — เพลงที่เงียบกว่าเป้าจะถูกเพิ่ม (สูงสุด +12 dB) เพลงที่ดังกว่าจะถูกลด")
        }
    }

    // MARK: - Loudness compensation
    private var compensationSection: some View {
        Section {
            Toggle("เสริมเบส/แหลมเมื่อฟังเบา", isOn: Binding(get: { compensation.settings.isEnabled },
                                                           set: { v in compensation.update { $0.isEnabled = v } }))
            if compensation.settings.isEnabled {
                Toggle("ประมาณจากระดับเสียงของเครื่องอัตโนมัติ",
                       isOn: Binding(get: { compensation.settings.isAuto }, set: { v in compensation.update { $0.isAuto = v } }))
                if !compensation.settings.isAuto {
                    VStack(alignment: .leading) {
                        HStack {
                            Text("ระดับที่ฟัง")
                            Spacer()
                            Text(verbatim: "\(Int(compensation.settings.manualPhon)) phon").foregroundStyle(.secondary)
                        }
                        Slider(value: Binding(get: { compensation.settings.manualPhon },
                                              set: { v in compensation.update { $0.manualPhon = v } }),
                               in: 40...85, step: 1)
                            .accessibilityLabel("ระดับที่ฟัง")
                            .accessibilityValue("\(Int(compensation.settings.manualPhon)) phon")
                    }
                } else {
                    HStack {
                        Text("ระดับที่ใช้ตอนนี้")
                        Spacer()
                        Text(verbatim: "\(Int(compensation.effectivePhon)) phon").foregroundStyle(.secondary)
                    }
                }
                VStack(alignment: .leading) {
                    HStack {
                        Text("ความแรง")
                        Spacer()
                        Text(verbatim: "\(Int(compensation.settings.strength * 100))%").foregroundStyle(.secondary)
                    }
                    Slider(value: Binding(get: { compensation.settings.strength },
                                          set: { v in compensation.update { $0.strength = v } }), in: 0...1)
                        .accessibilityLabel("ความแรง")
                }
            }
        } header: {
            Text("Loudness compensation (ISO 226)")
        } footer: {
            Text("ที่ระดับเสียงเบา หูไวต่อเบสและแหลมน้อยลง ฟังก์ชันนี้เสริมย่านนั้นตามเส้นโค้งความดังเท่ากันของ ISO 226 (อ้างอิง 80 phon) · โหมดอัตโนมัติเป็นการประมาณจากระดับเสียงเครื่อง ไม่ใช่ค่าที่วัดจริง")
        }
    }

    // MARK: - Sleep timer
    private var sleepSection: some View {
        Section("Sleep timer") {
            if sleepTimer.mode == .off {
                ForEach(SleepTimerController.minuteOptions, id: \.self) { minutes in
                    Button("\(minutes) นาที") { sleepTimer.start(minutes: minutes) }
                }
                Button("จบเพลงนี้แล้วหยุด") { sleepTimer.startEndOfTrack() }
            } else {
                if sleepTimer.mode == .countdown {
                    HStack {
                        Text("เหลือเวลา")
                        Spacer()
                        Text(TimeFormat.clock(sleepTimer.remaining)).monospacedDigit().foregroundStyle(.secondary)
                    }
                } else {
                    Text("จะหยุดเมื่อจบเพลงปัจจุบัน")
                }
                Button("ยกเลิก Sleep timer", role: .destructive) { sleepTimer.cancel() }
            }
        }
    }

    // MARK: - EQ ต่อเพลง
    private var perTrackSection: some View {
        Section {
            Toggle("จำค่า EQ ต่อเพลง", isOn: $settings.perTrackEQ)
            if settings.perTrackEQ {
                HStack {
                    Text("เพลงที่จำค่าไว้")
                    Spacer()
                    Text(verbatim: "\(perTrack.presets.count)").foregroundStyle(.secondary)
                }
                Button("ล้างค่าที่จำไว้ทั้งหมด", role: .destructive) { confirmClearPerTrack = true }
                    .confirmationDialog("ล้างค่า EQ ที่จำไว้ทุกเพลง?", isPresented: $confirmClearPerTrack) {
                        Button("ล้าง", role: .destructive) { perTrack.removeAll() }
                    }
            }
        } header: {
            Text("EQ ต่อเพลง")
        } footer: {
            Text("เมื่อเปิด: ปรับ Graphic EQ/Preamp ขณะเล่นแล้วแอพจะจำไว้ให้เพลงนั้น และใช้ค่านั้นอัตโนมัติเมื่อเล่นเพลงเดิมอีก")
        }
    }

    // MARK: - พื้นที่จัดเก็บ

    // MARK: - วัดเสียง / AutoEQ
    private var measurementSection: some View {
        Section {
            Button {
                showMeasurement = true
            } label: {
                Label("วัดห้อง / ใช้โปรไฟล์ AutoEQ", systemImage: "mic.and.signal.meter")
            }
        } header: {
            Text("วัดเสียง")
        } footer: {
            Text("เล่นสัญญาณทดสอบผสมทับเพลง (ไม่หยุดเพลง) แล้วคำนวณค่าชดเชยใส่ Parametric EQ · โหมดห้องใช้ไมค์ iPhone แบบสัมพัทธ์ · โหมดหูฟังแนะนำใช้โปรไฟล์ AutoEq")
        }
    }

    private var storageSection: some View {
        Section("พื้นที่จัดเก็บ") {
            HStack {
                Text("แคชเพลงออนไลน์")
                Spacer()
                Text(ByteCountFormatter.string(fromByteCount: cacheBytes, countStyle: .file)).foregroundStyle(.secondary)
            }
            Picker("ขนาดแคชสูงสุด", selection: $settings.cacheLimitMB) {
                ForEach(AppSettings.cacheOptionsMB, id: \.self) { Text(verbatim: "\($0) MB").tag($0) }
            }
            Button("ล้างแคช", role: .destructive) { confirmClearCache = true }
                .confirmationDialog("ล้างแคชเพลงออนไลน์ทั้งหมด?", isPresented: $confirmClearCache) {
                    Button("ล้างแคช", role: .destructive) {
                        Task {
                            await appState.downloadCache.clearAll()
                            await refreshCache()
                        }
                    }
                }
        }
    }

    private var aboutSection: some View {
        Section("เกี่ยวกับ") {
            HStack {
                Text("เวอร์ชัน")
                Spacer()
                Text(verbatim: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.4")
                    .foregroundStyle(.secondary)
            }
            Text("EQ ใช้ได้เฉพาะเสียงที่เล่นภายในแอพนี้ (iOS ไม่อนุญาตให้ปรับเสียงทั้งระบบ) · เสียงจากแท็บ YouTube ไม่ผ่าน DSP")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func refreshCache() async {
        cacheBytes = await appState.downloadCache.totalBytes()
    }
}

/// เมนู Sleep timer ที่แถบเครื่องมือของหน้า Player
struct SleepTimerMenu: View {
    @EnvironmentObject private var sleepTimer: SleepTimerController

    var body: some View {
        Menu {
            ForEach(SleepTimerController.minuteOptions, id: \.self) { minutes in
                Button("\(minutes) นาที") { sleepTimer.start(minutes: minutes) }
            }
            Button("จบเพลงนี้แล้วหยุด") { sleepTimer.startEndOfTrack() }
            if sleepTimer.mode != .off {
                Button("ยกเลิก", role: .destructive) { sleepTimer.cancel() }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: sleepTimer.mode == .off ? "moon.zzz" : "moon.zzz.fill")
                if sleepTimer.mode == .countdown {
                    Text(TimeFormat.clock(sleepTimer.remaining)).font(.caption.monospacedDigit())
                }
            }
        }
        .accessibilityLabel("Sleep timer")
        .accessibilityIdentifier("sleepTimerMenu")
    }
}
