import MiradorCore
import SwiftUI

/// An event: when and where it is, who comes, and what can be done with it.
struct EventPage: View {
    let row: EventRow
    /// The rest of it, once read.
    let details: EventDetails?
    let close: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var isDeleting = false
    /// The answer given to one of a series, while it asks which of them it is for.
    @State private var answering: EventAnswer?

    var body: some View {
        VStack(spacing: 0) {
            CalendarPageBar(Text("Event"), action: close) {
                HStack(spacing: 8) {
                    if let details {
                        if row.writable {
                            GlassIconButton(icon: .pencil, label: "Edit") { Task { await app.editEvent(row) } }
                        }
                        more(details)
                    }
                }
            }
            CalendarPageScroll {
                title
                facts
                if let link = details?.join.flatMap(Self.web) {
                    PrimaryButton("Join meeting") { openURL(link) }
                }
                if let details, let answer = row.answer, row.writable, !row.cancelled {
                    VStack(alignment: .leading, spacing: 6) {
                        AnswerButtons(answer: answer) { answer in
                            if row.occurrence == nil { give(answer, all: true) } else { answering = answer }
                        }
                        if let organizer = details.organizer { AnswerNote(organizer: organizer, serverTells: details.serverTells) }
                    }
                    // Beside the buttons, on an iPad.
                    .confirmationDialog("Answer a repeating event", isPresented: isAnswering, titleVisibility: .visible, presenting: answering) { answer in
                        Button("Only this event") { give(answer, all: false) }
                        Button("All events") { give(answer, all: true) }
                        Button("Cancel", role: .cancel) {}
                    }
                }
                if let details {
                    if !details.guests.isEmpty || details.organizer != nil { GuestList(details: details) }
                    let notes = details.notes.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !notes.isEmpty {
                        GroupCard {
                            EventFact(icon: .fileText, divider: false) {
                                Text(verbatim: notes).miradorText(.subhead).textSelection(.enabled)
                            }
                        }
                    }
                }
            }
        }
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: row.shownTitle)
                .strikethrough(row.isDim)
                .miradorText(.subject)
                .foregroundStyle(Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if row.cancelled {
                Text("Cancelled").miradorText(.subheadMedium).foregroundStyle(Color.accentRose)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
    }

    // MARK: When, where, in which calendar

    private var facts: some View {
        GroupCard {
            EventFact(icon: .clock, divider: false) {
                Text(verbatim: CalendarWords.when(row.start, row.end, isAllDay: row.isAllDay))
                if row.isAllDay { EventNote("All day") }
                if let rule = details?.rule { EventNote(verbatim: CalendarWords.rule(rule, from: row.days().lowerBound)) }
                if let zone = details?.zone { EventNote("Set in \(CalendarWords.city(ofZone: zone)) time") }
            }
            if !row.place.isEmpty {
                EventFact(icon: .house, open: openPlace) { Text(verbatim: row.place) }
            }
            if let details, !details.link.isEmpty, details.link != details.join, let link = Self.web(details.link) {
                EventFact(icon: .link, open: { openURL(link) }) {
                    Text(verbatim: details.link).miradorText(.subhead).foregroundStyle(Color.accent).lineLimit(2)
                }
            }
            if let calendar = app.calendar.calendar(row.key.calendarId) {
                EventFact(icon: .calendar, tint: Color(hex: calendar.color)) {
                    Text(verbatim: calendar.shownName)
                    if let source = app.calendar.source(calendar.sourceId), source.shownName != calendar.name { EventNote(verbatim: source.shownName) }
                    if row.waits { EventNote("Saved here, and waiting to sync") }
                }
            }
            if let details {
                if !details.reminders.isEmpty {
                    EventFact(icon: .bell) {
                        ForEach(details.reminders, id: \.self) { Text(verbatim: CalendarWords.alarm($0, wholeDays: row.isAllDay)) }
                    }
                }
                let rest = rest(of: details)
                if !rest.isEmpty {
                    EventFact(icon: .info) { EventNote(verbatim: rest.joined(separator: " · ")) }
                }
            }
        }
    }

    /// Who else sees it, whether its time stays free, and its categories.
    private func rest(of details: EventDetails) -> [String] {
        let privacy: String? = switch details.privacy {
        case .public: nil
        case .private: String(localized: "Private")
        case .confidential: String(localized: "Confidential")
        }
        return [privacy, row.free ? String(localized: "Free") : nil].compactMap(\.self) + details.categories
    }

    /// A place that is a link opens as one; any other in Maps.
    private func openPlace() {
        if let link = Self.web(String(row.place.prefix { $0 != " " })) { return openURL(link) }
        var maps = URLComponents(string: "https://maps.apple.com/")
        maps?.queryItems = [URLQueryItem(name: "q", value: row.place)]
        if let url = maps?.url { openURL(url) }
    }

    /// Only a web page: an event can come from anyone.
    private static func web(_ text: String) -> URL? {
        guard let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host() != nil else { return nil }
        return url
    }

    // MARK: What can be done with it

    private func more(_ details: EventDetails) -> some View {
        Menu {
            Button { Task { await app.duplicateEvent(row) } } label: { Label { Text("Duplicate") } icon: { Icon(.copy) } }
            if details.guests.contains(where: { !$0.isMe }) {
                Button { Task { await app.writeToGuests(of: details) } } label: { Label { Text("Write to the guests") } icon: { Icon(.mail) } }
            }
            if row.writable {
                Button(role: .destructive) { isDeleting = true } label: { Label { Text("Delete") } icon: { Icon(.trash) } }
            }
        } label: {
            Icon(.more)
                .foregroundStyle(Color.textPrimary)
                .frame(width: GlassIconButton.size, height: GlassIconButton.size)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(Text("More"))
        .confirmationDialog(deleteTitle, isPresented: $isDeleting, titleVisibility: .visible) {
            if row.occurrence == nil {
                Button("Delete", role: .destructive) { delete(.all) }
            } else {
                Button("Only this event", role: .destructive) { delete(.one) }
                Button("This and following events", role: .destructive) { delete(.following) }
                Button("All events", role: .destructive) { delete(.all) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if details.guestsTold, details.guests.contains(where: { !$0.isMe }) { Text("Its guests are told that it is cancelled.") }
        }
    }

    private var deleteTitle: Text {
        row.occurrence == nil ? Text("Delete “\(row.shownTitle)”?") : Text("Delete a repeating event")
    }

    private func delete(_ scope: EventScope) { Task { await app.deleteEvent(row, for: scope) } }

    private func give(_ answer: EventAnswer, all: Bool) { Task { await app.answerEvent(row, answer, all: all) } }

    private var isAnswering: Binding<Bool> {
        Binding { answering != nil } set: { if !$0 { answering = nil } }
    }
}

// MARK: - Answers

/// Accept, Maybe and Decline, the one given filled.
struct AnswerButtons: View {
    let answer: EventAnswer
    let give: (EventAnswer) -> Void

    var body: some View {
        HStack(spacing: 8) {
            button(.check, "Accept", EventAnswer.yes)
            button(.clock, "Maybe", EventAnswer.maybe)
            button(.x, "Decline", EventAnswer.no)
        }
    }

    private func button(_ icon: MiradorIcon, _ title: LocalizedStringKey, _ value: EventAnswer) -> some View {
        let isPicked = answer == value
        return Button { give(value) } label: {
            HStack(spacing: 6) {
                Icon(icon, size: 16)
                Text(title).miradorText(.subheadMedium).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(isPicked ? Color.onAccent : Color.textPrimary)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(isPicked ? Color.accent : Color.surfaceHover, in: .rect(cornerRadius: 14))
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}

/// How the organizer hears of an answer.
struct AnswerNote: View {
    let organizer: EventPerson
    let serverTells: Bool

    var body: some View {
        GroupFootnote(
            serverTells
                ? Text("Your calendar tells \(organizer.shownName) your answer.")
                : Text("Your answer opens as an email to \(organizer.shownName), for you to send.")
        )
    }
}

/// Who asked for it, who else is asked, and what each said.
private struct GuestList: View {
    let details: EventDetails

    var body: some View {
        let organizer = details.organizer
        let guests = details.guests.filter { $0.person.email.lowercased() != organizer?.email.lowercased() }
        GroupCard {
            if let organizer {
                EventFact(icon: .user, divider: false) {
                    Text(verbatim: organizer.shownName)
                    EventNote("Organizer")
                }
            }
            ForEach(Array(guests.enumerated()), id: \.offset) { index, guest in
                let (icon, tint) = look(guest.answer)
                EventFact(icon: icon, tint: tint, divider: organizer != nil || index > 0) {
                    Text(verbatim: guest.person.shownName)
                    EventNote(verbatim: [CalendarWords.answer(guest.answer), guest.optional ? String(localized: "Optional") : nil].compactMap(\.self).joined(separator: " · "))
                }
            }
        }
    }

    private func look(_ answer: EventAnswer) -> (MiradorIcon, Color) {
        switch answer {
        case .yes: (.check, .accentMint)
        case .no: (.x, .accentRose)
        case .maybe: (.clock, .accentAmber)
        case .none: (.user, .textTertiary)
        }
    }
}
