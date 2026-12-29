import SwiftUI

/// Settings › Appearance › App icon: every icon the app can have on the Home Screen, the one
/// picked ringed. iOS shows a pick at once and says so itself (`AppIconSwitch`).
struct AppIconView: View {
    @AppStorage(AppIcon.key) private var icon = AppIcon.byDefault
    /// Room for the longest word of a name: fewer in a row the larger the text.
    @ScaledMetric(relativeTo: .footnote) private var column: CGFloat = 72

    var body: some View {
        SettingsScreen(title: Text("App icon")) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: column), spacing: 12, alignment: .top)], spacing: 16) {
                ForEach(AppIcon.allCases) { choice in
                    AppIconTile(icon: choice, isSelected: choice == icon) { icon = choice }
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 4)
            GroupFootnote("Automatic is light or dark with your Home Screen. The others keep their colors, unless your Home Screen tints every icon or makes them clear.")
        }
    }
}

/// One icon with its name under it, the accent ring around the one picked.
private struct AppIconTile: View {
    let icon: AppIcon
    let isSelected: Bool
    let action: () -> Void

    private let size: CGFloat = 60
    /// The icon's own corner, as its picture is cut.
    private let radius: CGFloat = 13.4

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(icon.picture)
                    .resizable()
                    .frame(width: size, height: size)
                    // An icon in the page's own color still has an edge.
                    .overlay { RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.borderStrong, lineWidth: 1) }
                    .padding(4)
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: radius + 4, style: .continuous).strokeBorder(Color.accent, lineWidth: 2)
                        }
                    }
                Text(icon.name)
                    .miradorText(.footnote)
                    .foregroundStyle(isSelected ? Color.textPrimary : Color.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(icon.name))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}
