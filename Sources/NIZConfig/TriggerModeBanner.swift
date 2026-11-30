import NIZKit
import SwiftUI

/// The trigger mode (Fn + F8) as the keyboard's threshold table tells it, with what it means
/// for the per-key actuation settings. The mode itself cannot be read or set over USB.
struct TriggerModeBanner: View {
    @Bindable var model: AppModel
    @Environment(\.keyboardModel) private var board

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.semibold)
                Text(detail).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("Check") { model.readCalibration() }
                .help("Read the mode again, e.g. after pressing Fn + F8")
                .disabled(!model.isConnected || model.busy != nil)
        }
        .padding(10)
        .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }

    private var mode: TriggerModeGuess? {
        model.calibration.map { board.triggerMode(from: $0) }
    }

    private var title: String {
        switch mode {
        case .low(let p)?: return "Low trigger: every key fires at \(p)/28"
        case .highOrRapid(let p)?: return "High trigger (every key at \(p)/28) or rapid trigger"
        case .unknown?: return "Trigger mode unknown"
        case nil: return "Trigger mode not read yet"
        }
    }

    private var detail: String {
        switch mode {
        case .low?:
            return "The per-key press point, release limit and sensitivity are stored but not used in this mode. Fn + F8 cycles high → low → rapid trigger; click Check after changing it."
        case .highOrRapid?:
            return "The keyboard reports the same table for both. In high trigger the per-key settings are not used; in rapid trigger they are. Fn + F8 cycles high → low → rapid trigger; click Check after changing it."
        case .unknown?:
            return "The keyboard's threshold table matches no known mode. Click Check to read it again."
        case nil:
            return "Click Check to read it from the keyboard."
        }
    }

    private var icon: String {
        switch mode {
        case .low?: return "tortoise.fill"
        case .highOrRapid?: return "hare.fill"
        default: return "questionmark.circle"
        }
    }

    private var color: Color {
        switch mode {
        case .low?: return .blue
        case .highOrRapid?: return .purple
        default: return .secondary
        }
    }
}
