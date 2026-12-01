import NIZKit
import SwiftUI

/// A tab in the layer picker: a read-only firmware layer or an editable keymap layer.
private enum LayerTab: Hashable {
    case fixed(Int)
    case editable(Int)
}

struct KeymapPane: View {
    @Bindable var model: AppModel
    @State private var tab = LayerTab.editable(0)
    @State private var selected: Int? = 1
    @Environment(\.keyboardModel) private var board

    var body: some View {
        HSplitView {
            KeyboardStage(model: model) {
                    Picker("Layer", selection: $tab) {
                        ForEach(Array(board.fixedLayers.enumerated()), id: \.offset) { i, fixed in
                            Text(fixed.name).tag(LayerTab.fixed(i))
                        }
                        ForEach(Array(board.layerNames.enumerated()), id: \.offset) { i, name in
                            Text(name).tag(LayerTab.editable(i))
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .onChange(of: board.id) { _, _ in tab = .editable(0) }
                    .frame(maxWidth: max(240, CGFloat(board.fixedLayers.count + board.layerNames.count) * 72))
            } keyboard: {
                switch tab {
                case .fixed(let i) where board.fixedLayers.indices.contains(i):
                    let fixed = board.fixedLayers[i]
                    KeyboardView(selection: selected.map { [$0] } ?? []) { pos in
                        fixedStyle(fixed, pos)
                    } onTap: { pos, _ in
                        selected = pos
                    }
                default:
                    let layer = editableLayer
                    KeyboardView(selection: selected.map { [$0] } ?? []) { pos in
                        style(for: pos, layer: layer)
                    } onTap: { pos, _ in
                        selected = pos
                    }
                }
            } footer: {
                switch tab {
                case .fixed(let i) where board.fixedLayers.indices.contains(i):
                    let fixed = board.fixedLayers[i]
                    Group {
                        switch fixed.role {
                        case .base: Text("\(fixed.name) is read-only. Click a key to see what it sends.")
                        case .fn, .fn2: Text("\(fixed.name): what each key does on M0 while Fn is held. Read-only; empty keys do nothing.")
                        }
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    if let note = board.fixedLayersNote {
                        Label(note, systemImage: "lock")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                default:
                    let layer = editableLayer
                    HStack(alignment: .firstTextBaseline) {
                        Group {
                            switch board.layerRole(layer) {
                            case .base: Text("Click a key to change what it sends. Highlighted keys differ from the factory layout.")
                            case .fn: Text("Fn layer: what each key does while Fn is held. Empty keys do nothing.")
                            case .fn2: Text("Fn2 layer: what each key does while Fn2 is held. Empty keys do nothing.")
                            }
                        }
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        Spacer()
                        Legend().fixedSize()
                    }
                    Label(board.keymapNote, systemImage: "info.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Group {
                if let pos = selected {
                    switch tab {
                    case .fixed(let i) where board.fixedLayers.indices.contains(i):
                        FixedKeyView(layer: board.fixedLayers[i], position: pos)
                    default:
                        KeyEditor(action: binding(layer: editableLayer, position: pos), position: pos, layer: editableLayer)
                            .id("\(editableLayer)-\(pos)")
                    }
                } else {
                    ContentUnavailableView("No key selected", systemImage: "keyboard")
                }
            }
            .inspectorColumn()
        }
    }

    /// The editable layer shown, or 0 while a fixed layer is selected.
    private var editableLayer: Int {
        if case .editable(let i) = tab { return i }
        return 0
    }

    private func fixedStyle(_ fixed: KeyboardModel.FixedLayer, _ pos: Int) -> KeyCapStyle {
        guard fixed.codes.indices.contains(pos - 1) else { return KeyCapStyle(title: "", dimmed: true) }
        let code = fixed.codes[pos - 1]
        let physical = board.keyCodes.label(board.defaultCode(forPosition: pos))
        guard code != 0 else { return KeyCapStyle(title: physical, dimmed: true) }
        var s = KeyCapStyle(title: board.keyCodes.label(code))
        if s.title != physical { s.subtitle = physical }
        return s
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

    private func style(for pos: Int, layer: Int) -> KeyCapStyle {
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

/// What one key does on a fixed (firmware) layer. Nothing here can be edited.
private struct FixedKeyView: View {
    let layer: KeyboardModel.FixedLayer
    let position: Int
    @Environment(\.keyboardModel) private var board

    var body: some View {
        Form {
            Section {
                LabeledContent("Physical key", value: board.keyCodes.name(board.defaultCode(forPosition: position)))
                LabeledContent("Position", value: "\(position)")
                let code = layer.codes.indices.contains(position - 1) ? layer.codes[position - 1] : 0
                LabeledContent("Sends", value: code == 0 ? "Nothing" : board.keyCodes.name(code))
            } header: {
                Text("\(layer.name) (read-only)")
            } footer: {
                Text("This layer is built into the firmware and cannot be changed.")
            }
        }
        .formStyle(.grouped)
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
