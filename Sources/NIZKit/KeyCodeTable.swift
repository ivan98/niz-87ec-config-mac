import Foundation

/// The key codes one board understands, with its names. Ordinary keys (1–107) are the same on
/// every board; firmware function codes (0x87 and up) differ, so a model starts from
/// ``standard`` and overrides or removes codes.
public struct KeyCodeTable: Sendable {
    public let all: [KeyCode]
    private let byCode: [UInt8: KeyCode]

    /// `base` with each code in `overriding` replaced (or added) and the codes in `removing` dropped.
    public init(base: [KeyCode] = KeyCodes.all, overriding: [KeyCode] = [], removing: Set<UInt8> = []) {
        var map = Dictionary(uniqueKeysWithValues: base.map { ($0.code, $0) })
        for c in overriding { map[c.code] = c }
        for c in removing { map[c] = nil }
        all = map.values.sorted { $0.code < $1.code }
        byCode = map
    }

    /// The names the X87EC tool uses (``KeyCodes``).
    public static let standard = KeyCodeTable()

    public func info(_ code: UInt8) -> KeyCode? { byCode[code] }

    public func name(_ code: UInt8) -> String {
        byCode[code]?.name ?? String(format: "Code 0x%02X", code)
    }

    public func label(_ code: UInt8) -> String {
        byCode[code]?.label ?? String(format: "%02X", code)
    }

    public func codes(in category: KeyCategory) -> [KeyCode] {
        all.filter { $0.category == category }
    }
}

extension KeyCode {
    /// A code with its display name, for model tables.
    public static func named(_ code: UInt8, _ name: String, _ label: String? = nil, _ category: KeyCategory = .function) -> KeyCode {
        KeyCode(code: code, name: name, label: label ?? name, category: category)
    }
}
