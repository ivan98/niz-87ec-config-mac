import NIZKit
import SwiftUI

/// The board the views draw and edit: the connected keyboard's model, or the first
/// supported model while nothing is connected. Set once at the root of the window.
private struct KeyboardModelKey: EnvironmentKey {
    static let defaultValue: KeyboardModel = KeyboardModel.all[0]
}

extension EnvironmentValues {
    var keyboardModel: KeyboardModel {
        get { self[KeyboardModelKey.self] }
        set { self[KeyboardModelKey.self] = newValue }
    }
}
