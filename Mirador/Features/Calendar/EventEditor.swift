import MiradorCore
import SwiftUI

/// An event being written or changed. Saving asks which of a series it is for, and before its
/// guests are told.
struct EventEditor: View {
    @Bindable var form: EventForm
    let close: () -> Void
    @Environment(AppModel.self) private var app
    @State private var asksScope = false
    /// What is being saved, while it asks whether the guests may hear of it.
    @State private var telling: EventScope?
    @FocusState private var titleIsFocused: Bool

    private var draft: EventDraft { form.draft }
    private var source: CalendarSource? {
        app.calendar.calendar(form.calendarID).flatMap { app.calendar.source($0.sourceId) }
    }

    var body: some View {
        VStack(spacing: 0) {
            CalendarPageBar(form.isNew ? Text("New event") : Text("Edit event"), action: close) { save }
            CalendarPageScroll {
                if let refusal = form.refusal {
                    GroupCard { NoticeRow(icon: .alert, iconColor: .accentRose, text: Text(verbatim: refusal)) }
                }
                GroupCard {
                    EventField(label: "Title", hint: "What is it?", text: text(\.title), style: .headline, divider: false)
                        .focused($titleIsFocused)
                }
                EventTimes(form: form)
                EventRepeats(form: form)
                place
                EventReminders(form: form, onlyOne: source?.oneReminder == true)
                // A calendar only here has no server to ask anyone: guests can still be listed.
                EventGuests(form: form, sends: source?.sendsInvitations == true)
                GroupCard {
                    EventField(label: "Notes", hint: "Add notes", text: text(\.notes), icon: .fileText, divider: false, isLong: true)
                }
                looks
            }
        }
        .alert("Tell the guests?", isPresented: tells, presenting: telling) { scope in
            Button("Save and tell them") { store(scope) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The guests are told of the change.")
        }
        .onAppear {
            if form.isNew, draft.title.isEmpty { titleIsFocused = true }
        }
    }

    /// One of the draft's texts, as a field changes it.
    private func text(_ path: WritableKeyPath<EventDraft, String>) -> Binding<String> {
        Binding { form.draft[keyPath: path] } set: { text in
            if text != form.draft[keyPath: path] { form.change { $0[keyPath: path] = text } }
        }
    }

    // MARK: Where, and how it shows

    private var place: some View {
        GroupCard {
            CalendarMenuRow(
                title: "Calendar", icon: .calendar, divider: false, selection: $form.calendarID,
                options: app.calendar.calendars.filter(\.writable).map(\.id),
                label: { app.calendar.calendar($0)?.shownName ?? "" }
            )
            EventField(label: "Place", hint: "Add a place", text: text(\.place), icon: .house)
            EventField(label: "Link", hint: "Add a link", text: text(\.link), icon: .link)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        }
    }

    private var looks: some View {
        GroupCard {
            CalendarMenuRow(
                title: "Show as", icon: .briefcase, divider: false,
                selection: Binding { draft.free } set: { free in form.change { $0.free = free } },
                options: [false, true], label: { $0 ? String(localized: "Free") : String(localized: "Busy") }
            )
            if source?.origin != .device {
                CalendarMenuRow(
                    title: "Who sees it", icon: .lock,
                    selection: Binding { draft.privacy } set: { privacy in form.change { $0.privacy = privacy } },
                    options: [EventPrivacy.public, .private, .confidential]
                ) { privacy in
                    switch privacy {
                    case .public: String(localized: "As the calendar")
                    case .private: String(localized: "Private")
                    case .confidential: String(localized: "Confidential")
                    }
                }
            }
        }
    }

    // MARK: Saving

    private var save: some View {
        Button {
            guard form.check() else { return }
            if form.scopes.count == 1 { ask(form.scopes[0]) } else { asksScope = true }
        } label: {
            Text("Save")
                .miradorText(.bodyMedium)
                .foregroundStyle(Color.accent)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(form.isSaving)
        .opacity(form.isSaving ? 0.5 : 1)
        .confirmationDialog("Change a repeating event", isPresented: $asksScope, titleVisibility: .visible) {
            ForEach(form.scopes, id: \.self) { scope in
                Button { ask(scope) } label: {
                    switch scope {
                    case .one: Text("Only this event")
                    case .following: Text("This and following events")
                    case .all: Text("All events")
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func ask(_ scope: EventScope) {
        if form.tellsGuests { telling = scope } else { store(scope) }
    }

    private func store(_ scope: EventScope) { Task { await app.saveEvent(form, for: scope) } }

    private var tells: Binding<Bool> {
        Binding { telling != nil } set: { if !$0 { telling = nil } }
    }
}

/// A field that is only its text, over the hint that says what goes in it.
struct EventField: View {
    let label: LocalizedStringKey
    let hint: LocalizedStringKey
    @Binding var text: String
    var icon: MiradorIcon?
    var style = MiradorTextStyle.body
    var divider = true
    /// Several lines, as notes are.
    var isLong = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let icon { Icon(icon).foregroundStyle(Color.accent).padding(.top, 2) }
            TextField(text: $text, prompt: Text.fieldPrompt(hint), axis: isLong ? .vertical : .horizontal) { Text(label) }
                .miradorText(style)
                .foregroundStyle(Color.textPrimary)
                .tint(Color.accent)
                .lineLimit(isLong ? 3...12 : 1...1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .frame(minHeight: 50)
        .overlay(alignment: .top) {
            if divider { Divider().overlay(Color.borderSubtle) }
        }
    }
}

// MARK: - When

/// All day, when it starts and ends, and on which clock.
private struct EventTimes: View {
    let form: EventForm
    @State private var picksZone = false

    var body: some View {
        let draft = form.draft
        GroupCard {
            SettingsToggleRow(title: Text("All day"), icon: .sun, divider: false, isOn: Binding { draft.allDay } set: { form.setAllDay($0) })
            EventMoment(title: "Starts", moment: form.start, hasTime: !draft.allDay) { form.starts(at: $0) }
            EventMoment(title: "Ends", moment: form.end, hasTime: !draft.allDay, isWrong: eventEndsBeforeStart(draft: draft)) { form.ends(at: $0) }
            if !draft.allDay {
                Button { picksZone = true } label: {
                    ListRow(Text("Time zone"), icon: .clock) {
                        ListRowValue(draft.zone.map { Text(verbatim: CalendarWords.city(ofZone: $0)) } ?? Text("The local time, anywhere"), lines: 2)
                        ListRowChevron()
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .sheet(isPresented: $picksZone) {
            ZonePicker(zone: draft.zone) { zone in
                form.change { draft in
                    // The end is on the same clock, unless it had one of its own.
                    if draft.endZone == draft.zone { draft.endZone = zone }
                    draft.zone = zone
                }
            }
        }
    }
}

/// A day, and a time on it, on the event's own clock.
private struct EventMoment: View {
    let title: LocalizedStringKey
    let moment: DayTime
    var hasTime = false
    var isWrong = false
    let pick: (DayTime) -> Void

    var body: some View {
        // The picker counts in UTC, so what it shows is what the event says, wherever the
        // device is.
        DatePicker(
            selection: Binding { moment.inUTC } set: { pick(DayTime(inUTC: $0)) },
            displayedComponents: hasTime ? [.date, .hourAndMinute] : .date
        ) {
            Text(title)
                .miradorText(.body)
                .foregroundStyle(isWrong ? Color.accentRose : Color.textPrimary)
        }
        .datePickerStyle(.compact)
        .environment(\.timeZone, .gmt)
        .environment(\.calendar, Self.calendar)
        .tint(Color.accent)
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .frame(minHeight: 50)
        .overlay(alignment: .top) { Divider().overlay(Color.borderSubtle) }
    }

    private static let calendar: Calendar = {
        var calendar = Calendar.current
        calendar.timeZone = .gmt
        return calendar
    }()
}

/// The clock an event is on: this device's first, then any found by its city or its name, or
/// the local time wherever one is.
private struct ZonePicker: View {
    let zone: String?
    let pick: (String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @FocusState private var isTyping: Bool

    var body: some View {
        VStack(spacing: 0) {
            CalendarPageBar(Text("Time zone")) { dismiss() }
            TemplateSearchField(query: $query, prompt: "Find a city or a time zone", isFocused: $isTyping)
                .padding(.bottom, 12)
            CalendarPageScroll {
                let isSearching = !query.trimmingCharacters(in: .whitespaces).isEmpty
                let zones = isSearching ? Array(CalendarWords.zones(matching: query).prefix(60)) : near
                if !isSearching || !zones.isEmpty {
                    GroupCard {
                        ForEach(Array(zones.enumerated()), id: \.element) { index, id in
                            row(Text(verbatim: CalendarWords.city(ofZone: id)), detail: CalendarWords.name(ofZone: id), is: id, divider: index > 0)
                        }
                        if !isSearching { row(Text("The local time, anywhere"), detail: nil, is: nil, divider: true) }
                    }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .presentationBackground(Color.surfaceRaised)
        .presentationDragIndicator(.visible)
    }

    /// This device's, and the event's own.
    private var near: [String] {
        let here = TimeZone.current.identifier
        return [here] + [zone].compactMap(\.self).filter { $0 != here }
    }

    private func row(_ title: Text, detail: String?, is id: String?, divider: Bool) -> some View {
        Button {
            pick(id)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    title.miradorText(.body).foregroundStyle(Color.textPrimary)
                    if let detail { Text(verbatim: detail).miradorText(.footnote).foregroundStyle(Color.textTertiary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if id == zone { Icon(.check).foregroundStyle(Color.accent) }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 50)
            .contentShape(.rect)
            .overlay(alignment: .top) {
                if divider { Divider().overlay(Color.borderSubtle) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(id == zone ? .isSelected : [])
    }
}

// MARK: - How often

/// Whether it repeats: one of the usual rules for its day, or one made here, and until when.
private struct EventRepeats: View {
    let form: EventForm
    /// The rule is made here, step by step.
    @State private var isCustom: Bool

    init(form: EventForm) {
        self.form = form
        let rule = form.draft.rule
        _isCustom = State(initialValue: rule.map { rule in !rule.custom && !form.ruleChoices.contains { $0.isLike(rule) } } ?? false)
    }

    private enum Choice: Hashable {
        case never, usual(Int), custom
        /// As it came, with no words here for how it repeats.
        case own
    }

    var body: some View {
        let rule = form.draft.rule
        let choices = form.ruleChoices
        GroupCard {
            CalendarMenuRow(
                title: "Repeat", icon: .reload, divider: false,
                selection: Binding { choice(of: rule, among: choices) } set: { pick($0, among: choices) },
                options: [Choice.never] + choices.indices.map { .usual($0) } + [.custom],
                label: { choice in
                    switch choice {
                    case .never, .own: String(localized: "Does not repeat")
                    case .usual(let index): CalendarWords.rule(choices[index], from: form.start.day)
                    case .custom: String(localized: "Custom…")
                    }
                },
                value: rule.map { CalendarWords.rule($0, from: form.start.day) }
            )
            if let rule {
                if isCustom, !rule.custom { CustomRule(form: form, rule: rule) }
                RuleEnd(form: form, rule: rule)
            }
        }
    }

    private func choice(of rule: EventRule?, among choices: [EventRule]) -> Choice {
        guard let rule else { return .never }
        if rule.custom { return .own }
        if isCustom { return .custom }
        return choices.firstIndex { $0.isLike(rule) }.map { .usual($0) } ?? .custom
    }

    private func pick(_ choice: Choice, among choices: [EventRule]) {
        isCustom = choice == .custom
        switch choice {
        case .never: form.repeats(nil)
        case .usual(let index): form.repeats(choices[index])
        case .custom:
            if form.draft.rule.map(\.custom) ?? true { form.repeats(choices.first { $0.frequency == .weekly } ?? choices.first) }
        case .own: break
        }
    }
}

private extension EventRule {
    /// The same rule but for how it ends.
    func isLike(_ other: EventRule) -> Bool {
        frequency == other.frequency && interval == other.interval && Set(weekdays) == Set(other.weekdays) && custom == other.custom
    }

    func with(_ change: (inout EventRule) -> Void) -> EventRule {
        var rule = self
        change(&rule)
        return rule
    }
}

/// Every so many days, weeks, months or years, and on which days of them.
private struct CustomRule: View {
    let form: EventForm
    let rule: EventRule

    var body: some View {
        let every = max(1, Int(rule.interval))
        CountRow(title: "Every", value: every, range: 1...99) { count in
            form.repeats(rule.with { $0.interval = UInt32(count); $0.text = "" })
        } unit: {
            Menu {
                Picker(selection: frequency) {
                    ForEach([RuleFrequency.daily, .weekly, .monthly, .yearly], id: \.self) { unit in
                        Text(verbatim: Self.unit(unit, every)).tag(unit)
                    }
                } label: {
                    Text("Every")
                }
            } label: {
                HStack(spacing: 4) {
                    Text(verbatim: Self.unit(rule.frequency, every)).miradorText(.body).foregroundStyle(Color.textSecondary)
                    Icon(.updown, size: 16).foregroundStyle(Color.textFaint)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        switch rule.frequency {
        case .weekly: weekdays
        case .monthly: monthly
        case .daily, .yearly: EmptyView()
        }
    }

    private var frequency: Binding<RuleFrequency> {
        Binding { rule.frequency } set: { unit in
            guard unit != rule.frequency else { return }
            form.repeats(rule.with { $0.frequency = unit; $0.weekdays = []; $0.text = "" })
        }
    }

    private static func unit(_ unit: RuleFrequency, _ count: Int) -> String {
        switch unit {
        case .daily: count == 1 ? String(localized: "day") : String(localized: "days")
        case .weekly: count == 1 ? String(localized: "week") : String(localized: "weeks")
        case .monthly: count == 1 ? String(localized: "month") : String(localized: "months")
        case .yearly: count == 1 ? String(localized: "year") : String(localized: "years")
        }
    }

    private var weekdays: some View {
        let picked = rule.weekdays.isEmpty ? [form.start.day.weekday] : rule.weekdays.map { Int($0.weekday) }
        return HStack(spacing: 0) {
            ForEach(CalendarWords.weekdays, id: \.self) { day in
                let isOn = picked.contains(day)
                Button { form.toggle(weekday: day) } label: {
                    Text(verbatim: CalendarWords.narrowWeekday(day))
                        .miradorText(.subheadMedium)
                        .foregroundStyle(isOn ? Color.onAccent : Color.textSecondary)
                        .frame(width: 38, height: 38)
                        .background(isOn ? Color.accent : Color.surfaceHover, in: .circle)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: CalendarWords.weekday(day)))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .overlay(alignment: .top) { Divider().overlay(Color.borderSubtle) }
    }

    /// The same day of the month, or the same weekday of it: its third Thursday, or its last.
    private var monthly: some View {
        let start = form.start.day
        let weekday = UInt8(start.weekday)
        let which = Int32((start.ofMonth - 1) / 7 + 1)
        var ways: [RuleWeekday?] = [nil]
        if which <= 4 { ways.append(RuleWeekday(weekday: weekday, which: which)) }
        if start.adding(7).month != start.month { ways.append(RuleWeekday(weekday: weekday, which: -1)) }
        // One that came with the event, for another day than it is on now.
        if let on = rule.weekdays.first, !ways.contains(on) { ways.append(on) }
        return CalendarMenuRow(
            title: "Day of the month",
            selection: Binding { rule.weekdays.first } set: { way in
                form.repeats(rule.with { $0.weekdays = [way].compactMap(\.self); $0.text = "" })
            },
            options: ways
        ) { way in
            guard let way else { return String(localized: "On day \(start.ofMonth)") }
            return String(localized: "On the \(CalendarWords.which(way) ?? "")")
        }
    }
}

/// Until when it repeats: for good, up to a day, or a number of times.
private struct RuleEnd: View {
    let form: EventForm
    let rule: EventRule

    private enum Ending: Hashable, CaseIterable { case never, on, after }

    private var until: Day? { rule.until.flatMap { Day($0) } }
    private var ending: Ending { until != nil ? .on : rule.count != nil ? .after : .never }

    var body: some View {
        let start = form.start.day
        CalendarMenuRow(title: "Ends", selection: Binding { ending } set: { end($0) }, options: Ending.allCases) { ending in
            switch ending {
            case .never: String(localized: "Never")
            case .on: String(localized: "On a day")
            case .after: String(localized: "After a number of times")
            }
        }
        if let until {
            EventMoment(title: "Last day", moment: DayTime(until, minutes: 12 * 60), isWrong: until < start) { last in
                form.repeats(rule.with { $0.until = last.day.text })
            }
        }
        if let count = rule.count {
            CountRow(title: "Times", value: Int(count), range: 1...999) { count in
                form.repeats(rule.with { $0.count = UInt32(count) })
            } unit: {
                EmptyView()
            }
        }
    }

    private func end(_ ending: Ending) {
        form.repeats(rule.with { rule in
            rule.until = ending == .on ? (until ?? form.start.day.adding(months: 1)).text : nil
            rule.count = ending == .after ? rule.count ?? 10 : nil
        })
    }
}

/// A number changed by one, with what it counts beside it.
private struct CountRow<Unit: View>: View {
    let title: LocalizedStringKey
    let value: Int
    let range: ClosedRange<Int>
    let change: (Int) -> Void
    @ViewBuilder let unit: Unit

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .miradorText(.body)
                .foregroundStyle(Color.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: value.formatted())
                .miradorText(.bodyMedium)
                .monospacedDigit()
                .foregroundStyle(Color.textPrimary)
                .accessibilityHidden(true)
            unit
            Stepper(value: Binding { value } set: { change($0) }, in: range) { Text(title) }
                .labelsHidden()
                .accessibilityValue(Text(verbatim: value.formatted()))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(minHeight: 50)
        .overlay(alignment: .top) { Divider().overlay(Color.borderSubtle) }
    }
}

// MARK: - Reminders and guests

private struct EventReminders: View {
    let form: EventForm
    /// The calendar's server keeps only one.
    let onlyOne: Bool

    var body: some View {
        let draft = form.draft
        let isEmpty = draft.reminders.isEmpty
        GroupCard {
            ForEach(Array(draft.reminders.enumerated()), id: \.element) { index, minutes in
                RemovableRow(title: CalendarWords.alarm(minutes, wholeDays: draft.allDay), icon: .bell, divider: index > 0) { form.forget(minutes) }
            }
            Menu {
                ForEach((draft.allDay ? CalendarWords.wholeDayAlarms : CalendarWords.alarms).filter { !draft.reminders.contains($0) }, id: \.self) { minutes in
                    Button { form.remind(minutes, onlyOne: onlyOne) } label: { Text(verbatim: CalendarWords.alarm(minutes, wholeDays: draft.allDay)) }
                }
            } label: {
                ListRow(
                    onlyOne && !isEmpty ? Text("Change the reminder") : Text("Add a reminder"), icon: isEmpty ? .bell : .plus,
                    titleColor: .accent, divider: !isEmpty
                )
            }
            .buttonStyle(.plain)
        }
    }
}

private struct EventGuests: View {
    @Bindable var form: EventForm
    /// The calendar's server sends them the invitation.
    let sends: Bool
    @FocusState private var isTyping: Bool

    var body: some View {
        let guests = form.draft.guests
        VStack(alignment: .leading, spacing: 6) {
            GroupCard {
                ForEach(Array(guests.enumerated()), id: \.element.email) { index, guest in
                    RemovableRow(title: guest.shownName, icon: .user, divider: index > 0) { form.takeAway(guest) }
                }
                EventField(label: "Guests", hint: "Add a guest by email address", text: $form.typingGuest, icon: .users, divider: !guests.isEmpty)
                    .focused($isTyping)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit {
                        // Another one can follow at once.
                        if !form.typingGuest.isEmpty, form.addTypedGuest() { isTyping = true }
                    }
            }
            if !guests.isEmpty || !form.typingGuest.trimmingCharacters(in: .whitespaces).isEmpty {
                GroupFootnote(sends ? "Your calendar’s server sends them the invitation." : "This calendar sends no invitations: they are only listed.")
            }
        }
    }
}

/// A guest or a reminder, with the button that takes it away.
private struct RemovableRow: View {
    let title: String
    let icon: MiradorIcon
    let divider: Bool
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Icon(icon).foregroundStyle(Color.accent)
            Text(verbatim: title)
                .miradorText(.body)
                .foregroundStyle(Color.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: remove) {
                Icon(.x, size: 16)
                    .foregroundStyle(Color.textTertiary)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Remove \(title)"))
        }
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .frame(minHeight: 50)
        .overlay(alignment: .top) {
            if divider { Divider().overlay(Color.borderSubtle) }
        }
    }
}
