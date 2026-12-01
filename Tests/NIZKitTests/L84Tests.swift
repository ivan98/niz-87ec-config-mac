import XCTest
@testable import NIZKit

/// Fixtures are reports captured from a real L84 (tri-mode non-RGB, firmware V1.2.29,
/// factory keymap) on macOS.
let l84Info = DeviceInfo(vendorID: 0x0483, productID: 0x513D, product: "L84EC", serial: "MS2024080001", isMacMode: false)

private func emptyTableStream() -> [[UInt8]] {
    var out: [[UInt8]] = []
    for t in 1...9 {
        for k in 1...85 {
            out.append([0x00, 0xF0, UInt8(t), UInt8(k)] + Array(repeating: 0, count: 60))
        }
    }
    return out + [Array(repeating: 0xF6, count: 64)]
}

final class L84Tests: XCTestCase {
    func testProductIDSelectsL84() throws {
        XCTAssertEqual(KeyboardModel.matching(productID: 0x513D), .l84)
        let kb = try NIZKeyboard(channel: ScriptedChannel(replies: []), info: l84Info)
        XCTAssertEqual(kb.model, .l84)
        XCTAssertEqual(kb.packetGap, 0.02)
        // Not yet tested on hardware, so not opened.
        XCTAssertNil(KeyboardModel.matching(productID: 0x503D))
        XCTAssertNil(KeyboardModel.matching(productID: 0x523D))
    }

    func testLayoutIsSixRowsOfSixteenUnits() {
        let m = KeyboardModel.l84
        XCTAssertEqual(m.keys.map(\.position), Array(1...85))
        for y in Set(m.keys.map(\.y)) {
            let row = m.keys.filter { $0.y == y }
            XCTAssertEqual(row.map(\.width).reduce(0, +), 16, "row at y \(y)")
        }
        XCTAssertEqual(m.key(at: 73)!.x, m.key(at: 84)!.x) // Up sits above Down
    }

    func testReadsCapturedFactoryKeymap() throws {
        let kb = try NIZKeyboard(channel: ScriptedChannel(replies: try fixture("l84-keymap-read")), info: l84Info)
        let map = try kb.readKeymap()
        XCTAssertEqual(map.layers.count, 9)
        XCTAssertEqual(map, KeyboardModel.l84.factoryKeymap)
        XCTAssertEqual(map.layers[0][80], .keys([KeyCodes.fn]))   // Fn at position 81
        XCTAssertEqual(map.layers[1][15], .keys([0x9F]))          // Fn + Del = layer cycle
        XCTAssertEqual(map.layers[1][77], .keys([0xB3]))          // Fn + left space (V1.2.27+)
        XCTAssertEqual(map.layers[2], map.layers[1])              // Fn2 = Fn
    }

    func testWriteConfirmsStartThenSendsNineTablesExactlyAsRead() throws {
        let read = try fixture("l84-keymap-read")
        let channel = ScriptedChannel(replies: try fixture("l84-version") + emptyTableStream())
        let kb = try NIZKeyboard(channel: channel, info: l84Info)
        kb.packetGap = 0
        try kb.writeKeymap(KeyboardModel.l84.factoryKeymap)
        XCTAssertEqual(channel.sent[0], NIZProtocol.command(0xF9))
        XCTAssertEqual(channel.sent[1], NIZProtocol.command(0xF1))
        XCTAssertEqual(channel.sent[2], NIZProtocol.command(0xF2))
        // The records are byte for byte the frames the keyboard streamed for its factory
        // keymap, the same frames a verified hardware write sent.
        XCTAssertEqual(Array(channel.sent[3..<(3 + 765)]), Array(read.prefix(765)))
        XCTAssertEqual(channel.sent.last, [0x00] + Array(repeating: 0xF6, count: 63))
        XCTAssertEqual(channel.sent.count, 3 + 765 + 1)
    }

    func testWriteStopsBeforeAnyRecordIfStartIsNotConfirmed() throws {
        // The keyboard still streams its old keymap: the write-start command was lost.
        let channel = ScriptedChannel(replies: try fixture("l84-version") + (try fixture("l84-keymap-read")))
        let kb = try NIZKeyboard(channel: channel, info: l84Info)
        kb.packetGap = 0
        XCTAssertThrowsError(try kb.writeKeymap(KeyboardModel.l84.factoryKeymap))
        XCTAssertFalse(channel.sent.contains { $0[1] == NIZProtocol.keyRecord }, "no key record may be sent")
        XCTAssertFalse(channel.sent.contains { $0[1] == NIZProtocol.keysEnd }, "no commit may be sent")
    }

    func testVersionIsAskedTwiceIfTheFirstReplyIsLost() throws {
        final class DropFirst: ReportChannel {
            var sent: [[UInt8]] = []
            var reply: [UInt8]
            init(_ r: [UInt8]) { reply = r }
            func send(_ p: [UInt8]) throws { sent.append(p) }
            func receive(timeout: TimeInterval) -> [UInt8]? { sent.count >= 2 ? reply : nil }
            func drain() {}
        }
        let ch = DropFirst(try fixture("l84-version")[0])
        let kb = try NIZKeyboard(channel: ch, info: l84Info)
        kb.replyTimeout = 0.01
        XCTAssertEqual(try kb.firmwareVersion(), "L84EC(S)BLe;V1.2.29;V2.0;")
        XCTAssertEqual(ch.sent.count, 2)
    }

    func testCountersFromCapture() throws {
        let kb = try NIZKeyboard(channel: ScriptedChannel(replies: try fixture("l84-counters-read")), info: l84Info)
        let counts = try kb.readCounters()
        XCTAssertEqual(counts.count, 85)
        XCTAssertEqual(counts.reduce(0, +), 2891)
        XCTAssertEqual(counts[63], 191) // C, the most-pressed key in the capture
    }

    func testLightingIsRefusedWithoutSendingAnything() throws {
        let channel = ScriptedChannel(replies: [])
        let kb = try NIZKeyboard(channel: channel, info: l84Info)
        XCTAssertThrowsError(try kb.readLighting())
        XCTAssertThrowsError(try kb.writeLighting(Array(repeating: .off, count: 85)))
        XCTAssertTrue(channel.sent.isEmpty)
    }

    func testSafetyChecksPerLayerGroup() {
        let m = KeyboardModel.l84
        var map = m.factoryKeymap
        XCTAssertEqual(m.safetyWarnings(for: map), [])
        map.layers[3][80] = .keys([0x4A])       // M2 base: Fn becomes RCtrl
        XCTAssertEqual(m.safetyWarnings(for: map).count, 1)
        XCTAssertTrue(m.safetyWarnings(for: map)[0].hasPrefix("M2"))
        map.layers[7][15] = .none               // M3 Fn: no layer cycle
        XCTAssertEqual(m.safetyWarnings(for: map).count, 2)
    }

    func testFnMovedOnBaseTableOnlyIsAccepted() {
        // Fn moved to RCtrl on M3 base, Fn table left factory: the firmware releases a key
        // through the table it was pressed on, so this layout works.
        let m = KeyboardModel.l84
        var map = m.factoryKeymap
        map.layers[6][80] = .keys([0x47])       // M3 base: Fn becomes RAlt
        map.layers[6][81] = .keys([KeyCodes.fn]) // M3 base: RCtrl becomes Fn
        XCTAssertEqual(m.safetyWarnings(for: map), [])
    }

    func testLayerRoles() {
        let m = KeyboardModel.l84
        XCTAssertEqual((0..<9).map { m.layerRole($0) },
                       [.base, .fn, .fn2, .base, .fn, .fn2, .base, .fn, .fn2])
        XCTAssertEqual((0..<2).map { KeyboardModel.x87ec.layerRole($0) }, [.base, .fn])
    }

    /// M0 (Office) is shown read-only and is what M1–M3 hold after a factory reset; it never
    /// enters the keymap that is read or written.
    func testOfficeLayerIsFixedAndMatchesTheFactoryTables() {
        let m = KeyboardModel.l84
        XCTAssertEqual(m.fixedLayers.map(\.name), ["M0", "M0 Fn"])
        XCTAssertEqual(m.fixedLayers.map(\.role), [.base, .fn])
        let factory = m.factoryKeymap
        for (i, fixed) in m.fixedLayers.enumerated() {
            XCTAssertEqual(fixed.codes.map { $0 == 0 ? KeyAction.none : .keys([$0]) }, factory.layers[i])
        }
        XCTAssertEqual(fixed(m, 16, layer: 1), 0x9F) // Fn + Del cycles the layers
        XCTAssertEqual(factory.layers.count, m.layerNames.count)
        XCTAssertTrue(KeyboardModel.x87ec.fixedLayers.isEmpty)
    }

    private func fixed(_ m: KeyboardModel, _ pos: Int, layer: Int) -> UInt8 {
        m.fixedLayers[layer].codes[pos - 1]
    }
}

final class KeyNameTests: XCTestCase {
    func testX87ECKeepsTheStandardNames() {
        let x = KeyboardModel.x87ec.keyCodes
        XCTAssertEqual(x.all.map(\.code), KeyCodes.all.map(\.code).sorted())
        for c in KeyCodes.all {
            XCTAssertEqual(x.name(c.code), c.name)
            XCTAssertEqual(x.label(c.code), c.label)
        }
    }

    func testL84NamesItsOwnFunctionCodes() {
        let l = KeyboardModel.l84.keyCodes
        XCTAssertEqual(l.name(0xB0), "OLED On / Off")      // X87EC: Bluetooth Device 4
        XCTAssertEqual(l.name(0x9A), "USB Report Rate (hold 3 s)") // X87EC: Fn Lock
        XCTAssertEqual(l.name(0x9F), "Layer Cycle (M0 → M3)")
        XCTAssertEqual(l.label(0xB6), "2.4G")
        XCTAssertEqual(l.name(0x87), "Code 0x87")          // RGB lighting: removed on the non-RGB board
        XCTAssertEqual(l.name(0x29), KeyCodes.name(0x29))  // ordinary keys unchanged
    }

    func testEveryCodeInTheL84FactoryKeymapHasAName() {
        let m = KeyboardModel.l84
        for layer in m.factoryKeymap.layers {
            for case .keys(let codes) in layer {
                for c in codes {
                    XCTAssertNotNil(m.keyCodes.info(c), String(format: "code %02X has no L84 name", c))
                }
            }
        }
    }
}

final class ModeSwitchTests: XCTestCase {
    func testMacModeStepsFollowTheBoard() {
        XCTAssertEqual(KeyboardModel.modeSwitchSteps(macModeProduct: "L84EC").count, 1)   // no replug
        XCTAssertEqual(KeyboardModel.modeSwitchSteps(macModeProduct: "X87EC-RGB"), KeyboardModel.replugModeSwitchSteps)
        XCTAssertEqual(KeyboardModel.modeSwitchSteps(macModeProduct: "Something"), KeyboardModel.replugModeSwitchSteps)
        let msg = NIZError.macMode("L84EC").errorDescription ?? ""
        XCTAssertFalse(msg.contains("unplug"))
        XCTAssertFalse(msg.contains("**"))
    }
}
