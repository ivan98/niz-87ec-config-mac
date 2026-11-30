import NIZKit
import SwiftUI

/// Per-key actuation and live key travel.
struct ActuationPane: View {
    @Bindable var model: AppModel
    @Environment(\.keyboardModel) private var board
    @State private var selection: Set<Int> = [33]

    /// Live travel reads one key per command, so it is limited to a few keys.
    private let liveLimit = 8

    var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 12) {
                if board.fixedTriggerPoints != nil {
                    TriggerModeBanner(model: model)
                }
                KeyboardView(selection: selection) { pos in
                    style(for: pos)
                } onTap: { pos, flags in
                    if flags.contains(.command) || flags.contains(.shift) {
                        if selection.contains(pos) { selection.remove(pos) } else { selection.insert(pos) }
                    } else {
                        selection = [pos]
                    }
                }
                Text(legend)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .frame(minWidth: 640, maxWidth: .infinity, maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 14) {
                if model.actuation != nil, let limits = model.actuationLimits, !selection.isEmpty {
                    editor(limits)
                }
                checks
                Toggle("Live key travel", isOn: Binding {
                    model.liveTravelOn
                } set: { on in
                    if on {
                        model.startLiveTravel { [selection = $selection, liveLimit] in Array(selection.wrappedValue.sorted().prefix(liveLimit)) }
                    } else {
                        model.stopLiveTravel()
                    }
                })
                .toggleStyle(.switch)
                .disabled(!model.isConnected || !board.supportsKeyTravel)
                if selection.count > liveLimit {
                    Text("Live travel shows the first \(liveLimit) selected keys.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(selection.sorted(), id: \.self) { pos in
                            TravelRow(name: board.keyCodes.name(board.defaultCode(forPosition: pos)),
                                      position: pos,
                                      travel: model.travel[pos],
                                      setting: model.actuation.flatMap { pos <= $0.count ? $0[pos - 1] : nil },
                                      mode: model.triggerMode)
                        }
                    }
                }
                Spacer()
            }
            .padding()
            .frame(minWidth: 300, idealWidth: 340, maxWidth: 420, maxHeight: .infinity)
        }
        .onDisappear { model.stopLiveTravel() }
    }

    // MARK: - Editing

    private func editor(_ limits: ActuationLimits) -> some View {
        let keys = selection.sorted()
        let first = model.actuation.map { $0[keys[0] - 1] }
        let mixed = Set(keys.compactMap { model.actuation?[$0 - 1] }).count > 1
        let inactive: String? = {
            switch model.triggerMode {
            case .low(let p)?: return "Not in use now: the keyboard is in low trigger, where every key fires at \(p)/28. These values apply after Fn + F8 switches to rapid trigger."
            case .highOrRapid(let p)?: return "In use only in rapid trigger. In high trigger every key fires at \(p)/28 instead."
            default: return nil
            }
        }()
        let target = keys.count == 1 ? "\(model.keyName(keys[0])) (key \(keys[0]))" : "\(keys.count) keys"
        return GroupBox("Rapid-trigger settings: \(target)") {
            VStack(alignment: .leading, spacing: 10) {
                if let inactive {
                    Label(inactive, systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                row("Press point", value: first?.press, range: limits.press,
                    detail: { "\($0)/28 of travel, ≈\(mm($0)) mm" }) { v in model.setActuation(selection) { $0.press = v } }
                row("Release limit", value: first?.release, range: limits.release,
                    detail: { "\($0)/28 of travel, ≈\(mm($0)) mm" }) { v in model.setActuation(selection) { $0.release = v } }
                row("Sensitivity", value: first?.sensitivity, range: limits.sensitivity,
                    detail: { "level \($0), ≈\(mm($0 + 1)) mm to re-trigger" }) { v in model.setActuation(selection) { $0.sensitivity = v } }
                if mixed {
                    Text("The selected keys have different settings; a change sets it on all of them.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("The mm values use the vendor tool's 0.1 mm scale and are approximate.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .opacity(isLow ? 0.6 : 1)
            .padding(4)
        }
    }

    private func row(_ title: String, value: UInt8?, range: ClosedRange<UInt8>,
                     detail: @escaping (UInt8) -> String, set: @escaping (UInt8) -> Void) -> some View {
        let v = value ?? range.lowerBound
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).frame(width: 96, alignment: .leading)
                Slider(value: Binding(get: { Double(v) }, set: { set(UInt8($0.rounded())) }),
                       in: Double(range.lowerBound)...Double(range.upperBound), step: 1)
                Stepper("", value: Binding(get: { Int(v) }, set: { set(UInt8($0)) }),
                        in: Int(range.lowerBound)...Int(range.upperBound))
                    .labelsHidden()
                Text("\(v)").monospacedDigit().frame(width: 24, alignment: .trailing)
            }
            Text(detail(v)).font(.caption).foregroundStyle(.secondary).padding(.leading, 100)
        }
    }

    private var isLow: Bool {
        if case .low? = model.triggerMode { return true }
        return false
    }

    private var legend: String {
        let base = "Orange keys are not yet written. Click a key, or ⌘-click several, to edit and watch them."
        switch model.triggerMode {
        case .low(let p)?:
            return "Each key shows where it fires now: \(p)/28 of its travel in low trigger. " + base
        case .highOrRapid(let p)?:
            return "Each key shows \(p) / its own press point: where it fires in high trigger / in rapid trigger, in 28ths of its travel. " + base
        default:
            return "Each key shows its rapid-trigger press point in 28ths of its travel. " + base
        }
    }

    private func mm(_ v: UInt8) -> String { String(format: "%.1f", Double(v) / 10) }

    @ViewBuilder private var checks: some View {
        let problems = model.actuationProblems
        let warnings = model.actuationWarnings
        if !problems.isEmpty || !warnings.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(problems.prefix(4)), id: \.self) {
                    Label($0, systemImage: "xmark.octagon.fill").foregroundStyle(.red)
                }
                if problems.count > 4 { Text("…and \(problems.count - 4) more. Fix these before writing.").foregroundStyle(.red) }
                ForEach(Array(warnings.prefix(4)), id: \.self) {
                    Label($0, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
            }
            .font(.caption)
        }
    }

    private func style(for pos: Int) -> KeyCapStyle {
        let name = board.keyCodes.label(board.defaultCode(forPosition: pos))
        var s = KeyCapStyle(title: name)
        if let a = model.actuation, pos <= a.count {
            switch model.triggerMode {
            case .low(let p)?: s.subtitle = "\(p)"
            case .highOrRapid(let p)?: s.subtitle = "\(p) / \(a[pos - 1].press)"
            default: s.subtitle = "\(a[pos - 1].press)"
            }
            if let d = model.deviceActuation, pos <= d.count, d[pos - 1] != a[pos - 1] {
                s.fill = Color.orange.opacity(0.35)   // not yet written
            }
        }
        if let t = model.travel[pos], t > 0 {
            s.fill = Color.accentColor.opacity(0.15 + 0.6 * Double(t) / 28)
        }
        return s
    }
}

/// Depth bar for one key: live travel, with the press point and release limit marked.
private struct TravelRow: View {
    var name: String
    var position: Int
    var travel: Int?
    var setting: ActuationSetting?
    var mode: TriggerModeGuess?

    /// The fixed point every key fires at in the current mode, if it is a fixed mode.
    private var fixedPoint: (value: Int, label: String)? {
        switch mode {
        case .low(let p)?: return (p, "fires at \(p) (low)")
        case .highOrRapid(let p)?: return (p, "high: \(p)")
        default: return nil
        }
    }

    private var rapidDimmed: Bool {
        if case .low? = mode { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(name).fontWeight(.semibold)
                Text("#\(position)").foregroundStyle(.secondary)
                Spacer()
                Text(travel.map { "\($0)/28" } ?? "—").monospacedDigit()
            }
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.08))
                    Capsule().fill(Color.accentColor)
                        .frame(width: w * CGFloat(min(travel ?? 0, 28)) / 28)
                    if let s = setting {
                        marker(at: s.press, in: w, color: .green).opacity(rapidDimmed ? 0.3 : 1)
                        marker(at: s.release, in: w, color: .orange).opacity(rapidDimmed ? 0.3 : 1)
                    }
                    if let f = fixedPoint {
                        marker(at: UInt8(f.value), in: w, color: .blue)
                    }
                }
            }
            .frame(height: 12)
            if let s = setting {
                if let f = fixedPoint {
                    Label(f.label, systemImage: "arrowtriangle.down.fill").foregroundStyle(.blue)
                        .font(.caption)
                }
                HStack(spacing: 12) {
                    Group {
                        Label("RT press \(s.press)", systemImage: "arrowtriangle.down.fill").foregroundStyle(.green)
                        Label("RT release \(s.release)", systemImage: "arrowtriangle.up.fill").foregroundStyle(.orange)
                        Text("RT sensitivity \(s.sensitivity)").foregroundStyle(.secondary)
                    }
                    .opacity(rapidDimmed ? 0.45 : 1)
                }
                .font(.caption)
                .labelStyle(.titleAndIcon)
            }
        }
    }

    private func marker(at v: UInt8, in w: CGFloat, color: Color) -> some View {
        Rectangle().fill(color).frame(width: 2, height: 16)
            .offset(x: w * CGFloat(min(v, 28)) / 28 - 1)
    }
}
