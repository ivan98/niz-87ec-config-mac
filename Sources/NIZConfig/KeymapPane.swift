import NIZKit
import SwiftUI

struct KeymapPane: View {
    @Bindable var model: AppModel
    @State private var layer = 0
    @State private var selected: Int? = 1
    @Environment(\.keyboardModel) private var board

    var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Picker("Layer", selection: $layer) {
                        ForEach(Array(board.layerNames.enumerated()), id: \.offset) { i, name in
                            Text(name).tag(i)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .onChange(of: board.id) { _, _ in layer = 0 }
                    .frame(width: max(240, CGFloat(board.layerNames.count) * 64))
                    Spacer()
                    Legend()
                }
                KeyboardView(selection: selected.map { [$0] } ?? []) { pos in
                    style(for: pos)
                } onTap: { pos, _ in
                    selected = pos
                }
                Group {
                    switch board.layerRole(layer) {
                    case .base: Text("Click a key to change what it sends. Highlighted keys differ from the factory layout.")
                    case .fn: Text("Fn layer: what each key does while Fn is held. Empty keys do nothing.")
                    case .fn2: Text("Fn2 layer: what each key does while Fn2 is held. Empty keys do nothing.")
                    }
                }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Label(board.keymapNote, systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .frame(minWidth: 640, maxWidth: .infinity, maxHeight: .infinity)

            Group {
                if let pos = selected {
                    KeyEditor(action: binding(layer: layer, position: pos), position: pos, layer: layer)
                        .id("\(layer)-\(pos)")
                } else {
                    ContentUnavailableView("No key selected", systemImage: "keyboard")
                }
            }
            .frame(minWidth: 300, idealWidth: 340, maxWidth: 420, maxHeight: .infinity)
        }
    }

    private func inRange(_ map: Keymap, _ layer: Int, _ pos: Int) -> Bool {
        layer < map.layers.count && pos >= 1 && pos <= map.layers[layer].count
    }

    private func binding(layer: Int, position: Int) -> Binding<KeyAction> {
        Binding(
            get: { inRange(model.keymap, layer, position) ? model.keymap.layers[layer][position - 1] : .none },
            set: { if inRange(model.keymap, layer, position) { model.keymap.layers[layer][position - 1] = $0 } }
        )
    }

    private func style(for pos: Int) -> KeyCapStyle {
        // The keymap and the drawn board can differ for a moment when another board connects.
        guard inRange(model.keymap, layer, pos) else { return KeyCapStyle(title: "", dimmed: true) }
        let action = model.keymap.layers[layer][pos - 1]
        let physical = board.keyCodes.label(board.defaultCode(forPosition: pos))
        let factoryMap = board.factoryKeymap
        let factory = inRange(factoryMap, layer, pos) ? factoryMap.layers[layer][pos - 1] : .none
        let changedFromDevice = model.deviceKeymap.map { inRange($0, layer, pos) && $0.layers[layer][pos - 1] != action } ?? false
        var s = KeyCapStyle(title: action.shortLabel(board.keyCodes) ?? physical)
        if action == .none {
            s.title = physical
            s.dimmed = true
        } else if s.title != physical {
            s.subtitle = physical
        }
        s.highlighted = action != factory
        if changedFromDevice {
            s.fill = Color.orange.opacity(0.35)
        }
        return s
    }
}

private struct Legend: View {
    var body: some View {
        HStack(spacing: 12) {
            swatch(Color.accentColor.opacity(0.22), "Custom")
            swatch(Color.orange.opacity(0.35), "Not yet written")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func swatch(_ c: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 3).fill(c).frame(width: 14, height: 10)
            Text(text)
        }
    }
}

extension KeyAction {
    func shortLabel(_ names: KeyCodeTable) -> String? {
        switch self {
        case .none: return nil
        case .keys(let codes): return codes.map(names.label).joined(separator: "+")
        case .repeating(_, let codes): return "⟳" + codes.map(names.label).joined(separator: "+")
        case .macro: return "Macro"
        }
    }
}
