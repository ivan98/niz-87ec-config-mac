import XCTest
@testable import NIZKit

/// Fixtures are reports captured from the real L84 (V1.2.29): its factory actuation block
/// and its factory calibration tables.
final class ActuationCalibrationTests: XCTestCase {
    private func l84(_ replies: [[UInt8]]) throws -> (NIZKeyboard, ScriptedChannel) {
        let ch = ScriptedChannel(replies: replies)
        return (try NIZKeyboard(channel: ch, info: l84Info), ch)
    }

    private func ack(_ b: UInt8) -> [UInt8] { [0x00, b, b] + Array(repeating: 0, count: 61) }

    // MARK: Actuation

    func testReadsCapturedActuation() throws {
        let (kb, _) = try l84(try fixture("l84-actuation-read"))
        let s = try kb.readActuation()
        XCTAssertEqual(s.count, 85)
        XCTAssertTrue(s.allSatisfy { $0 == ActuationSetting(press: 6, release: 20, sensitivity: 1) })
    }

    func testWriteSendsTheChunksBackToBackThenCommitsAndVerifies() throws {
        var settings = try l84(try fixture("l84-actuation-read")).0.readActuation()
        settings[32].press = 16                                 // Q, as in the phase 3 test
        var readBack = try fixture("l84-actuation-read")
        readBack[1][3 + 32 * 3 - 61] = 16                       // key 33 lies in the second chunk
        let (kb, ch) = try l84(try fixture("l84-version") + readBack)
        try kb.writeActuation(settings)
        let ops = ch.sent.map { $0[1] }
        XCTAssertEqual(ops, [0xF9, 0xD2, 0xD4, 0xD4, 0xD4, 0xD4, 0xD4, 0xD1, 0xD3])
        XCTAssertEqual(ch.sent[2...6].map { $0[2] }, [61, 61, 61, 61, 11])
        let sentBytes = ch.sent[2...6].flatMap { Array($0[3..<(3 + Int($0[2]))]) }
        XCTAssertEqual(sentBytes, settings.flatMap { [$0.press, $0.release, $0.sensitivity] })
        XCTAssertEqual(ch.sent[7], Array(repeating: 0xD1, count: 64))
    }

    func testWriteRejectsValuesTheFirmwareWouldReplace() throws {
        let base = Array(repeating: ActuationSetting(press: 6, release: 20, sensitivity: 1), count: 85)
        for bad in [ActuationSetting(press: 3, release: 20, sensitivity: 1),   // below 4
                    ActuationSetting(press: 6, release: 20, sensitivity: 7),   // above 6
                    ActuationSetting(press: 20, release: 20, sensitivity: 1)] { // press not above release
            var s = base
            s[10] = bad
            let (kb, ch) = try l84(try fixture("l84-version"))
            XCTAssertThrowsError(try kb.writeActuation(s))
            XCTAssertEqual(ch.sent.map { $0[1] }, [0xF9], "only the version request may be sent")
        }
    }

    func testOlderFirmwareGetsTheNarrowerLimits() {
        let m = KeyboardModel.l84
        XCTAssertEqual(m.actuationLimits(forFirmware: "L84EC(S)BLe;V1.2.29;V2.0;")?.sensitivity, 0...6)
        XCTAssertEqual(m.actuationLimits(forFirmware: "L84EC(S)BLe;V1.2.27;V2.0;")?.press, 4...28)
        XCTAssertEqual(m.actuationLimits(forFirmware: "L84EC(S)BLe;V1.2.17;V2.0;")?.sensitivity, 0...4)
        XCTAssertEqual(m.actuationLimits(forFirmware: "garbled")?.press, 6...28)
        XCTAssertNil(KeyboardModel.x87ec.actuationLimits(forFirmware: "X87EC;V1.3.1;"))
        XCTAssertEqual(m.actuationDefault(forFirmware: "L84EC(S)BLe;V1.2.29;V2.0;"), ActuationSetting(press: 6, release: 20, sensitivity: 1))
        XCTAssertEqual(m.actuationDefault(forFirmware: "L84EC(S)BLe;V1.2.17;V2.0;"), ActuationSetting(press: 8, release: 20, sensitivity: 1))
    }

    // MARK: Calibration

    func testReadsCapturedCalibrationAndMapsCellsToKeys() throws {
        let replies = try fixture("l84-calibration-0") + fixture("l84-calibration-1") + fixture("l84-calibration-2")
        let (kb, ch) = try l84(replies)
        let c = try kb.readCalibration()
        XCTAssertEqual(ch.sent.map { Array($0[1...2]) }, [[0xDC, 0], [0xDC, 1], [0xDC, 2]])
        XCTAssertEqual(c.press.count, 85)
        XCTAssertEqual(c.press[14], 50)        // ScrLk, factory value before phase 4
        XCTAssertEqual(c.baseline[14], 7)
        XCTAssertEqual(c.thresholds[14], 14)   // 50 × 8 / 28
        XCTAssertEqual(c.press[32], 46)        // Q
        XCTAssertEqual(c.reference, 0x57)
        XCTAssertFalse(c.press.contains(0xFF), "every key is calibrated")
        XCTAssertEqual(Array(c.rawTables[2][85...]), [0xFF, 0xFF, 0xFF, 0xFF, 0xFF]) // cells with no key
    }

    func testTriggerModeFromTheThresholdTable() throws {
        let replies = try fixture("l84-calibration-0") + fixture("l84-calibration-1") + fixture("l84-calibration-2")
        var c = try l84(replies).0.readCalibration()
        let m = KeyboardModel.l84
        XCTAssertEqual(m.triggerMode(from: c), .highOrRapid(highPoint: 8))   // the phase 4 capture
        c.thresholds = c.press.map { UInt8(max(5, Int($0) * 18 / 28)) }
        XCTAssertEqual(m.triggerMode(from: c), .low(point: 18))
        c.thresholds[3] &+= 1
        XCTAssertEqual(m.triggerMode(from: c), .unknown)
        XCTAssertEqual(KeyboardModel.x87ec.triggerMode(from: c), .unknown)
    }

    func testCalibrationSwitchesScanningBackOnAfterTheCapture() throws {
        let (kb, ch) = try l84(try fixture("l84-version") + [ack(0xDA)])
        var phases: [CalibrationPhase] = []
        var opsAtPhase: [Int] = []
        try kb.calibrate(.released) { phases.append($0); opsAtPhase.append(ch.sent.count) }
        XCTAssertEqual(ch.sent.map { Array($0[1...2]) }, [[0xF9, 0], [0xD9, 0], [0xDB, 0], [0xD9, 1]])
        XCTAssertEqual(phases, [.keysOff, .measuring, .measured, .keysOn])
        // Keys are off (D9 00 sent) before the user is told to press, and back on only after release.
        XCTAssertEqual(opsAtPhase, [2, 2, 3, 4])
    }

    func testCalibrationSwitchesScanningBackOnEvenWithoutAnAcknowledgement() throws {
        let (kb, ch) = try l84(try fixture("l84-version"))
        kb.captureTimeout = 0.2
        XCTAssertThrowsError(try kb.calibrate(.pressed))
        XCTAssertEqual(ch.sent.map { Array($0[1...2]) }, [[0xF9, 0], [0xD9, 0], [0xDD, 0], [0xD9, 1]])
    }

    // MARK: Key travel

    func testKeyTravel() throws {
        let reply: [UInt8] = [0x00, 0xCF, 33, 12] + Array(repeating: 0, count: 60)
        let (kb, ch) = try l84([reply])
        XCTAssertEqual(try kb.keyTravel(position: 33), 12)
        XCTAssertEqual(Array(ch.sent[0][0...3]), [0x00, 0xCF, 33, 0x00])
        XCTAssertThrowsError(try kb.keyTravel(position: 86))
        XCTAssertEqual(ch.sent.count, 1)
    }

    // MARK: Other models

    func testX87ECRefusesWithoutSendingAnything() throws {
        let ch = ScriptedChannel(replies: [])
        let kb = try NIZKeyboard(channel: ch, info: info)
        XCTAssertThrowsError(try kb.readActuation())
        XCTAssertThrowsError(try kb.writeActuation([]))
        XCTAssertThrowsError(try kb.readCalibration())
        XCTAssertThrowsError(try kb.calibrate(.released))
        XCTAssertThrowsError(try kb.keyTravel(position: 1))
        XCTAssertTrue(ch.sent.isEmpty)
    }
}
