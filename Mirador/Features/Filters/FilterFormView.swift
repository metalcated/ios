import Accessibility
import MiradorCore
import SwiftUI

/// A filter's page: what new mail must match, line by line, what leaves it alone, how much
/// mail that catches now, what is done to it, and the button that saves it. The same for a new
/// filter, one made from a mail and one being changed (`FilterForm`).
struct FilterFormView: View {
    @Bindable var form: FilterForm
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    /// The line being typed in.
    @State private var focused: FilterMatch.Line.ID?
    @State private var isPicking = false
    /// How many times saving was refused: each one is said and scrolled to, the same or not.
    @State private var refusals = 0

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(spacing: 8) {
                    SectionHeader("When new mail matches")
                        .textCase(.uppercase)
                        .id(Part.match)
                    if form.match.wanted.count > 1 { anyOrAll }
                    lines(form.match.wanted)
                    offers
                    if !form.match.exceptions.isEmpty {
                        SectionHeader("Except if")
                            .textCase(.uppercase)
                        lines(form.match.exceptions)
                    }
                    pills
                    refusal(in: .match)
                    count
                    SectionHeader("Do this")
                        .textCase(.uppercase)
                        .id(Part.action)
                    FilterActionsCard(form: form) { isPicking = true }
                    refusal(in: .action)
                    if let filter = form.original { delete(filter) }
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: refusals) {
                guard let refusal = form.refusal else { return }
                AccessibilityNotification.Announcement(refusal.text).post()
                withAnimation(.smooth(duration: 0.3)) { scroll.scrollTo(Part(refusal), anchor: .top) }
            }
            // Over an iPad's keyboard there is room for a line: what is wrong with the pattern
            // being written comes in sight, once it is there.
            .onChange(of: form.badPattern?.pattern) {
                guard form.badPattern != nil, let focused else { return }
                Task { withAnimation(.smooth(duration: 0.3)) { scroll.scrollTo(FilterLineView.Problem(line: focused)) } }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { foot }
        .background(Color.surfaceRaised)
        .animation(.smooth(duration: 0.25), value: form.match.lines.map(\.id))
        .animation(.smooth(duration: 0.25), value: form.refusal)
        .animation(.smooth(duration: 0.25), value: form.count)
        .animation(.smooth(duration: 0.25), value: form.fits)
        .animation(.smooth(duration: 0.25), value: form.badPattern?.why)
        .animation(.smooth(duration: 0.25), value: form.offers)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                NavTitle(title: title, subtitle: app.accounts.count > 1 ? app.account(form.account).map { Text(verbatim: $0.name) } : nil)
            }
        }
        .task(id: form.kept) { await app.countMatches(form) }
        .task { await app.loadOffers(form) }
        .onAppear {
            if form.isNew, !form.isFromMail, form.kept.isEmpty { focused = form.match.lines.first?.id }
        }
        .sheet(isPresented: $isPicking) { FilterPlacesSheet(form: form) }
        // Of the sheet it is in, its own or Settings: what is written is not lost to a pull or
        // a tap beside it.
        .interactiveDismissDisabled(form.isChanged)
        // Its account was removed or turned off meanwhile.
        .onChange(of: app.accounts.contains { $0.id == form.account }) { _, isThere in
            if !isThere { dismiss() }
        }
    }

    private var title: Text { form.isNew ? Text("New filter") : Text("Edit filter") }

    // MARK: What it looks for

    private var anyOrAll: some View {
        Picker(selection: $form.match.any) {
            Text("All of these", comment: "A filter's page: every condition must match.").tag(false)
            Text("Any of these", comment: "A filter's page: one condition is enough.").tag(true)
        } label: {
            EmptyView()
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .padding(.bottom, 2)
    }

    @ViewBuilder
    private func lines(_ lines: [FilterMatch.Line]) -> some View {
        if !lines.isEmpty {
            GroupCard {
                ForEach(lines) { line in
                    FilterLineView(
                        form: form, line: binding(line), isFirst: line.id == lines.first?.id,
                        isFocused: Binding { focused == line.id } set: { isOn in
                            if isOn { focused = line.id } else if focused == line.id { focused = nil }
                        }
                    )
                }
            }
        }
    }

    /// The line in the form, found by its id: one that was taken out stays as it was.
    private func binding(_ line: FilterMatch.Line) -> Binding<FilterMatch.Line> {
        Binding {
            form.match.lines.first { $0.id == line.id } ?? line
        } set: { new in
            if let index = form.match.lines.firstIndex(where: { $0.id == line.id }) { form.match.lines[index] = new }
        }
    }

    /// What else the engine offers for mail like the one it is made from: a tag before its
    /// subject, subjects like it, the address it came to.
    @ViewBuilder
    private var offers: some View {
        if !form.offers.isEmpty {
            FlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(form.offers, id: \.self) { offered in
                    FilterChip(title: title(of: offered), isOn: form.takes(offered)) { form.toggle(offered) }
                }
                Color.clear.frame(width: 0, height: 0)
            }
            .padding(.top, 2)
        }
    }

    private func title(of offered: SuggestedCondition) -> Text {
        let value = offered.condition.values.first ?? ""
        return switch offered.offer {
        case .subjectLike: Text("Subjects like this one", comment: "A filter made from a mail: a chip that matches its subject with any other numbers in it.")
        case .sentTo: Text("Sent to \(value)", comment: "A filter made from a mail: a chip that matches the user's address it came to.")
        default: Text(verbatim: value)
        }
    }

    /// Adds what mail must match, or what leaves it alone: each lists what a line can look at.
    private var pills: some View {
        FlowLayout(spacing: 8, lineSpacing: 8) {
            FilterAddPill(title: Text("Add condition"), kinds: form.addable()) { add($0) }
            FilterAddPill(title: Text("Add exception"), kinds: form.addable(isException: true)) { add($0, isException: true) }
            // The last of a flow takes the rest of its line.
            Color.clear.frame(width: 0, height: 0)
        }
        .padding(.top, 2)
    }

    private func add(_ kind: FilterMatch.Kind, isException: Bool = false) {
        let line = form.add(kind, isException: isException)
        if kind != .attachment { focused = line }
    }

    /// Whether it matches the mail it is made from, and how much mail it catches now, which a
    /// tap lists.
    private var count: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let fits = form.fits {
                Text(fits ? "Matches the email you started from" : "Doesn’t match the email you started from")
                    .miradorText(.subhead)
                    .foregroundStyle(fits ? Color.textTertiary : Color.accentRose)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
            Group {
                if form.isCounting {
                    ProgressView().controlSize(.small)
                } else if let found = form.found {
                    if found.count == 0 {
                        Text(found.all ? "No existing messages match" : "No match in the most recent mail")
                            .foregroundStyle(Color.textTertiary)
                    } else {
                        NavigationLink(value: SettingsRoute.caughtMail(form.account, found)) {
                            HStack(spacing: 6) {
                                found.words
                                Icon(.next, size: 14)
                            }
                            .multilineTextAlignment(.leading)
                            .foregroundStyle(Color.accent)
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .miradorText(.subheadMedium)
            .frame(minHeight: 44)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }

    // MARK: Refusals

    /// Where a refusal is said.
    private enum Part: Hashable {
        case match, action, foot

        init(_ refusal: FilterForm.Refusal) {
            self = switch refusal {
            case .needsMatch, .cannotUse, .badPattern: .match
            case .needsAction: .action
            case .tooMany, .notSaved: .foot
            }
        }
    }

    @ViewBuilder
    private func refusal(in part: Part) -> some View {
        if let refusal = form.refusal, Part(refusal) == part {
            Text(verbatim: refusal.text)
                .miradorText(.footnote)
                .foregroundStyle(Color.accentRose)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
                .transition(.opacity)
        }
    }

    // MARK: Saving

    private var foot: some View {
        VStack(spacing: 10) {
            refusal(in: .foot)
            if form.offersExisting {
                Toggle(isOn: $form.appliesToExisting) {
                    existing
                        .miradorText(.subhead)
                        .foregroundStyle(Color.textPrimary)
                }
                .tint(Color.accent)
                .padding(.horizontal, 4)
            }
            PrimaryButton(form.isNew ? "Create filter" : "Save", action: save)
                .disabled(form.isSaving)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background { Color.surfaceRaised.ignoresSafeArea() }
        .overlay(alignment: .top) { Rectangle().fill(Color.borderSubtle).frame(height: 1) }
    }

    private var existing: Text {
        if let count = form.count, form.found?.all == true, count < FilterForm.mostCounted {
            return Text("Apply to \(count) existing messages", comment: "A filter's page: a switch.")
        }
        return Text("Apply to existing messages")
    }

    private func save() {
        Task {
            let kept = await app.save(form)
            // The keyboard goes: it would hold the page on its field.
            focused = nil
            guard let kept else {
                if form.refusal != nil { refusals += 1 }
                return
            }
            dismiss()
            await app.finishSaving(kept, from: form)
        }
    }

    private func delete(_ filter: MailFilter) -> some View {
        GroupCard {
            Button {
                dismiss()
                Task { await app.deleteFilter(filter.id, in: form.account) }
            } label: {
                ListRow(Text("Delete"), icon: .trash, titleColor: .accentRose, iconColor: .accentRose, divider: false)
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 12)
    }
}

/// Adds a line to a filter: a plus and what it adds, which lists the kinds there are.
private struct FilterAddPill: View {
    let title: Text
    let kinds: [FilterMatch.Kind]
    let add: (FilterMatch.Kind) -> Void

    var body: some View {
        Menu {
            ForEach(kinds, id: \.self) { kind in
                Button { add(kind) } label: { Text(verbatim: kind.name) }
            }
        } label: {
            HStack(spacing: 6) {
                Icon(.plus, size: 14)
                title.miradorText(.subhead)
            }
            .foregroundStyle(Color.accent)
            .padding(.leading, 10)
            .padding(.trailing, 14)
            .padding(.vertical, 6)
            .frame(minHeight: 36)
            .overlay { Capsule().strokeBorder(Color.borderSubtle) }
            .contentShape(.capsule)
        }
        // In the order they are written, wherever the menu opens.
        .menuOrder(.fixed)
        .buttonStyle(.plain)
    }
}
