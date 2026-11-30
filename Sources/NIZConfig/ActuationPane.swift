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
                KeyboardView(selection: selection) { pos in
                    style(for: pos)
                } onTap: { pos, flags in
                    if flags.contains(.command) || flags.contains(.shift) {
                        if selection.contains(pos) { selection.remove(pos) } else { selection.insert(pos) }
                    } else {
                        selection = [pos]
                    }
                }
                Text("Each key shows its press point in 28ths of its travel. Click a key, or ⌘-click several, to watch them. The press point and release limit only act in rapid-trigger mode (Fn + F8 cycles high → low → rapid trigger).")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .frame(minWidth: 640, maxWidth: .infinity, maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 14) {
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
                                      setting: model.actuation.flatMap { pos <= $0.count ? $0[pos - 1] : nil })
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

    private func style(for pos: Int) -> KeyCapStyle {
        let name = board.keyCodes.label(board.defaultCode(forPosition: pos))
        var s = KeyCapStyle(title: name)
        if let a = model.actuation, pos <= a.count {
            s.subtitle = "\(a[pos - 1].press)"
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
                        marker(at: s.press, in: w, color: .green)
                        marker(at: s.release, in: w, color: .orange)
                    }
                }
            }
            .frame(height: 12)
            if let s = setting {
                HStack(spacing: 12) {
                    Label("press \(s.press)", systemImage: "arrowtriangle.down.fill").foregroundStyle(.green)
                    Label("release \(s.release)", systemImage: "arrowtriangle.up.fill").foregroundStyle(.orange)
                    Text("sensitivity \(s.sensitivity)").foregroundStyle(.secondary)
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
