import XCTest
@testable import NIZKit

final class KeyboardModelTests: XCTestCase {
    func testOnlyKnownProductIDsMatchAModel() {
        for pid in [0x5031, 0x5131, 0x5231, 0x5331] {
            XCTAssertEqual(KeyboardModel.matching(productID: pid), .x87ec, String(format: "%04X", pid))
        }
        XCTAssertNil(KeyboardModel.matching(productID: 0x1234))
        XCTAssertEqual(HIDLink.configProductIDs, [0x5031, 0x5131, 0x5231, 0x5331, 0x513D])
    }

    func testUnknownProductIDIsRefused() {
        let other = DeviceInfo(vendorID: 0x0483, productID: 0x1234, product: "Other", serial: "", isMacMode: false)
        XCTAssertThrowsError(try NIZKeyboard(channel: ScriptedChannel(replies: []), info: other)) { error in
            guard case NIZError.unsupportedModel(0x1234) = error else { return XCTFail("\(error)") }
        }
    }

    func testKeyboardTakesSizesFromItsModel() throws {
        let kb = try NIZKeyboard(channel: ScriptedChannel(replies: []), info: info)
        XCTAssertEqual(kb.model, .x87ec)
        XCTAssertEqual(kb.packetGap, 0.004)
    }

    func testX87ECModelMatchesTheOriginalConstants() {
        let m = KeyboardModel.x87ec
        XCTAssertEqual(m.keyCount, 87)
        XCTAssertEqual(m.firmwareLayerCount, 6)
        XCTAssertEqual(m.layerNames.count, 2)
        XCTAssertEqual(m.lightingByteCount, 261)
        XCTAssertEqual(m.keys.map(\.position), Layout.keys.map(\.position))
        XCTAssertEqual(m.keys.map(\.x), Layout.keys.map(\.x))
        XCTAssertEqual(m.width, Layout.width)
        for pos in 1...87 {
            XCTAssertEqual(m.defaultCode(forPosition: pos), Layout.defaultCode(forPosition: pos))
        }
        // The deprecated shims still give the X87EC values.
        XCTAssertEqual(Keymap.factoryDefault, m.factoryKeymap)
        XCTAssertEqual(m.keymapWithDerivedLayers(m.factoryKeymap).layers.count, 6)
    }

    func testAsIsPolicyPadsWithEmptyLayersAndDoesNotMirror() {
        let m = KeyboardModel(id: "t", name: "T", productIDs: [1], macModeProductPrefixes: [],
                              keyCount: 2, firmwareLayerCount: 3, layerNames: ["A", "B", "C"],
                              writePolicy: .asIs, safetyChecks: [], keymapNote: "", packetGap: 0,
                              keys: [.init(position: 1, x: 0, y: 0, width: 1), .init(position: 2, x: 1, y: 0, width: 1)],
                              width: 2, height: 1, baseCode: { UInt8($0) }, fnLayer: [:])
        let out = m.keymapForWrite(Keymap(layers: [[.keys([1]), .keys([2])]]))
        XCTAssertEqual(out.layers.count, 3)
        XCTAssertEqual(out.layers[1], [.none, .none])
        XCTAssertEqual(out.layers[2], [.none, .none])
    }
}
