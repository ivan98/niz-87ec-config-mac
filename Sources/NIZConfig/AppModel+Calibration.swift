import Foundation
import NIZKit

extension AppModel {
    func readCalibration() {
        run("Reading calibration") { kb in try kb.readCalibration() } done: { self.calibration = $0 }
    }

    /// Runs a capture, then reads the tables back. The previous tables are kept so the pane
    /// can show which keys changed.
    func runCalibration(_ capture: CalibrationCapture, holdTime: TimeInterval, releaseTime: TimeInterval) {
        stopLiveTravel()
        let before = calibration
        calibrationPhase = nil
        run(capture == .released ? "Release calibration" : "Press calibration") { kb in
            defer { Task { @MainActor in self.calibrationPhase = nil } }
            try kb.calibrate(capture, holdTime: holdTime, releaseTime: releaseTime) { p in
                Task { @MainActor in self.calibrationPhase = p }
            }
            return try kb.readCalibration()
        } done: { (after: CalibrationTables) in
            self.previousCalibration = before
            self.lastCapture = capture
            self.calibration = after
            let changed = before.map { b in (0..<after.press.count).filter {
                capture == .released ? b.baseline[$0] != after.baseline[$0] : b.press[$0] != after.press[$0]
            }.count } ?? 0
            self.notice = capture == .released
                ? "Release calibration done; \(changed) baseline values changed."
                : "Press calibration done; \(changed) keys changed."
        }
    }

    /// Keys whose value changed in the last capture: (position, table name, old, new).
    var lastCaptureChanges: [(pos: Int, table: String, old: UInt8, new: UInt8)] {
        guard let b = previousCalibration, let a = calibration else { return [] }
        var out: [(Int, String, UInt8, UInt8)] = []
        for i in 0..<a.press.count {
            if b.press[i] != a.press[i] { out.append((i + 1, "press", b.press[i], a.press[i])) }
            if b.baseline[i] != a.baseline[i] { out.append((i + 1, "baseline", b.baseline[i], a.baseline[i])) }
        }
        return out
    }
}
