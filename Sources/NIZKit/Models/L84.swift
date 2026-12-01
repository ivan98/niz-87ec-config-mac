import Foundation

extension KeyboardModel {
    /// NIZ L84 (84-key low-profile electro-capacitive, split space bar), tri-mode non-RGB
    /// variant, firmware V1.2.27 and later.
    ///
    /// The firmware keeps the Office layer (M0) in flash; the programmable layers M1–M3 each
    /// have a base, Fn and Fn2 table, written as nine tables in that order. Fn + Del cycles
    /// M0 → M1 → M2 → M3. Key positions run left to right, top to bottom (Esc = 1, Right = 85).
    ///
    /// Only PID 513D (tri-mode non-RGB) has been checked on hardware. The RGB (503D) and wired
    /// (523D) images handle the same keymap commands in static analysis, but are not listed
    /// until someone tests them. Per-key lighting is off: the non-RGB board has none, and the
    /// lighting commit frame (`E6`) also writes two settings bytes that cannot be read back.
    public static let l84 = KeyboardModel(
        id: "l84",
        name: "NIZ L84",
        productIDs: [0x513D],
        macModeProductPrefixes: ["L84"],
        keyCount: 85,
        firmwareLayerCount: 9,
        layerNames: ["M1", "M1 Fn", "M1 Fn2", "M2", "M2 Fn", "M2 Fn2", "M3", "M3 Fn", "M3 Fn2"],
        fixedLayers: [
            FixedLayer(name: "M0", codes: l84Factory[0]),
            FixedLayer(name: "M0 Fn", codes: l84Factory[1]),
        ],
        fixedLayersNote: "M0 (Office) is the layout built into the firmware. It cannot be changed, so it is always there to fall back on: press Fn + Del until the OLED shows M0. Some functions, such as the numpad-overlay lock (Fn + Esc), work only on M0.",
        writePolicy: .asIs,
        safetyChecks: (0..<3).flatMap { m -> [SafetyCheck] in
            let name = "M\(m + 1)"
            return [
                // The Fn key only has to be on the base table. The key loop (S27 0x3a3c-0x3b44)
                // remembers the Fn state each key was pressed under and resolves the release
                // from that same table, so Fn is released through its base entry whatever the
                // Fn table holds at that position.
                .layerContains(layer: m * 3, code: KeyCodes.fn,
                               message: "\(name): the base table has no Fn key, so \(name)'s Fn layer, and Fn + Del to leave \(name), would be unreachable."),
                .layerContains(layer: m * 3 + 1, code: 0x9F,
                               message: "\(name): the Fn table has no layer-cycle key (Fn + Del by default), so you could not switch layers while on \(name)."),
            ]
        },
        keymapNote: "M1–M3 are the programmable layers; M0 (Office) is fixed in the firmware. Fn + Del cycles M0 → M1 → M2 → M3. Writing replaces all nine tables.",
        packetGap: 0.02,
        keys: l84Keys,
        width: 16,
        height: 6.25,
        baseCode: { l84Factory[0][$0 - 1] },
        fnLayer: [:],
        factoryLayers: (0..<3).flatMap { _ in [l84Factory[0], l84Factory[1], l84Factory[1]] },
        confirmsWriteStart: true,
        supportsLighting: false,
        keyCodes: l84KeyCodes,
        actuationLimits: [
            // V1.2.17 loader: a, b 6-28, c 0-4. V1.2.27 widened them (S27 0x869c, 0x86ea).
            // Factory default per key: 08 14 01 before V1.2.27, 06 14 01 from V1.2.27 (S27 0x5118).
            FirmwareActuationLimits(fromVersion: [1, 0, 0], limits: ActuationLimits(press: 6...28, release: 6...28, sensitivity: 0...4),
                                    factoryDefault: ActuationSetting(press: 8, release: 20, sensitivity: 1)),
            FirmwareActuationLimits(fromVersion: [1, 2, 27], limits: ActuationLimits(press: 4...28, release: 4...28, sensitivity: 0...6),
                                    factoryDefault: ActuationSetting(press: 6, release: 20, sensitivity: 1)),
        ],
        // Key position -> calibration matrix cell, from the key map at S27 0xB7B8.
        calibrationCells: [0, 1, 2, 3, 4, 5, 24, 25, 26, 27, 28, 29, 82, 74, 77, 75,
                           6, 7, 8, 9, 10, 11, 30, 31, 32, 33, 34, 35, 83, 76, 73,
                           12, 13, 14, 15, 16, 17, 36, 37, 38, 39, 40, 41, 81, 72, 79,
                           18, 19, 20, 21, 22, 23, 42, 43, 44, 45, 46, 47, 80, 78,
                           48, 49, 50, 51, 52, 53, 84, 54, 55, 56, 57, 58, 59, 66,
                           60, 61, 62, 63, 64, 65, 69, 70, 71, 68, 67],
        supportsKeyTravel: true,
        // S27 0x87d4 builds the fixed thresholds with v = 18 in low mode and v = 8 otherwise
        // (high and rapid trigger alike).
        fixedTriggerPoints: (high: 8, low: 18),
        // The L84 re-enumerates by itself when the mode changes; no replug is needed.
        modeSwitchSteps: ["Hold **Fn** and **Left Alt** together until the keyboard switches to Windows mode (about 3 seconds). It reconnects by itself."]
    )

    /// Function codes as the L84 firmware (V1.2.27) handles them, named after the L84 Windows
    /// tool where it has a name. The non-RGB board ignores the RGB lighting codes, so they are
    /// removed; 0x90/0x91 set the indicator-light brightness.
    private static let l84KeyCodes = KeyCodeTable(
        overriding: [
            .named(0x90, "Indicator Brightness −", "Ind−"),
            .named(0x91, "Indicator Brightness +", "Ind+"),
            .named(0x95, "Trigger Mode (high / low / rapid)", "Trig"),
            .named(0x97, "Numpad Overlay Lock", "NumOv"),
            .named(0x9A, "USB Report Rate (hold 3 s)", "Poll"),
            .named(0x9F, "Layer Cycle (M0 → M3)", "Layer"),
            .named(0xA6, "Fn2", "Fn2"),
            .named(0xA8, "Wireless Slot 1", "BT1"),
            .named(0xA9, "Wireless Slot 2", "BT2"),
            .named(0xAA, "Wireless Slot 3", "BT3"),
            .named(0xB0, "OLED On / Off", "OLED"),
            .named(0xB1, "Swap Backspace / \\ (hold 3 s)", "⌫⇄\\"),
            .named(0xB2, "Auto Power-off Time (hold 5 s)", "PwrOff"),
            .named(0xB3, "Left Space Disable (hold 3 s)", "LSpOff"),
            .named(0xB4, "Wireless Slot 4", "BT4"),
            .named(0xB5, "Wireless Slot 5", "BT5"),
            .named(0xB6, "2.4 GHz Receiver", "2.4G"),
            .named(0xC6, "Cursor Accelerate (hold)", "MAcc", .mouse),
            .named(0xCB, "Keypad 00", "KP00", .keyboard),
            .named(0xCF, "Mac Fn / Globe (Mac mode)", "🌐"),
        ],
        removing: [0x87, 0x88, 0x89, 0x8A, 0x8B, 0x8E, 0x8F, 0x92, 0x93, 0x94]
    )

    /// Factory base and Fn codes per position, from the default table in
    /// `L84EC(S)BLe_V1.2.27` at 0xB5BA (identical on a V1.2.29 unit). Fn2 equals Fn.
    private static let l84Factory: [[UInt8]] = [
        [0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x4E, 0x4F, 0x54,
         0x0E, 0x0F, 0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x18, 0x19, 0x1A, 0x1B, 0x52,
         0x1C, 0x1D, 0x1E, 0x1F, 0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28, 0x29, 0x53,
         0x2A, 0x2B, 0x2C, 0x2D, 0x2E, 0x2F, 0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x56,
         0x37, 0x38, 0x39, 0x3A, 0x3B, 0x3C, 0x3D, 0x3E, 0x3F, 0x40, 0x41, 0x42, 0x57, 0x55,
         0x43, 0x44, 0x45, 0x46, 0x46, 0x47, 0x9C, 0x4A, 0x58, 0x59, 0x5A],
        [0x97, 0x70, 0x72, 0x71, 0x6E, 0x6D, 0x6F, 0x6C, 0x95, 0xA8, 0xA9, 0xB6, 0xA7, 0x5B, 0x50, 0x9F,
         0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x5E, 0x5F, 0x60, 0x5C, 0x00, 0x00, 0x00, 0x51,
         0xAD, 0x9E, 0x80, 0x9D, 0x9A, 0xB2, 0xB0, 0x61, 0x62, 0x63, 0x5D, 0xAE, 0xAF, 0xB1, 0x00,
         0x00, 0x7E, 0x81, 0x7F, 0x85, 0xAB, 0x00, 0x64, 0x65, 0x66, 0x69, 0x00, 0x00, 0x00,
         0xC6, 0x82, 0x84, 0x83, 0x86, 0xAC, 0x00, 0x67, 0xCB, 0x68, 0x6A, 0x00, 0x91, 0x00,
         0x98, 0x00, 0x9B, 0xB3, 0x00, 0x00, 0x9C, 0x00, 0x00, 0x90, 0x00],
    ]

    /// 75% layout with a split space bar. Widths are the common 75% sizes; the split of the
    /// space bar is approximate.
    private static let l84Keys: [Key] = {
        var out: [Key] = []
        func row(_ y: Double, _ start: Int, _ widths: [Double]) {
            var x = 0.0
            for (i, w) in widths.enumerated() {
                out.append(Key(position: start + i, x: x, y: y, width: w))
                x += w
            }
        }
        let ones = { (n: Int) in [Double](repeating: 1, count: n) }
        row(0, 1, ones(16))                                  // Esc, F1–F12, PrtSc, ScrLk, Del
        row(1.25, 17, ones(13) + [2, 1])                     // ` 1–0 - = Bksp Home
        row(2.25, 32, [1.5] + ones(12) + [1.5, 1])           // Tab Q–] \ PgUp
        row(3.25, 47, [1.75] + ones(11) + [2.25, 1])         // Caps A–' Enter PgDn
        row(4.25, 61, [2.25] + ones(10) + [1.75, 1, 1])      // LShift Z–/ RShift Up End
        row(5.25, 75, [1.25, 1.25, 1.25, 3, 3.25, 1, 1, 1, 1, 1, 1]) // LCtrl Win LAlt Space Space RAlt Fn RCtrl ← ↓ →
        return out
    }()
}
