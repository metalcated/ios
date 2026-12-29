import SwiftUI

/// The kit's List Row, for a notice in a grouped card: a 20pt icon and Subhead text that
/// wraps, and a link under it when there is more to read. A hairline above every row but
/// the first.
struct NoticeRow: View {
    let icon: MiradorIcon
    let iconColor: Color
    let text: Text
    var textColor = Color.textPrimary
    var divider = false
    /// Spins the icon (the loader).
    var spins = false
    /// A link under the text: its short title ("How?"), what it opens in full for VoiceOver,
    /// and where it goes (in the browser).
    var link: (title: LocalizedStringKey, label: LocalizedStringKey, url: URL)?
    /// Another beside it, or under it where they are too long for that.
    var more: (title: LocalizedStringKey, label: LocalizedStringKey, url: URL)?

    @State private var angle = Angle.zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: spins ? .center : .top, spacing: 12) {
            Icon(icon)
                .foregroundStyle(iconColor)
                .rotationEffect(angle)
                .onAppear {
                    guard spins, !reduceMotion else { return }
                    withAnimation(.linear(duration: 1).repeatForever(autoreverses: false)) { angle = .degrees(360) }
                }
            VStack(alignment: .leading, spacing: 0) {
                text
                    .miradorText(.subhead)
                    .foregroundStyle(textColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                if let link {
                    if let more {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 20) {
                                target(link)
                                target(more)
                            }
                            VStack(alignment: .leading, spacing: 14) {
                                target(link)
                                target(more)
                            }
                        }
                    } else {
                        target(link)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .frame(minHeight: 50)
        .overlay(alignment: .top) {
            if divider { Divider().overlay(Color.borderSubtle) }
        }
        // The link stays its own element, so VoiceOver can open it.
        .accessibilityElement(children: link == nil ? .combine : .contain)
    }

    private func target(_ link: (title: LocalizedStringKey, label: LocalizedStringKey, url: URL)) -> some View {
        Link(destination: link.url) {
            Text(link.title)
                .miradorText(.subheadMedium)
                .foregroundStyle(Color.accent)
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // A 44pt target over the row's padding, as the text's next line.
        .padding(.vertical, -10)
        .padding(.top, 6)
        .accessibilityLabel(Text(link.label))
    }
}
