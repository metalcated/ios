import SwiftUI

/// The kit's iPad/Compose Button: the brand's colour, 44 pt, with the compose glyph, in
/// the list column's bar. Larger, at the phone's foot, where the calendar's writes an event.
struct ComposeButton: View {
    var size = GlassIconButton.size
    var glyphSize: CGFloat = 20
    var writesEvent = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Icon(writesEvent ? .plus : .compose, size: glyphSize)
                .foregroundStyle(Color.onAccent)
                .frame(width: size, height: size)
                .background(.brandButton, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(writesEvent ? Text("New event") : Text("Compose"))
    }
}
