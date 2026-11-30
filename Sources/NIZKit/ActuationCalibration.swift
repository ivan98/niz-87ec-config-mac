import Foundation

// Per-key actuation, sensor calibration and live key travel. Only models that declare the
// feature (``KeyboardModel/supportsActuation``, ``KeyboardModel/supportsCalibration``,
// ``KeyboardModel/supportsKeyTravel``) accept these calls; others throw
// ``NIZError/unsupportedFeature(_:)`` without sending anything.

extension NIZProtocol {
    public static let actuationBegin: UInt8 = 0xD2
    public static let actuationRecord: UInt8 = 0xD4
    public static let actuationCommit: UInt8 = 0xD1
    public static let readActuation: UInt8 = 0xD3
    public static let scanGate: UInt8 = 0xD9
    public static let captureReleased: UInt8 = 0xDB
    public static let capturePressed: UInt8 = 0xDD
    public static let readCalibration: UInt8 = 0xDC
    public static let calibrationReference: UInt8 = 0xDF
    public static let keyTravel: UInt8 = 0xCF
    static let actuationChunk = 61
}

/// One key's rapid-trigger setting. Values are in 28ths of the key's calibrated travel
/// (`press`, `release`) and in firmware sensitivity steps (`sensitivity`).
public struct ActuationSetting: Equatable, Hashable, Codable, Sendable {
    /// Press point: the key can only actuate once pressed this deep.
    public var press: UInt8
    /// Release limit: a rapid-trigger release only happens above this depth.
    public var release: UInt8
    /// Re-trigger distance level.
    public var sensitivity: UInt8

    public init(press: UInt8, release: UInt8, sensitivity: UInt8) {
        self.press = press
        self.release = release
        self.sensitivity = sensitivity
    }
}

public struct ActuationLimits: Equatable, Sendable {
    public var press: ClosedRange<UInt8>
    public var release: ClosedRange<UInt8>
    public var sensitivity: ClosedRange<UInt8>

    public init(press: ClosedRange<UInt8>, release: ClosedRange<UInt8>, sensitivity: ClosedRange<UInt8>) {
        self.press = press
        self.release = release
        self.sensitivity = sensitivity
    }

    /// Why `s` is not accepted, or nil if it is. The press point must also lie above the
    /// release limit, as the vendor tool requires.
    public func problem(with s: ActuationSetting) -> String? {
        if !press.contains(s.press) { return "press point \(s.press) is outside \(press.lowerBound)–\(press.upperBound)" }
        if !release.contains(s.release) { return "release limit \(s.release) is outside \(release.lowerBound)–\(release.upperBound)" }
        if !sensitivity.contains(s.sensitivity) { return "sensitivity \(s.sensitivity) is outside \(sensitivity.lowerBound)–\(sensitivity.upperBound)" }
        if s.press >= s.release { return "press point \(s.press) must be less than release limit \(s.release)" }
        return nil
    }
}

public struct FirmwareActuationLimits: Sendable {
    /// First firmware version these limits apply to, e.g. [1, 2, 27].
    public var fromVersion: [Int]
    public var limits: ActuationLimits
    /// The setting the firmware's factory reset gives every key.
    public var factoryDefault: ActuationSetting?

    public init(fromVersion: [Int], limits: ActuationLimits, factoryDefault: ActuationSetting? = nil) {
        self.fromVersion = fromVersion
        self.limits = limits
        self.factoryDefault = factoryDefault
    }

    /// "L84EC(S)BLe;V1.2.29;V2.0;" -> [1, 2, 29] (the first "V" field).
    public static func parseVersion(_ s: String) -> [Int]? {
        for field in s.split(separator: ";") where field.hasPrefix("V") {
            let parts = field.dropFirst().split(separator: ".").map { Int($0) }
            guard !parts.isEmpty, parts.allSatisfy({ $0 != nil }) else { return nil }
            return parts.map { $0! }
        }
        return nil
    }
}

/// The three calibration tables, as `DC` streams them, mapped to key positions.
public struct CalibrationTables: Equatable, Sendable {
    /// Released baseline per key position (index 0 = position 1).
    public var baseline: [UInt8]
    /// Fixed-trigger threshold per key position.
    public var thresholds: [UInt8]
    /// Press calibration per key position; 0xFF means not calibrated.
    public var press: [UInt8]
    /// The 16-bit reference the released capture stores.
    public var reference: UInt16
    /// The raw 90-cell tables (15 rows × 6), for cells that belong to no key.
    public var rawTables: [[UInt8]]
}

/// Where a capture is, for the user's instructions.
public enum CalibrationPhase: Sendable {
    /// Keys no longer reach the computer: the user can press them now.
    case keysOff
    /// The keyboard is measuring.
    case measuring
    /// The measurement is stored: the user can release the keys now.
    case measured
    /// Keys work again.
    case keysOn
}

/// The trigger mode (Fn + F8), as far as the calibration threshold table tells it. The mode
/// itself cannot be read over USB.
public enum TriggerModeGuess: Equatable, Sendable {
    /// Every key fires at the fixed low point.
    case low(point: Int)
    /// Either the fixed high point for every key, or rapid trigger with per-key settings: the
    /// firmware builds the same threshold table for both.
    case highOrRapid(highPoint: Int)
    /// The table matches neither.
    case unknown
}

extension KeyboardModel {
    /// The trigger mode the threshold table was built for: each threshold is
    /// max(5, press calibration × point / 28) for the mode's fixed point.
    public func triggerMode(from c: CalibrationTables) -> TriggerModeGuess {
        guard let points = fixedTriggerPoints else { return .unknown }
        func matches(_ v: Int) -> Bool {
            let cells = zip(c.press, c.thresholds).filter { $0.0 != 0xFF }
            return !cells.isEmpty && cells.allSatisfy { Int($0.1) == max(5, Int($0.0) * v / 28) }
        }
        if matches(points.low) { return .low(point: points.low) }
        if matches(points.high) { return .highOrRapid(highPoint: points.high) }
        return .unknown
    }
}

public enum CalibrationCapture: Sendable {
    /// Every key fully released: captures the resting baseline of all keys.
    case released
    /// The keys to calibrate held fully down: updates only the keys pressed deep enough.
    case pressed
}

extension NIZKeyboard {
    // MARK: - Actuation

    /// Per-key actuation, read from the keyboard's EEPROM.
    public func readActuation() throws -> [ActuationSetting] {
        guard model.supportsActuation else { throw NIZError.unsupportedFeature("per-key actuation") }
        let bytes = try readBlock(command: NIZProtocol.readActuation, marker: NIZProtocol.actuationRecord,
                                  end: NIZProtocol.actuationCommit, what: "reading actuation")
        guard bytes.count >= model.keyCount * 3 else {
            throw NIZError.protocolError("actuation block is \(bytes.count) bytes")
        }
        return (0..<model.keyCount).map {
            ActuationSetting(press: bytes[$0 * 3], release: bytes[$0 * 3 + 1], sensitivity: bytes[$0 * 3 + 2])
        }
    }

    /// Writes per-key actuation and reads it back. Every value is checked against the limits
    /// for the keyboard's firmware before anything is written. The keyboard stores the block
    /// only when the last chunk arrives, so an interrupted upload changes nothing.
    public func writeActuation(_ settings: [ActuationSetting]) throws {
        guard model.supportsActuation else { throw NIZError.unsupportedFeature("per-key actuation") }
        guard settings.count == model.keyCount else {
            throw NIZError.protocolError("expected \(model.keyCount) actuation settings, got \(settings.count)")
        }
        let version = try firmwareVersion()
        guard let limits = model.actuationLimits(forFirmware: version) else {
            throw NIZError.unsupportedFeature("per-key actuation")
        }
        for (i, s) in settings.enumerated() {
            if let problem = limits.problem(with: s) {
                throw NIZError.protocolError("key \(i + 1): \(problem); nothing was written.")
            }
        }
        let bytes = settings.flatMap { [$0.press, $0.release, $0.sensitivity] }
        link.drain()
        try link.send(NIZProtocol.command(NIZProtocol.actuationBegin))
        // The chunks go back to back: any other command in between would overwrite the
        // firmware's staging buffer.
        var offset = 0
        while offset < bytes.count {
            let n = min(NIZProtocol.actuationChunk, bytes.count - offset)
            var p = [UInt8](repeating: 0, count: 64)
            p[1] = NIZProtocol.actuationRecord
            p[2] = UInt8(n)
            p.replaceSubrange(3..<(3 + n), with: bytes[offset..<(offset + n)])
            try link.send(p)
            offset += n
        }
        Thread.sleep(forTimeInterval: 0.2)   // the last chunk writes the EEPROM
        try link.send([UInt8](repeating: NIZProtocol.actuationCommit, count: 64))
        Thread.sleep(forTimeInterval: 0.2)
        let back = try readActuation()
        guard back == settings else {
            throw NIZError.protocolError("actuation was written, but reading it back gave different values")
        }
    }

    // MARK: - Calibration

    /// The calibration tables. Reading has no side effects on the stored calibration.
    public func readCalibration() throws -> CalibrationTables {
        guard let cells = model.calibrationCells else { throw NIZError.unsupportedFeature("calibration") }
        var tables: [[UInt8]] = []
        var reference: UInt16 = 0
        for t in UInt8(0)...2 {
            var result: ([UInt8], UInt16?)?
            for _ in 0..<2 where result == nil {
                result = try readCalibrationTable(t)
            }
            guard let (table, ref) = result else { throw NIZError.timeout("reading calibration table \(t)") }
            tables.append(table)
            if let ref { reference = ref }
        }
        let byKey = { (table: [UInt8]) in cells.map { table[$0] } }
        return CalibrationTables(baseline: byKey(tables[0]), thresholds: byKey(tables[1]), press: byKey(tables[2]),
                                 reference: reference, rawTables: tables)
    }

    /// One `DC t` dump: 15 rows of 6 cells, plus the reference for t = 0. Nil if incomplete.
    private func readCalibrationTable(_ t: UInt8) throws -> ([UInt8], UInt16?)? {
        link.drain()
        try link.send([0x00, NIZProtocol.readCalibration, t] + [UInt8](repeating: 0, count: 61))
        var rows: [Int: [UInt8]] = [:]
        var reference: UInt16?
        // The keyboard sends the frames at once, about 2 ms apart, with no end marker.
        while rows.count < 15 || (t == 0 && reference == nil) {
            guard let p = link.receive(timeout: 0.5) else { return nil }
            if p[1] == NIZProtocol.readCalibration, p[3] == t, (1...15).contains(Int(p[2])) {
                rows[Int(p[2])] = Array(p[4..<10])
            } else if p[1] == NIZProtocol.calibrationReference {
                reference = UInt16(p[2]) << 8 | UInt16(p[3])
            }
        }
        Thread.sleep(forTimeInterval: streamSettle)
        return ((1...15).flatMap { rows[$0]! }, reference)
    }

    /// Runs a calibration capture. Key scanning is switched off first, so keys pressed for the
    /// capture never reach the computer; after `holdTime` the keyboard measures (about 1.5 s),
    /// rewrites its calibration flash page and acknowledges; after `releaseTime` more, scanning
    /// is switched back on. Scanning is always switched back on, also when the capture fails.
    /// `phase` (called on the calling thread) tells the user when to press and release.
    ///
    /// A pressed capture replaces the stored value of every key held deep enough, and a half
    /// press stores a lower value. The factory values cannot be written back.
    public func calibrate(_ capture: CalibrationCapture, holdTime: TimeInterval = 0, releaseTime: TimeInterval = 0,
                          phase: ((CalibrationPhase) -> Void)? = nil) throws {
        guard model.supportsCalibration else { throw NIZError.unsupportedFeature("calibration") }
        let (op, ack): (UInt8, UInt8) = capture == .released
            ? (NIZProtocol.captureReleased, 0xDA) : (NIZProtocol.capturePressed, 0xDE)
        _ = try firmwareVersion()
        link.drain()
        try link.send([0x00, NIZProtocol.scanGate, 0x00] + [UInt8](repeating: 0, count: 61))
        defer {
            // Switch scanning back on whatever happened; the keys stay dead until then.
            try? link.send([0x00, NIZProtocol.scanGate, 0x01] + [UInt8](repeating: 0, count: 61))
            Thread.sleep(forTimeInterval: 0.2)
            phase?(.keysOn)
        }
        Thread.sleep(forTimeInterval: 0.2)
        phase?(.keysOff)
        Thread.sleep(forTimeInterval: holdTime)
        phase?(.measuring)
        try link.send(NIZProtocol.command(op))
        let deadline = Date().addingTimeInterval(captureTimeout)
        var acknowledged = false
        while !acknowledged, Date() < deadline {
            if let p = link.receive(timeout: 0.5), p.count >= 3, p[0] == 0, p[1] == ack, p[2] == ack {
                acknowledged = true
            }
        }
        guard acknowledged else { throw NIZError.timeout("calibration capture") }
        Thread.sleep(forTimeInterval: 1.0)   // the firmware finishes after the acknowledgement
        phase?(.measured)
        Thread.sleep(forTimeInterval: releaseTime)
    }

    // MARK: - Key travel

    /// How far key `position` is pressed now, in 28ths of its calibrated travel (0–28).
    public func keyTravel(position: Int) throws -> Int {
        guard model.supportsKeyTravel else { throw NIZError.unsupportedFeature("key travel") }
        guard (1...model.keyCount).contains(position) else {
            throw NIZError.protocolError("key position \(position) is outside 1–\(model.keyCount)")
        }
        link.drain()
        try link.send([0x00, NIZProtocol.keyTravel, UInt8(position), 0x00] + [UInt8](repeating: 0, count: 60))
        let deadline = Date().addingTimeInterval(replyTimeout)
        while Date() < deadline {
            guard let p = link.receive(timeout: max(0.01, deadline.timeIntervalSinceNow)) else { break }
            if p[1] == NIZProtocol.keyTravel, p[2] == UInt8(position) { return Int(p[3]) }
        }
        throw NIZError.timeout("reading key travel")
    }
}
