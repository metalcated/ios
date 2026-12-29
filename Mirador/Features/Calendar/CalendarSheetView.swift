import MiradorCore
import SwiftUI

/// What the calendar opens over whatever is on screen, the calendar or the mail (a reminder
/// tapped, an invitation): an event, its editor, or the calendars. One sheet for what follows
/// on another: from an event to its editor only the page changes. It shows its own alerts (the
/// root's cannot show over it).
struct CalendarSheetView: View {
    @Environment(AppModel.self) private var app
    /// The page last open, kept while the sheet goes down after it closed.
    @State private var last: CalendarSheet?
    @State private var asksToDiscard = false

    private var sheet: CalendarSheet? { app.calendar.sheet ?? last }

    private var form: EventForm? {
        guard case .edit(let form) = sheet else { return nil }
        return form
    }

    var body: some View {
        @Bindable var app = app
        Group {
            switch sheet {
            case .event(let row, let details):
                EventPage(row: row, details: details, close: close)
            case .edit(let form):
                EventEditor(form: form, close: close).id(form.id)
            case .calendars:
                CalendarsPage(close: close)
            case nil:
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .presentationBackground(Color.surfaceRaised)
        .presentationDragIndicator(.visible)
        // What is written goes only with a yes: the X asks. And adding a calendar is left only
        // by its own button, as adding an account is.
        .interactiveDismissDisabled(form?.isChanged == true || app.calendar.adding != nil)
        .onChange(of: app.calendar.sheet, initial: true) { _, open in
            if let open { last = open }
        }
        .alert("Discard your changes?", isPresented: $asksToDiscard) {
            Button("Discard", role: .destructive) { app.calendar.sheet = nil }
            Button("Keep editing", role: .cancel) {}
        } message: {
            Text("What you wrote in this event is not saved.")
        }
        .alert(app.alert?.title ?? "", isPresented: $app.showsAlert, presenting: app.alert) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(verbatim: error.message)
        }
    }

    private func close() {
        if form?.isChanged == true { asksToDiscard = true } else { app.calendar.sheet = nil }
    }
}

/// A calendar page's bar: Close or Back, the title in the middle, and what the page can do on
/// the right.
struct CalendarPageBar<Trailing: View>: View {
    let title: Text
    let leading: SheetNavBar.Leading
    let action: () -> Void
    let trailing: Trailing
    /// What is kept free beside the title: two buttons, or the one that is on every page.
    let titleInset: CGFloat

    init(
        _ title: Text, leading: SheetNavBar.Leading = .close, titleInset: CGFloat = 104, action: @escaping () -> Void,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.leading = leading
        self.titleInset = titleInset
        self.action = action
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 8) {
            GlassIconButton(icon: leading.icon, label: leading.label, action: action)
            Spacer(minLength: 0)
            trailing.frame(minWidth: 44, minHeight: 44)
        }
        // Centred on the sheet, whatever is beside it.
        .overlay {
            title
                .miradorText(.headline)
                .foregroundStyle(Color.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, titleInset)
                .accessibilityAddTraits(.isHeader)
        }
        // Its height is the buttons': beyond this the title is cut and the icons leave their circles.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }
}

extension CalendarPageBar where Trailing == EmptyView {
    init(_ title: Text, leading: SheetNavBar.Leading = .close, action: @escaping () -> Void) {
        self.init(title, leading: leading, titleInset: 52, action: action) { EmptyView() }
    }
}

/// A calendar page under its bar: its cards, one under the other.
struct CalendarPageScroll<Content: View>: View {
    var spacing: CGFloat = 14
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) { content }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
    }
}

/// A line of an event: its glyph, then what it says; a button where it opens something.
struct EventFact<Content: View>: View {
    let icon: MiradorIcon
    var tint = Color.textSecondary
    var divider = true
    var open: (() -> Void)?
    @ViewBuilder let content: Content

    var body: some View {
        Group {
            if let open {
                Button(action: open) { row }.buttonStyle(.plain)
            } else {
                row.accessibilityElement(children: .combine)
            }
        }
        .overlay(alignment: .top) {
            if divider { Divider().overlay(Color.borderSubtle) }
        }
    }

    private var row: some View {
        HStack(alignment: .top, spacing: 12) {
            Icon(icon).foregroundStyle(tint).padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) { content }
                .miradorText(.body)
                .foregroundStyle(Color.textPrimary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 48)
        .contentShape(.rect)
    }
}

/// What a line adds under what it says.
struct EventNote: View {
    let text: Text

    init(_ text: LocalizedStringKey) { self.text = Text(text) }
    init(verbatim text: String) { self.text = Text(verbatim: text) }

    var body: some View {
        text.miradorText(.subhead).foregroundStyle(Color.textSecondary)
    }
}

/// A row that picks from a menu: the value on the right, as long as it needs to be.
struct CalendarMenuRow<Value: Hashable>: View {
    let title: LocalizedStringKey
    var icon: MiradorIcon?
    var divider = true
    @Binding var selection: Value
    let options: [Value]
    let label: (Value) -> String
    /// What the row says instead of the picked one's own words.
    var value: String?

    var body: some View {
        Menu {
            Picker(selection: $selection) {
                ForEach(options, id: \.self) { option in
                    Text(verbatim: label(option)).tag(option)
                }
            } label: {
                Text(title)
            }
        } label: {
            HStack(spacing: 12) {
                if let icon { Icon(icon).foregroundStyle(Color.accent) }
                Text(title)
                    .miradorText(.body)
                    .foregroundStyle(Color.textPrimary)
                    .fixedSize(horizontal: true, vertical: false)
                Text(verbatim: value ?? label(selection))
                    .miradorText(.subhead)
                    .foregroundStyle(Color.textTertiary)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                Icon(.updown, size: 16).foregroundStyle(Color.textFaint)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .frame(minHeight: 50)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) {
            if divider { Divider().overlay(Color.borderSubtle) }
        }
        .accessibilityElement(children: .combine)
    }
}
