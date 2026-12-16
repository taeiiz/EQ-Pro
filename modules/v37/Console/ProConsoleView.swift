import SwiftUI

/// หน้า Pro Console: แผงควบคุมเสียงแบบ Rack ต่อกับ DSP จริงของแอป
/// (Graphic EQ L/R · Parametric · Dynamics · FX · Crossover · Spatial · RTA/VU · QR สูตรเสียง)
struct ProConsoleView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var eq: GraphicEQNode
    @EnvironmentObject private var analyzer: AnalyzerNode

    @StateObject private var style = ConsoleStyle()
    @StateObject private var recipes = ConsoleRecipeStore()
    @State private var tab: ConsoleTab = .eqRack

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(colors: [style.skin.backgroundTop, style.skin.backgroundBottom],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                if tab == .param {
                    VStack(spacing: 8) {
                        chrome
                            .padding(.horizontal, 10)
                            .padding(.top, 6)
                        ParametricEQView()
                    }
                } else {
                    ScrollView {
                        VStack(spacing: 12) {
                            chrome
                            content
                        }
                        .padding(10)
                        .frame(maxWidth: 820)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .onAppear { analyzer.setViewing(true) }
            .onDisappear { analyzer.setViewing(false) }
        }
        .environmentObject(style)
        .environmentObject(recipes)
        .preferredColorScheme(.dark)
    }

    // MARK: - Chrome (หัว + ปุ่มลัด + แถบแท็บ)

    private var chrome: some View {
        VStack(spacing: 10) {
            header
            pills
            tabStrip
        }
    }

    private var statusText: String {
        let name = eq.activePresetName ?? "Custom"
        return "\(name) · EQ \(eq.bandCount) \(style.linkLR ? "L+R" : "L/R")"
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            EQBrandMark(size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text("EQAPP SOUND CONSOLE")
                    .font(.system(size: 9, weight: .heavy, design: .rounded))
                    .tracking(1.2)
                    .foregroundStyle(.white.opacity(0.55))
                Text("EQ Pro")
                    .font(.system(size: 24, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text("สถานะ")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                Text(statusText)
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(style.skin.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.red.opacity(0.6), lineWidth: 1))
        }
        .padding(10)
        .background(style.skin.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(style.skin.stroke, lineWidth: 1))
    }

    private var pills: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ConsolePill(title: "LINK L/R", dot: style.linkLR ? .green : .gray) {
                    setLink(!style.linkLR)
                }
                Menu {
                    Picker("LED", selection: $style.led) {
                        ForEach(ConsoleLED.allCases) { Text($0.title).tag($0) }
                    }
                } label: {
                    ConsolePillLabel(title: "LED: \(style.led.title)", dot: .green)
                }
                Menu {
                    Picker("ไฟ", selection: $style.light) {
                        ForEach(ConsoleLight.allCases) { Text($0.title).tag($0) }
                    }
                } label: {
                    ConsolePillLabel(title: "ไฟ: \(style.light.title)", dot: .yellow)
                }
                Menu {
                    Picker("สกิน", selection: $style.skin) {
                        ForEach(ConsoleSkin.allCases) { Text($0.title).tag($0) }
                    }
                } label: {
                    ConsolePillLabel(title: "สกิน: \(style.skin.title)", dot: style.skin.accent)
                }
            }
        }
    }

    private var tabStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ConsoleTab.allCases) { item in
                        Button {
                            tab = item
                        } label: {
                            Text(item.title)
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(tab == item ? Color.white : Color.white.opacity(0.7))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(tab == item ? Color.red.opacity(0.18) : Color.black.opacity(0.25),
                                            in: RoundedRectangle(cornerRadius: 9))
                                .overlay(RoundedRectangle(cornerRadius: 9)
                                    .stroke(tab == item ? Color.red.opacity(0.9) : style.skin.stroke, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .id(item.id)
                    }
                }
            }
            .onChange(of: tab) { newValue in
                withAnimation { proxy.scrollTo(newValue.id, anchor: .center) }
            }
        }
    }

    /// เปิด LINK: คัดลอกค่า L ไป R เพื่อให้สองช่องตรงกันก่อนปรับพร้อมกัน
    private func setLink(_ on: Bool) {
        style.linkLR = on
        guard on else { return }
        for i in 0..<eq.bandCount {
            eq.setGain(band: i, db: eq.gainsA[i], bank: .b)
            eq.setBandMuted(i, muted: eq.mutedA[i], bank: .b)
        }
    }

    // MARK: - เนื้อหาแต่ละแท็บ

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .eqRack: ConsoleEQRackSection()
        case .param: EmptyView()
        case .dynamics: ConsoleDynamicsSection()
        case .fxRack: ConsoleFXSection()
        case .xover: ConsoleCrossoverSection()
        case .spatial: ConsoleSpatialSection(matrix: appState.engine.channelMatrix)
        case .signal: ConsoleSignalSection()
        case .rta: ConsoleRTASection()
        case .cabinet: ConsoleCabinetSection()
        case .presets: ConsolePresetsSection(matrix: appState.engine.channelMatrix)
        case .share: ConsoleShareSection(matrix: appState.engine.channelMatrix)
        case .receive: ConsoleReceiveSection(matrix: appState.engine.channelMatrix)
        case .help: ConsoleHelpSection()
        }
    }
}
