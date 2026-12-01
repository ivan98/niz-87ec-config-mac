import Foundation

/// Everything that differs between NIZ boards that speak this protocol: USB IDs, key and
/// layer counts, physical layout, factory keymap, and how a keymap is written.
///
/// Generic code (``NIZKeyboard``, the app, `nizctl`) takes these values from the model of
/// the connected keyboard instead of hard-coding one board. Each supported board is a
/// static instance in `Models/`; add new boards to ``all``.
public struct KeyboardModel: Identifiable, Sendable {
    /// One key cap. `position` is the 1-based index the firmware uses in key records,
    /// lighting and counters; geometry is in key units (1u = one alpha key).
    public struct Key: Identifiable, Hashable, Sendable {
        public let position: Int
        public let x: Double
        public let y: Double
        public let width: Double
        public var id: Int { position }

        public init(position: Int, x: Double, y: Double, width: Double) {
            self.position = position
            self.x = x
            self.y = y
            self.width = width
        }
    }

    /// How a keymap is prepared before it is written.
    public enum WritePolicy: Sendable {
        /// Pad to ``KeyboardModel/firmwareLayerCount`` layers by repeating the base/Fn pair,
        /// as the X87EC factory layout does.
        case mirrorBaseAndFn
        /// Write exactly ``KeyboardModel/firmwareLayerCount`` layers as given.
        case asIs
    }

    /// Checks run on a keymap before it is written.
    public enum SafetyCheck: Sendable {
        /// Some key must be `fnCode` on both the base and the Fn layer.
        case fnReachable(fnCode: UInt8)
        /// The Fn layer must contain `code` (the key that switches back to the factory layout).
        case fnLayerContains(code: UInt8, message: String)
        /// Some key must be `fnCode` on both layer `base` and layer `fn` (0-based).
        case fnReachableIn(base: Int, fn: Int, fnCode: UInt8, message: String)
        /// Layer `layer` (0-based) must contain `code`.
        case layerContains(layer: Int, code: UInt8, message: String)
    }

    /// A layer the firmware keeps in flash, which the tool shows but cannot change (the L84's
    /// Office layer, M0). It is not part of a ``Keymap``: reads, writes and profiles skip it.
    public struct FixedLayer: Sendable {
        public let name: String
        /// One code per key position (0 = the key sends nothing on this layer).
        public let codes: [UInt8]

        public init(name: String, codes: [UInt8]) {
            self.name = name
            self.codes = codes
        }

        /// The layer's role, from its name like ``KeyboardModel/layerRole(_:)``.
        public var role: LayerRole { KeyboardModel.role(ofLayerNamed: name) }
    }

    public let id: String
    public let name: String
    /// Product IDs of the configuration interface (vendor ID ``HIDLink/configVendorID``).
    public let productIDs: Set<Int>
    /// Product-name prefixes that identify the board when it enumerates in Mac mode.
    public let macModeProductPrefixes: [String]
    /// How to switch the board from Mac mode to Windows mode, one step per entry (Markdown).
    public let modeSwitchSteps: [String]

    /// Steps for a board whose mode change only takes effect after re-enumeration (the X87EC).
    public static let replugModeSwitchSteps = [
        "Hold **Fn** and press **Left Alt** (third key from the left on the bottom row).",
        "Unplug the USB cable and plug it back in.",
    ]

    public let keyCount: Int
    /// Layers the firmware stores and expects in a full write.
    public let firmwareLayerCount: Int
    /// Layers the user edits, in order (index 0 = base layer).
    public let layerNames: [String]
    /// Read-only layers stored in the firmware, shown before the editable ones.
    public let fixedLayers: [FixedLayer]
    /// What the fixed layers are and how to reach them, shown with them.
    public let fixedLayersNote: String?
    public let writePolicy: WritePolicy
    public let safetyChecks: [SafetyCheck]
    /// One-line explanation of where writes go, shown next to the keymap.
    public let keymapNote: String

    /// Pause between packets the host sends.
    public let packetGap: TimeInterval
    /// Before sending key records, confirm the write started: get a version reply, send the
    /// write-start command, then read the keymap back and require it to be empty. Without
    /// this, a lost write-start makes the firmware store the records over its settings.
    public let confirmsWriteStart: Bool
    /// Whether the board has per-key lighting the tool may read and write.
    public let supportsLighting: Bool
    /// The key codes the board understands, with its names.
    public let keyCodes: KeyCodeTable
    /// Per-key actuation (`D2`/`D4`/`D1`, read with `D3`) with the accepted values for each
    /// firmware version, oldest first. Empty: the board has no per-key actuation.
    public let actuationLimits: [FirmwareActuationLimits]
    /// Calibration matrix cell (row × 6 + column, 0-based) of each key position, for the
    /// calibration commands (`D9`/`DB`/`DD`, read with `DC`). Nil: no calibration support.
    public let calibrationCells: [Int]?
    /// Live key travel (`CF`).
    public let supportsKeyTravel: Bool
    /// Fixed trigger points (28ths of calibrated travel) the firmware uses in its high and low
    /// trigger modes, if known. Used to tell the mode from the calibration threshold table.
    public let fixedTriggerPoints: (high: Int, low: Int)?

    public let keys: [Key]
    /// Board size in key units.
    public let width: Double
    public let height: Double

    private let baseCode: @Sendable (Int) -> UInt8
    private let fnLayer: [Int: UInt8]
    /// Factory codes per layer (0 = empty), when the board defines more than base + Fn.
    private let factoryLayers: [[UInt8]]?

    public init(id: String, name: String, productIDs: Set<Int>, macModeProductPrefixes: [String],
                keyCount: Int, firmwareLayerCount: Int, layerNames: [String],
                fixedLayers: [FixedLayer] = [], fixedLayersNote: String? = nil,
                writePolicy: WritePolicy, safetyChecks: [SafetyCheck], keymapNote: String,
                packetGap: TimeInterval, keys: [Key], width: Double, height: Double,
                baseCode: @escaping @Sendable (Int) -> UInt8, fnLayer: [Int: UInt8],
                factoryLayers: [[UInt8]]? = nil, confirmsWriteStart: Bool = false,
                supportsLighting: Bool = true, keyCodes: KeyCodeTable = .standard,
                actuationLimits: [FirmwareActuationLimits] = [], calibrationCells: [Int]? = nil,
                supportsKeyTravel: Bool = false, fixedTriggerPoints: (high: Int, low: Int)? = nil,
                modeSwitchSteps: [String] = KeyboardModel.replugModeSwitchSteps) {
        precondition(keys.map(\.position) == Array(1...keyCount), "\(id): key positions must be 1...keyCount")
        precondition(fixedLayers.allSatisfy { $0.codes.count == keyCount }, "\(id): fixed layers must have keyCount codes")
        precondition(factoryLayers?.allSatisfy { $0.count == keyCount } ?? true, "\(id): factory layers must have keyCount codes")
        self.id = id
        self.name = name
        self.productIDs = productIDs
        self.macModeProductPrefixes = macModeProductPrefixes
        self.keyCount = keyCount
        self.firmwareLayerCount = firmwareLayerCount
        self.layerNames = layerNames
        self.fixedLayers = fixedLayers
        self.fixedLayersNote = fixedLayersNote
        self.writePolicy = writePolicy
        self.safetyChecks = safetyChecks
        self.keymapNote = keymapNote
        self.packetGap = packetGap
        self.keys = keys
        self.width = width
        self.height = height
        self.baseCode = baseCode
        self.fnLayer = fnLayer
        self.factoryLayers = factoryLayers
        self.confirmsWriteStart = confirmsWriteStart
        self.supportsLighting = supportsLighting
        self.keyCodes = keyCodes
        precondition(calibrationCells.map { $0.count == keyCount && Set($0).count == keyCount } ?? true, "\(id): one distinct calibration cell per key")
        self.actuationLimits = actuationLimits
        self.calibrationCells = calibrationCells
        self.supportsKeyTravel = supportsKeyTravel
        self.fixedTriggerPoints = fixedTriggerPoints
        self.modeSwitchSteps = modeSwitchSteps
    }

    public var supportsActuation: Bool { !actuationLimits.isEmpty }
    public var supportsCalibration: Bool { calibrationCells != nil }

    /// Accepted actuation values for a firmware version string such as
    /// "L84EC(S)BLe;V1.2.29;V2.0;": the newest entry not newer than the version, or the oldest
    /// (narrowest) entry when the version cannot be read.
    public func actuationLimits(forFirmware version: String) -> ActuationLimits? {
        actuationEntry(forFirmware: version)?.limits
    }

    /// The per-key setting the firmware's factory reset writes, for a firmware version.
    public func actuationDefault(forFirmware version: String) -> ActuationSetting? {
        actuationEntry(forFirmware: version)?.factoryDefault
    }

    private func actuationEntry(forFirmware version: String) -> FirmwareActuationLimits? {
        guard let first = actuationLimits.first else { return nil }
        guard let v = FirmwareActuationLimits.parseVersion(version) else { return first }
        return actuationLimits.last { $0.fromVersion.lexicographicallyPrecedes(v) || $0.fromVersion == v } ?? first
    }

    // MARK: - Registry

    /// Every supported board. Only these product IDs are ever opened.
    public static let all: [KeyboardModel] = [.x87ec, .l84]

    public static var allProductIDs: Set<Int> {
        all.reduce(into: Set<Int>()) { $0.formUnion($1.productIDs) }
    }

    /// The model whose Mac-mode product name starts with one of its prefixes, if any.
    public static func matching(macModeProduct name: String) -> KeyboardModel? {
        all.first { $0.macModeProductPrefixes.contains(where: name.hasPrefix) }
    }

    /// How to leave Mac mode for a board seen in Mac mode as `name` (the replug steps if unknown).
    public static func modeSwitchSteps(macModeProduct name: String) -> [String] {
        matching(macModeProduct: name)?.modeSwitchSteps ?? replugModeSwitchSteps
    }

    /// The model for a configuration-interface product ID, or nil if it is not supported.
    public static func matching(productID: Int) -> KeyboardModel? {
        all.first { $0.productIDs.contains(productID) }
    }

    // MARK: - Layout and defaults

    public func key(at position: Int) -> Key? {
        keys.first { $0.position == position }
    }

    /// Hardware code a position sends on the base layer of a stock keyboard.
    public func defaultCode(forPosition pos: Int) -> UInt8 {
        baseCode(pos)
    }

    /// Bytes in the per-key lighting block (RGB per key).
    public var lightingByteCount: Int { keyCount * 3 }

    /// An empty keymap with the editable layers.
    public func emptyKeymap(layerCount: Int? = nil) -> Keymap {
        Keymap(keyCount: keyCount, layerCount: layerCount ?? layerNames.count)
    }

    /// The board's factory layout: `factoryLayers` if the board defines them, otherwise base
    /// codes on layer 1 and the stock Fn layer on layer 2.
    public var factoryKeymap: Keymap {
        if let tables = factoryLayers {
            return Keymap(layers: tables.map { $0.map { $0 == 0 ? .none : .keys([$0]) } })
        }
        var map = emptyKeymap(layerCount: max(2, layerNames.count))
        for pos in 1...keyCount {
            map.layers[0][pos - 1] = .keys([defaultCode(forPosition: pos)])
        }
        for (pos, code) in fnLayer {
            map.layers[1][pos - 1] = .keys([code])
        }
        return map
    }

    // MARK: - Writing

    /// The keymap as it should be sent: `layerCount` layers (default: all firmware layers),
    /// filled according to ``writePolicy``.
    public func keymapForWrite(_ map: Keymap, layerCount: Int? = nil) -> Keymap {
        let n = layerCount ?? firmwareLayerCount
        switch writePolicy {
        case .mirrorBaseAndFn:
            return map.mirrored(toLayers: n)
        case .asIs:
            var out = map
            while out.layers.count < n {
                out.layers.append(Array(repeating: .none, count: keyCount))
            }
            out.layers = Array(out.layers.prefix(n))
            return out
        }
    }

    /// The keymap with any layers past the editable ones rebuilt by ``writePolicy``.
    public func keymapWithDerivedLayers(_ map: Keymap) -> Keymap {
        switch writePolicy {
        case .mirrorBaseAndFn:
            return Keymap(layers: Array(map.layers.prefix(2))).mirrored(toLayers: max(map.layers.count, firmwareLayerCount))
        case .asIs:
            return keymapForWrite(map, layerCount: max(map.layers.count, firmwareLayerCount))
        }
    }

    /// Which key opens a layer: none (a base table), Fn, or Fn2.
    public enum LayerRole: Sendable, Equatable { case base, fn, fn2 }

    /// The role of editable layer `layer`, from its name ("… Fn", "… Fn2", "Fn layer").
    public func layerRole(_ layer: Int) -> LayerRole {
        guard layerNames.indices.contains(layer) else { return .base }
        return KeyboardModel.role(ofLayerNamed: layerNames[layer])
    }

    static func role(ofLayerNamed name: String) -> LayerRole {
        let words = name.split(separator: " ")
        if words.contains("Fn2") { return .fn2 }
        if words.contains("Fn") { return .fn }
        return .base
    }

    /// Whether the Fn key must be Fn on both the base and Fn layer of the same key.
    public var fnNeededOnBothLayers: Bool {
        safetyChecks.contains {
            switch $0 {
            case .fnReachable, .fnReachableIn: return true
            default: return false
            }
        }
    }

    /// Problems that could leave the keyboard hard to use after writing `map`.
    public func safetyWarnings(for map: Keymap) -> [String] {
        var out: [String] = []
        for check in safetyChecks {
            switch check {
            case .fnReachable(let fn):
                guard map.layers.count >= 2 else { continue }
                let fnBoth = (0..<keyCount).contains { map.layers[0][$0] == .keys([fn]) && map.layers[1][$0] == .keys([fn]) }
                if !fnBoth {
                    out.append("No key is Fn on both the base and Fn layer, so the Fn layer (and Fn + Pause to get back to the factory layout) would be unreachable.")
                }
            case .fnLayerContains(let code, let message):
                guard map.layers.count >= 2 else { continue }
                if !map.layers[1].contains(.keys([code])) {
                    out.append(message)
                }
            case .fnReachableIn(let base, let fn, let fnCode, let message):
                guard map.layers.count > max(base, fn) else { continue }
                let both = (0..<keyCount).contains { map.layers[base][$0] == .keys([fnCode]) && map.layers[fn][$0] == .keys([fnCode]) }
                if !both { out.append(message) }
            case .layerContains(let layer, let code, let message):
                guard map.layers.count > layer else { continue }
                if !map.layers[layer].contains(.keys([code])) { out.append(message) }
            }
        }
        return out
    }
}

extension KeyboardModel: Equatable, Hashable {
    public static func == (a: KeyboardModel, b: KeyboardModel) -> Bool { a.id == b.id }
    public func hash(into h: inout Hasher) { h.combine(id) }
}
