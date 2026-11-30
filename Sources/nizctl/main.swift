import Foundation
import NIZKit

let usage = """
usage: nizctl <command>

  info                     show the connected keyboard and firmware version
  keys [layer]             print the key table (all layers, or one 1-based layer)
  counters                 print keystroke counters, most-used first
  lights                   print per-key backlight colours
  backup <file.json>       save keymap + lighting (if the model has it) to a JSON profile
  restore <file.json>      write a JSON profile's keymap and lighting
  restore-keys <file.json> write only the keymap
  restore-lights <file.json> write only the lighting

Keymaps are written to the keyboard's programmable layers. X87EC: the programmable
bank (Fn + Pause switches to it); reads show whichever bank is active. L84: M1-M3
(Fn + Del cycles M0 -> M1 -> M2 -> M3); all nine tables are written.
"""

struct Profile: Codable {
    var firmware: String?
    var keymap: Keymap
    var lighting: [RGB]?
}

func describe(_ action: KeyAction, _ names: KeyCodeTable) -> String {
    switch action {
    case .none: return "—"
    case .keys(let k): return k.map(names.name).joined(separator: " + ")
    case .repeating(let i, let k): return "repeat \(k.map(names.name).joined(separator: " + ")) every \(i) ms"
    case .macro(let m): return "macro[\(m.mode.rawValue) x\(m.cycles)] " + m.steps.map { names.label($0.code) }.joined(separator: " ")
    }
}

func label(_ pos: Int, _ model: KeyboardModel) -> String {
    model.keyCodes.label(model.defaultCode(forPosition: pos))
}

func run() throws {
    var args = Array(CommandLine.arguments.dropFirst())
    guard let cmd = args.first else { print(usage); return }
    args.removeFirst()

    let kb = try NIZKeyboard()
    switch cmd {
    case "info":
        let i = kb.info
        print(String(format: "%@  VID %04X PID %04X  serial %@", i.product, i.vendorID, i.productID, i.serial))
        print("firmware:", try kb.firmwareVersion())
    case "keys":
        let map = try kb.readKeymap()
        let only = args.first.flatMap(Int.init)
        for (li, layer) in map.layers.enumerated() where only == nil || only == li + 1 {
            print("== layer \(li + 1)")
            for (ki, action) in layer.enumerated() where action != .none {
                print(String(format: "%3d %-6@ %@", ki + 1, label(ki + 1, kb.model), describe(action, kb.model.keyCodes)))
            }
        }
    case "counters":
        let counts = try kb.readCounters()
        let total = counts.reduce(0) { $0 + UInt64($1) }
        print("total keystrokes:", total)
        for (i, c) in counts.enumerated().sorted(by: { $0.element > $1.element }) {
            print(String(format: "%3d %-6@ %10u", i + 1, label(i + 1, kb.model), c))
        }
    case "lights":
        for (i, c) in try kb.readLighting().enumerated() {
            print(String(format: "%3d %-6@ #%02X%02X%02X", i + 1, label(i + 1, kb.model), c.r, c.g, c.b))
        }
    case "backup":
        guard let path = args.first else { print(usage); return }
        let profile = Profile(firmware: try kb.firmwareVersion(), keymap: try kb.readKeymap(),
                              lighting: kb.model.supportsLighting ? try kb.readLighting() : nil)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(profile).write(to: URL(fileURLWithPath: path))
        print("saved \(profile.keymap.layers.count) layers to \(path)")
    case "restore", "restore-keys", "restore-lights":
        guard let path = args.first else { print(usage); return }
        let profile = try JSONDecoder().decode(Profile.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
        if cmd != "restore-lights" {
            for w in kb.model.safetyWarnings(for: profile.keymap) { print("warning:", w) }
            try kb.writeKeymap(profile.keymap)
            print("wrote keymap (\(kb.model.firmwareLayerCount) layers)")
        }
        if cmd != "restore-keys", let lighting = profile.lighting {
            try kb.writeLighting(lighting)
            print("wrote lighting")
        }
    default:
        print(usage)
    }
}

do {
    try run()
} catch {
    FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
    exit(1)
}
