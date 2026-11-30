import Foundation
import NIZKit

extension AppModel {
    /// Polls the key travel of `positions` about ten times a second until stopped. Each poll
    /// is skipped while another keyboard operation runs.
    func startLiveTravel(positions: @escaping @MainActor () -> [Int]) {
        stopLiveTravel()
        liveTravelOn = true
        travelTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pollTravel(positions()) }
        }
    }

    func stopLiveTravel() {
        travelTimer?.invalidate()
        travelTimer = nil
        liveTravelOn = false
        travel = [:]
    }

    private func pollTravel(_ positions: [Int]) {
        guard busy == nil, !travelInFlight, let kb = keyboard, kb.model.supportsKeyTravel, !positions.isEmpty else { return }
        travelInFlight = true
        io.async {
            var values: [Int: Int] = [:]
            var failure: String?
            for p in positions {
                do { values[p] = try kb.keyTravel(position: p) } catch {
                    failure = error.localizedDescription
                    break
                }
            }
            Task { @MainActor in
                self.travelInFlight = false
                guard self.liveTravelOn else { return }
                if let failure {
                    self.stopLiveTravel()
                    self.lastError = failure
                } else {
                    self.travel = values
                    for (p, v) in values { self.travelMax[p] = max(self.travelMax[p] ?? 0, v) }
                }
            }
        }
    }

    // MARK: - Editing

    /// Limits for the connected keyboard's firmware.
    var actuationLimits: ActuationLimits? { board.actuationLimits(forFirmware: firmware) }

    var actuationDirty: Bool {
        guard let a = actuation, let d = deviceActuation else { return false }
        return a != d
    }

    /// Settings the firmware would not accept; writing is blocked while there are any.
    var actuationProblems: [String] {
        guard let a = actuation, let limits = actuationLimits else { return [] }
        return a.enumerated().compactMap { i, s in
            limits.problem(with: s).map { "\(keyName(i + 1)): \($0)" }
        }
    }

    /// Keys whose press point lies deeper than live travel has ever seen them go: they may
    /// never actuate in rapid-trigger mode.
    var actuationWarnings: [String] {
        guard let a = actuation else { return [] }
        return a.enumerated().compactMap { i, s in
            guard let seen = travelMax[i + 1], seen > 0, Int(s.press) > seen else { return nil }
            return "\(keyName(i + 1)): press point \(s.press) is deeper than its deepest press seen (\(seen)/28)."
        }
    }

    func keyName(_ pos: Int) -> String {
        board.keyCodes.label(board.defaultCode(forPosition: pos))
    }

    /// Changes one field of the given keys.
    func setActuation(_ positions: Set<Int>, _ change: (inout ActuationSetting) -> Void) {
        guard var a = actuation else { return }
        for p in positions where p >= 1 && p <= a.count { change(&a[p - 1]) }
        actuation = a
    }

    func revertActuation() {
        actuation = deviceActuation
    }

    func loadDefaultActuation() {
        guard let d = board.actuationDefault(forFirmware: firmware) else { return }
        actuation = Array(repeating: d, count: board.keyCount)
    }

    func writeActuation() {
        guard let settings = actuation, actuationProblems.isEmpty else { return }
        stopLiveTravel()
        run("Writing actuation") { kb in
            try kb.writeActuation(settings)   // checks limits, writes, reads back and compares
            return try kb.readActuation()
        } done: { (back: [ActuationSetting]) in
            self.deviceActuation = back
            self.actuation = back
            self.notice = "Actuation written and verified."
        }
    }

    /// The trigger mode as the keyboard's threshold table shows it, if read.
    var triggerMode: TriggerModeGuess? {
        calibration.map { board.triggerMode(from: $0) }
    }
}
