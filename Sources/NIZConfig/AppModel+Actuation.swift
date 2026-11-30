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
                }
            }
        }
    }
}
