import SwiftUI

/// The kit’s Field Row: a labelled text field in a grouped card. The label is 96 wide (wider, up to 150, when a label in the card needs it, so it stays on one line) in
/// Subhead; the value is Body, its placeholder faint; an optional accessory (the eye that
/// shows a password) at the end. A hairline above every row but the first. The label is over
/// the value where beside it would leave no room: at the accessibility text sizes, or for a
/// value that is always long (`stacked`).
struct FieldRow<Field: View, Accessory: View>: View {
    let label: LocalizedStringKey
    let divider: Bool
    let stacked: Bool
    let field: Field
    let accessory: Accessory

    init(
        _ label: LocalizedStringKey, divider: Bool, stacked: Bool = false, @ViewBuilder field: () -> Field,
        @ViewBuilder accessory: () -> Accessory = { EmptyView() }
    ) {
        self.label = label
        self.divider = divider
        self.stacked = stacked
        self.field = field()
        self.accessory = accessory()
    }

    @ScaledMetric(relativeTo: .subheadline) private var labelWidth: CGFloat = 96
    /// The widest a label column grows to fit a longer label (App password, or a longer
    /// word in another language), before it wraps.
    @ScaledMetric(relativeTo: .subheadline) private var widestLabel: CGFloat = 150
    /// The widest label in the card, on one line: every row's field starts at the same place.
    @Environment(\.fieldLabelWidth) private var cardLabelWidth
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacks = stacked || dynamicTypeSize.isAccessibilitySize
        let layout = stacks ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Text(label)
                .miradorText(.subhead)
                .foregroundStyle(Color.textTertiary)
                .frame(width: stacks ? nil : min(max(labelWidth, cardLabelWidth), widestLabel), alignment: .leading)
                .background(alignment: .leading) {
                    // The label's width on one line, for the card to line its rows up by.
                    Text(label)
                        .miradorText(.subhead)
                        .fixedSize()
                        .hidden()
                        .background(GeometryReader { proxy in
                            Color.clear.preference(key: FieldLabelWidthKey.self, value: proxy.size.width)
                        })
                }
                .accessibilityHidden(true)
            HStack(spacing: 12) {
                field
                    .miradorText(.body)
                    .foregroundStyle(Color.textPrimary)
                    .tint(Color.accent)
                    .frame(maxWidth: .infinity, alignment: .leading)
                accessory
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .overlay(alignment: .top) {
            if divider { Divider().overlay(Color.borderSubtle) }
        }
    }
}

/// The widest of a card's field labels, on one line.
struct FieldLabelWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

extension EnvironmentValues {
    /// The widest field label in the `GroupCard` around, so its rows line up.
    @Entry var fieldLabelWidth: CGFloat = 0
}

extension Text {
    /// A field's placeholder, in the kit's faint text.
    static func fieldPrompt(_ text: LocalizedStringKey) -> Text {
        Text(text).foregroundStyle(Color.textFaint)
    }

    static func fieldPrompt(verbatim text: String) -> Text {
        Text(verbatim: text).foregroundStyle(Color.textFaint)
    }
}
