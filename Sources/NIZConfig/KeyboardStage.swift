import NIZKit
import SwiftUI

/// The left side of every pane: the keyboard with the same fixed slots above and below it,
/// so the keyboard does not move when the user switches tabs or sub-tabs.
///
/// From top to bottom:
/// - a control row (a segmented picker, or empty) of fixed height;
/// - on boards with fixed trigger points, a slot as tall as the trigger-mode banner, which
///   shows the banner only when `showsBanner` is true;
/// - the keyboard;
/// - a footer of at least `footerHeight`, top-aligned.
struct KeyboardStage<Controls: View, Keyboard: View, Footer: View>: View {
    @Bindable var model: AppModel
    var showsBanner = false
    @ViewBuilder var controls: () -> Controls
    @ViewBuilder var keyboard: () -> Keyboard
    @ViewBuilder var footer: () -> Footer
    @Environment(\.keyboardModel) private var board

    /// Height of the control row; fits a regular segmented picker.
    static var controlsHeight: CGFloat { 24 }
    /// Room for the longest footer (three lines of callout text).
    static var footerHeight: CGFloat { 72 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 0) {
                controls()
                Spacer(minLength: 0)
            }
            .frame(height: Self.controlsHeight)
            if board.fixedTriggerPoints != nil {
                // The hidden copy holds the banner's height at the current width and mode.
                ZStack(alignment: .top) {
                    TriggerModeBanner(model: model).hidden()
                    if showsBanner { TriggerModeBanner(model: model) }
                }
            }
            keyboard()
            VStack(alignment: .leading, spacing: 8) {
                footer()
            }
            .frame(maxWidth: .infinity, minHeight: Self.footerHeight, alignment: .topLeading)
        }
        .padding()
        .frame(minWidth: 640, maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

extension KeyboardStage where Controls == EmptyView {
    init(model: AppModel, showsBanner: Bool = false,
         @ViewBuilder keyboard: @escaping () -> Keyboard, @ViewBuilder footer: @escaping () -> Footer) {
        self.init(model: model, showsBanner: showsBanner, controls: { EmptyView() }, keyboard: keyboard, footer: footer)
    }
}

/// Width of the inspector beside the keyboard. Shared so the keyboard is the same size in
/// every tab.
extension View {
    func inspectorColumn() -> some View {
        frame(minWidth: 300, idealWidth: 340, maxWidth: 420, maxHeight: .infinity)
    }
}
