import NIZKit
import SwiftUI

/// Sensor calibration: the stored tables as heatmaps, and the release and press captures.
struct CalibrationPane: View {
    @Bindable var model: AppModel
    @Environment(\.keyboardModel) private var board
    @State private var table = CalTable.press
    @State private var selected: Int? = 33
    @State private var confirmRelease = false
    @State private var pressSheet = false

    enum CalTable: String, CaseIterable, Identifiable {
        case press = "Press calibration", baseline = "Released baseline", thresholds = "Fixed thresholds"
        var id: String { rawValue }
    }

    var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Table", selection: $table) {
                    ForEach(CalTable.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 480)
                if table == .thresholds && board.fixedTriggerPoints != nil {
                    TriggerModeBanner(model: model)
                }
                KeyboardView(selection: selected.map { [$0] } ?? []) { pos in
                    style(for: pos)
                } onTap: { pos, _ in
                    selected = pos
                }
                Text(explanation)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .frame(minWidth: 640, maxWidth: .infinity, maxHeight: .infinity)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let pos = selected, let c = model.calibration {
                        keyDetails(pos, c)
                    }
                    if let capture = model.lastCapture {
                        lastCaptureSummary(capture)
                    }
                    GroupBox("Release calibration") {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Measures every key's resting level. All keys must be fully released.")
                                .font(.callout)
                            Button("Run release calibration…") { confirmRelease = true }
                                .disabled(!model.isConnected || model.busy != nil)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(4)
                    }
                    GroupBox("Press calibration") {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Measures how deep the keys you hold go, so a full press reads 28/28. Only keys pressed deep enough change.")
                                .font(.callout)
                            Button("Run press calibration…") { pressSheet = true }
                                .disabled(!model.isConnected || model.busy != nil)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(4)
                    }
                    Label("The factory calibration cannot be written back. Both captures replace it with a new measurement.",
                          systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                .padding()
            }
            .frame(minWidth: 300, idealWidth: 340, maxWidth: 420, maxHeight: .infinity)
        }
        .confirmationDialog("Run a release calibration?", isPresented: $confirmRelease) {
            Button("Calibrate") {
                // Keys are switched off first; the second before measuring lets the user let go.
                model.runCalibration(.released, holdTime: 1, releaseTime: 0)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Take your hands off the keyboard: every key must be fully released. The keys stop responding for about 1.5 seconds while the keyboard measures.")
        }
        .sheet(isPresented: $pressSheet) {
            PressCalibrationSheet(model: model)
        }
    }

    private var explanation: String {
        switch table {
        case .press:
            return "Each key's calibrated full-press depth (raw sensor units; — = not calibrated). Live travel is depth × 28 ÷ this value, so a key with a high value tops out below 28. Orange: changed by the last capture."
        case .baseline:
            return "Each key's resting level. The keyboard re-measures it slightly at every power-up. Orange: changed by the last capture."
        case .thresholds:
            return "The fixed-trigger point per key: press calibration × the mode's point ÷ 28 (high 8, low 18). Read-only; the keyboard rebuilds it when the mode or a calibration changes."
        }
    }

    private func values(_ c: CalibrationTables) -> [UInt8] {
        switch table {
        case .press: return c.press
        case .baseline: return c.baseline
        case .thresholds: return c.thresholds
        }
    }

    private func style(for pos: Int) -> KeyCapStyle {
        var s = KeyCapStyle(title: board.keyCodes.label(board.defaultCode(forPosition: pos)))
        guard let c = model.calibration, pos <= c.press.count else { return s }
        let v = values(c)[pos - 1]
        s.subtitle = v == 0xFF ? "—" : "\(v)"
        if let p = model.previousCalibration, pos <= p.press.count, values(p)[pos - 1] != v {
            s.fill = Color.orange.opacity(0.6)
        } else if v != 0xFF {
            let all = values(c).filter { $0 != 0xFF }
            if let lo = all.min(), let hi = all.max(), hi > lo {
                s.fill = Color.accentColor.opacity(0.08 + 0.4 * Double(v - lo) / Double(hi - lo))
            }
        }
        return s
    }

    private func lastCaptureSummary(_ capture: CalibrationCapture) -> some View {
        let changes = model.lastCaptureChanges
        return GroupBox(capture == .released ? "Last release calibration" : "Last press calibration") {
            VStack(alignment: .leading, spacing: 4) {
                if changes.isEmpty {
                    Text("No stored value changed.").foregroundStyle(.secondary)
                } else {
                    ForEach(Array(changes.prefix(12).enumerated()), id: \.offset) { _, c in
                        Text("\(model.keyName(c.pos)) \(c.table): \(c.old) → \(c.new)").monospacedDigit()
                    }
                    if changes.count > 12 { Text("…and \(changes.count - 12) more").foregroundStyle(.secondary) }
                    Text("Changed keys are orange in the \(capture == .released ? "Released baseline" : "Press calibration") table.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(4)
        }
    }

    private func keyDetails(_ pos: Int, _ c: CalibrationTables) -> some View {
        let name = board.keyCodes.name(board.defaultCode(forPosition: pos))
        func row(_ title: String, _ v: UInt8, _ old: UInt8?) -> some View {
            HStack {
                Text(title).foregroundStyle(.secondary)
                Spacer()
                if let old, old != v { Text("\(old) →").foregroundStyle(.orange) }
                Text(v == 0xFF ? "—" : "\(v)").monospacedDigit()
            }
        }
        let p = model.previousCalibration
        return GroupBox("\(name) (key \(pos))") {
            VStack(spacing: 6) {
                row("Press calibration", c.press[pos - 1], p?.press[pos - 1])
                row("Released baseline", c.baseline[pos - 1], p?.baseline[pos - 1])
                row("Fixed threshold", c.thresholds[pos - 1], p?.thresholds[pos - 1])
                if let max = model.travelMax[pos] {
                    row("Deepest live travel seen", UInt8(max), nil)
                }
            }
            .padding(4)
        }
    }
}

/// Guides a press calibration. The keys are switched off before the user is told to press,
/// so held keys never reach the computer, and switched back on only after they are released.
private struct PressCalibrationSheet: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var started = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Press calibration").font(.title2.bold())
            VStack(alignment: .leading, spacing: 8) {
                Label("Choose the key or keys to calibrate, but do not press them yet.", systemImage: "1.circle")
                Label("Click Start. The keyboard's keys are switched off first.", systemImage: "2.circle")
                Label("When asked, press those keys **all the way down** and hold them.", systemImage: "3.circle")
                Label("Let go when asked. The keys are switched back on after that.", systemImage: "4.circle")
            }
            Label("A half press stores a lower value and makes the key read deeper than it is. Press firmly to the bottom. Keys you do not press keep their calibration.",
                  systemImage: "exclamationmark.triangle")
                .font(.callout)
                .foregroundStyle(.orange)
            HStack {
                Text(status).font(.headline).foregroundStyle(statusColor)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .disabled(started)
                Button("Start") {
                    started = true
                    model.runCalibration(.pressed, holdTime: 4, releaseTime: 2)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(started)
            }
        }
        .padding(24)
        .frame(width: 500)
        .onChange(of: model.busy) { _, busy in
            if started && busy == nil { dismiss() }
        }
    }

    private var status: String {
        guard started else { return "" }
        switch model.calibrationPhase {
        case nil: return "Switching the keys off…"
        case .keysOff: return "Press and hold the keys now."
        case .measuring: return "Measuring… keep holding."
        case .measured: return "Done. Let go of the keys now."
        case .keysOn: return "Keys are back on. Reading the result…"
        }
    }

    private var statusColor: Color {
        model.calibrationPhase == .measured ? .green : .primary
    }
}
