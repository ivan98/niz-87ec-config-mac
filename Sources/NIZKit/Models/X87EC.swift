import Foundation

extension KeyboardModel {
    /// NIZ X87EC (87 keys), all variants the Windows tool accepts. Geometry and defaults
    /// come from ``Layout``.
    public static let x87ec = KeyboardModel(
        id: "x87ec",
        name: "NIZ X87EC",
        productIDs: [0x5031, 0x5131, 0x5231, 0x5331],
        macModeProductPrefixes: ["X87"],
        keyCount: 87,
        firmwareLayerCount: 6,
        layerNames: ["Base layer", "Fn layer"],
        writePolicy: .mirrorBaseAndFn,
        safetyChecks: [
            .fnReachable(fnCode: KeyCodes.fn),
            .fnLayerContains(code: 0x9F, message: "The Fn layer has no \"Programmable Keyboard\" key, so you could not switch back to the factory layout from the keyboard."),
        ],
        keymapNote: "The keyboard keeps a factory layout and a programmable layout; Fn + Pause switches between them. Writing always updates the programmable one, and Read shows whichever is active.",
        packetGap: 0.004,
        keys: Layout.keys.map { KeyboardModel.Key(position: $0.position, x: $0.x, y: $0.y, width: $0.width) },
        width: Layout.width,
        height: Layout.height,
        baseCode: { Layout.defaultCode(forPosition: $0) },
        fnLayer: Layout.defaultFnLayer
    )
}
