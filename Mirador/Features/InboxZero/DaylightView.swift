import SwiftUI

/// The sun or the moon over Inbox zero (`Daylight`), in the headline's place as on the Mac:
/// centred on `centerX`, at `highest` when it is at its highest and on `horizon` when it is
/// on it, clipped at the horizon. Each time it comes up it rises from under the horizon into
/// its place (already there with Reduce Motion).
struct DaylightView: View {
    let light: Daylight.Body
    /// How high it is: 0 on the horizon, 1 at its highest.
    let height: Double
    let centerX: CGFloat
    let highest: CGFloat
    let horizon: CGFloat

    /// Its size, in points: as the Mac's beside its headline (104 by 72), by iOS's display
    /// type (64).
    static let size: CGFloat = 92

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.distantFuture
    @State private var risen = false

    init(_ body: Daylight.Body, height: Double, centerX: CGFloat, highest: CGFloat, horizon: CGFloat) {
        light = body
        self.height = height
        self.centerX = centerX
        self.highest = highest
        self.horizon = horizon
    }

    var body: some View {
        TimelineView(.animation(paused: risen || reduceMotion)) { frame in
            let progress = reduceMotion || risen ? 1 : frame.date.timeIntervalSince(start) / Daylight.rise
            let size = Self.size
            // Its place by how high it is, and below the horizon (out of sight) before it rises.
            let place = horizon + (highest - horizon) * height
            let under = horizon + size / 2 + 48
            let y = under + (place - under) * Daylight.up(progress)
            DaylightDisc(light: light)
                .frame(width: size, height: size)
                .position(x: centerX, y: y)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .mask(alignment: .top) {
            Rectangle().frame(height: max(horizon, 0))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            risen = false
            // After the sky comes up, as on the Mac.
            start = .now + 0.5
        }
        .task {
            try? await Task.sleep(for: .seconds(0.5 + Daylight.rise))
            risen = true
        }
    }
}

/// The sun's or the moon's disc, at `DaylightView.size`: on Inbox zero and in its picture in
/// Settings › Appearance.
struct DaylightDisc: View {
    let light: Daylight.Body

    var body: some View {
        switch light {
        case .sun:
            Circle().fill(Color.sun)
        case .moon:
            ZStack {
                Circle().fill(Color.textPrimary.opacity(0.035))
                // The kit's crescent at the disc's size (not `Icon`'s, which follows the
                // text size).
                Image(MiradorIcon.crescent.rawValue)
                    .resizable()
                    .renderingMode(.template)
                    .foregroundStyle(Color.textPrimary)
            }
        }
    }
}
