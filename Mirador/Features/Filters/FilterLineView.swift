import MiradorCore
import SwiftUI

/// A line of what a filter looks for: what it looks at and how it compares, its values as tags
/// with "or" between them, and the field that adds one. Under a line made from a mail, what the
/// mail offers: its sender's domain, its subject's words. "and" sits on the hairline between
/// two lines; "or" where one of them is enough, and between exceptions.
struct FilterLineView: View {
    let form: FilterForm
    @Binding var line: FilterMatch.Line
    let isFirst: Bool
    @Binding var isFocused: Bool
    /// Under the values and the chips, room for half of the "and" pill.
    @ScaledMetric(relativeTo: .caption) private var chipsBottom: CGFloat = 12

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                if !line.kind.saysHow { label }
                how
                Spacer(minLength: 8)
                removeButton
            }
            if line.kind != .attachment {
                values
                    .padding(.trailing, 14)
                    .padding(.bottom, line.values.isEmpty ? 4 : 10)
            }
            unread
            suggestions
        }
        .padding(.leading, 16)
        .frame(minHeight: 50)
        .overlay(alignment: .top) {
            if !isFirst { divider }
        }
        .contentShape(.rect)
        .onTapGesture { if line.kind != .attachment { isFocused = true } }
        .animation(.smooth(duration: 0.2), value: line.values)
        .animation(.smooth(duration: 0.2), value: line.how)
    }

    private var label: some View {
        Text(verbatim: line.kind.name)
            .miradorText(.subheadMedium)
            .foregroundStyle(Color.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            // The field says it.
            .accessibilityHidden(true)
    }

    /// How the line compares, beside its label, or for a kind whose name says how, in place of
    /// it ("Has an attachment"): a tap lists the ways its kind has.
    private var how: some View {
        Menu {
            Picker(selection: Binding { line.how } set: { form.compare(line.id, $0) }) {
                ForEach(line.kind.hows, id: \.self) { Text(verbatim: line.kind.saysHow ? line.kind.name($0) : $0.name).tag($0) }
            } label: {
                Text(verbatim: line.kind.name)
            }
        } label: {
            HStack(spacing: 3) {
                Text(verbatim: line.kind.saysHow ? line.name : line.how.name)
                    .miradorText(line.kind.saysHow ? .subheadMedium : .subhead)
                    .multilineTextAlignment(.leading)
                Icon(.down, size: 14)
            }
            .foregroundStyle(Color.accent)
            .padding(.leading, line.kind.saysHow ? 0 : 6)
            .padding(.trailing, 6)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .menuOrder(.fixed)
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: line.name))
    }

    private var removeButton: some View {
        Button { form.remove(line.id) } label: {
            Icon(.x, size: 14)
                .foregroundStyle(Color.textTertiary)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Remove \(line.kind.name(line.how))"))
    }

    private var divider: some View {
        Rectangle().fill(Color.borderSubtle)
            .frame(height: 1)
            .overlay {
                Group {
                    if form.match.any || line.isException {
                        Text("or", comment: "Between two values of a filter's field: either is enough.")
                    } else {
                        Text("and", comment: "Between two lines of a filter: both are needed.")
                    }
                }
                .miradorText(.caption)
                .foregroundStyle(Color.textTertiary)
                .fixedSize()
                .padding(.horizontal, 8)
                .padding(.vertical, 1)
                .background(Color.surfaceRaised, in: .capsule)
                .overlay { Capsule().strokeBorder(Color.borderSubtle) }
            }
            .padding(.leading, -16)
    }

    /// What is wrong with its pattern.
    @ViewBuilder
    private var unread: some View {
        if let bad = form.badPattern, line.how.plain == .pattern, line.all.contains(bad.pattern) {
            Text("This pattern can’t be read: \(bad.why).", comment: "Under a filter's regular expression: what is wrong with it, in English.")
                .miradorText(.footnote)
                .foregroundStyle(Color.accentRose)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.trailing, 14)
                .padding(.bottom, chipsBottom)
                .id(Problem(line: line.id))
        }
    }

    /// What is wrong with a line's pattern, for the page to scroll to.
    struct Problem: Hashable {
        let line: FilterMatch.Line.ID
    }

    // MARK: Values

    private var values: some View {
        FlowLayout(spacing: 6, lineSpacing: 6) {
            ForEach(Array(line.values.enumerated()), id: \.element) { index, value in
                if index > 0 {
                    Text("or", comment: "Between two values of a filter's field: either is enough.")
                        .miradorText(.footnote)
                        .foregroundStyle(Color.textTertiary)
                }
                FilterTag(value: value) { line.values.removeAll { $0 == value } }
            }
            field
        }
    }

    private var field: some View {
        HStack(spacing: 4) {
            FilterTextField(
                text: $line.typed, isFocused: $isFocused, label: line.kind.name(line.how), prompt: prompt,
                submit: submit, deleteBack: { if !line.values.isEmpty { line.values.removeLast() } }
            )
            .frame(minWidth: 96, minHeight: 44)
            .onChange(of: line.typed) {
                if line.endsValue { line.keep() }
            }
            if !line.typed.trimmingCharacters(in: .whitespaces).isEmpty {
                Button { line.keep() } label: {
                    Icon(.plus, size: 16)
                        .foregroundStyle(Color.onAccent)
                        .frame(width: 32, height: 32)
                        .background(Color.accent, in: .circle)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Add another"))
            }
        }
    }

    private var prompt: String {
        if !line.values.isEmpty { return String(localized: "Add another") }
        return switch (line.how.plain, line.kind) {
        case (.pattern, _): String(localized: "Like invoice #\\d+", comment: "In a filter's empty field for a regular expression: an example.")
        case (.at, _): String(localized: "company.com", comment: "In a filter's empty field for a domain: an example.")
        case (_, .from), (_, .to), (_, .cc), (_, .recipient): String(localized: "Name, address or domain")
        case (_, .words): String(localized: "Words or search terms", comment: "In a filter's empty Has the words field.")
        case (_, .subject) where !line.isException && !line.how.isNot: String(localized: "Any")
        default: String(localized: "Words, like invoice", comment: "In a filter's empty field for text: an example.")
        }
    }

    /// Return adds what is typed and stays for the next; with nothing typed, it is done.
    private func submit() {
        if line.typed.trimmingCharacters(in: .whitespaces).isEmpty { isFocused = false } else { line.keep() }
    }

    // MARK: From a mail

    @ViewBuilder
    private var suggestions: some View {
        if form.isSuggested(line) {
            if line.kind == .from, let domain = form.domain {
                FlowLayout(spacing: 8, lineSpacing: 8) {
                    FilterChip(title: Text("Anyone at \(domain)"), isOn: form.hasDomain(line)) { form.toggleDomain(in: line.id) }
                    Color.clear.frame(width: 0, height: 0)
                }
                .padding(.trailing, 14)
                .padding(.bottom, chipsBottom)
            } else if line.kind == .subject, !form.subject.isEmpty {
                subjectWords
            }
        }
    }

    private var subjectWords: some View {
        let picked = form.subject.picked(in: line.values)
        return VStack(alignment: .leading, spacing: 8) {
            FlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(Array(form.subject.words.enumerated()), id: \.offset) { index, word in
                    FilterChip(title: Text(verbatim: word), isOn: picked?.contains(index) == true) { form.tapWord(index, in: line.id) }
                }
                Color.clear.frame(width: 0, height: 0)
            }
            Group {
                if line.values.isEmpty {
                    Text("Tap a word to only match mail with it in the subject.")
                } else {
                    Text("Only mail with \(FilterWords.either(line.values)) in its subject.")
                }
            }
            .miradorText(.footnote)
            .foregroundStyle(Color.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.trailing, 14)
        .padding(.bottom, chipsBottom)
    }
}

/// A value of a filter's line, which a tap takes out.
private struct FilterTag: View {
    let value: String
    let remove: () -> Void

    var body: some View {
        Button(action: remove) {
            HStack(spacing: 6) {
                Text(verbatim: value)
                    .miradorText(.subheadMedium)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Icon(.x, size: 12)
            }
            .foregroundStyle(Color.accent)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .frame(minHeight: 32)
            .background(Color.surfaceSelected, in: .rect(cornerRadius: 9))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Remove \(value)"))
    }
}

/// Something the mail offers to look for: on once it is in the line.
struct FilterChip: View {
    let title: Text
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            title
                .miradorText(.subhead)
                .foregroundStyle(isOn ? Color.accent : Color.textPrimary)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .frame(minHeight: 32)
                .background(isOn ? Color.surfaceSelected : .clear, in: .rect(cornerRadius: 9))
                .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(isOn ? Color.accent.opacity(0.45) : Color.borderSubtle) }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
