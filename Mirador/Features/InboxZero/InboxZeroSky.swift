import SwiftUI

/// Inbox zero's sky over the list's own colour, as the screen and its picture in Settings ›
/// Appearance draw it: the Figma frame's stars at `artwork`, as bright as `night` lets them
/// (`InboxZeroLook.starlight`), and the iPad's horizon, a hairline across it.
struct InboxZeroSky: View {
    /// Where the stars' artwork is drawn, in this view's points.
    let artwork: CGRect
    /// The horizon line; nil where the frame has none (the iPhone's).
    var horizon: CGRect?
    var night: Double = 1

    var body: some View {
        ZStack {
            // They fade as the sun climbs.
            Image(.auroraStars)
                .resizable()
                .frame(width: artwork.width, height: artwork.height)
                .position(x: artwork.midX, y: artwork.midY)
                .opacity(night)
            if let horizon {
                Color.horizon
                    .frame(width: horizon.width, height: horizon.height)
                    .position(x: horizon.midX, y: horizon.midY)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Classic's headline (`InboxZeroLook.classic`): "Inbox zero." in Instrument Serif, its
/// tail in the italic, on one line.
struct ClassicHeadline: View {
    var body: some View {
        Text("Inbox \(Text("zero.").font(MiradorTextStyle.displayItalic.font))")
            .miradorText(.display)
            .foregroundStyle(Color.textPrimary)
            .minimumScaleFactor(0.6)
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
    }
}
