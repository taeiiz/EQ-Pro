import SwiftUI

/// แท็บ EQ: สลับ Graphic / Parametric
struct EQContainerView: View {
    private enum Mode: String, CaseIterable, Identifiable {
        case graphic = "Graphic"
        case parametric = "Parametric"
        var id: String { rawValue }
    }

    @State private var mode: Mode = .graphic

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("โหมด EQ", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding([.horizontal, .top])

                switch mode {
                case .graphic: GraphicEQView()
                case .parametric: ParametricEQView()
                }
            }
            .navigationTitle("EQ")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
