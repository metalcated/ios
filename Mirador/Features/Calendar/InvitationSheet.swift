import MiradorCore
import SwiftUI

/// A calendar file of an email that a calendar in Mirador has a use for.
struct OpenInvitation {
    let file: Data
    let events: [EventInvitation]
    /// The account the email came to, whose answer it is.
    let account: Account.ID
}

/// An invitation in an email: each of its events, and what can be done with it in Mirador's
/// calendar.
struct InvitationSheet: View {
    let invitation: OpenInvitation
    /// Adds it with the system's own sheet instead; nil where that has nothing to add.
    let elsewhere: (() -> Void)?
    /// Runs once the sheet is gone: what opens after it cannot open over it.
    let afterwards: (@escaping () -> Void) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var events: [EventInvitation]
    @State private var isBusy = false

    init(invitation: OpenInvitation, elsewhere: (() -> Void)?, afterwards: @escaping (@escaping () -> Void) -> Void) {
        self.invitation = invitation
        self.elsewhere = elsewhere
        self.afterwards = afterwards
        _events = State(initialValue: invitation.events)
    }

    var body: some View {
        @Bindable var app = app
        VStack(spacing: 0) {
            SheetNavBar("Invitation", leading: .close) { dismiss() }
            CalendarPageScroll {
                ForEach(events, id: \.uid) { event in
                    Invited(event: event)
                    InvitedActions(event: event, act: { act(on: event, $0) }, open: open).disabled(isBusy)
                }
                if let elsewhere {
                    GroupCard {
                        Button { close(then: elsewhere) } label: { ListRow(Text("Use another calendar app"), icon: .calendar, divider: false) }
                            .buttonStyle(.plain)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color.surfaceRaised)
        .presentationDragIndicator(.visible)
        // The calendars' names, where the calendar was not opened yet.
        .task { if app.calendar.list == nil { await app.readCalendar() } }
        .alert(app.alert?.title ?? "", isPresented: $app.showsAlert, presenting: app.alert) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(verbatim: error.message)
        }
    }

    private func close(then next: @escaping () -> Void) {
        afterwards(next)
        dismiss()
    }

    private func open(_ key: EventKey) {
        close { Task { await app.openEvent(key, occurrence: nil) } }
    }

    /// Does what was tapped, then shows how the events stand after it.
    private func act(on event: EventInvitation, _ action: InvitedActions.Action) {
        guard !isBusy else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            let file = invitation.file
            let isDone: Bool
            switch action {
            case .add(let calendar): isDone = await app.addInvitation(file, uid: event.uid, to: calendar)
            case .update(let key): isDone = await app.updateFromInvitation(file, uid: event.uid, key)
            case .remove(let key): isDone = await app.removeCalledOff(file, uid: event.uid, key)
            case .answer(let answer):
                guard let given = await app.answerInvitation(file, uid: event.uid, in: invitation.account, answer) else { return }
                if let message = given.message { return close { app.present(message) } }
                isDone = true
            }
            if isDone { events = await app.invitations(in: file) }
        }
    }
}

/// What the email says of an event.
private struct Invited: View {
    let event: EventInvitation

    var body: some View {
        GroupCard {
            Text(verbatim: event.title.isEmpty ? String(localized: "(No title)") : event.title)
                .miradorText(.headline)
                .foregroundStyle(Color.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .accessibilityAddTraits(.isHeader)
            EventFact(icon: .clock) {
                Text(verbatim: CalendarWords.when(Date(milliseconds: event.startsAtMs), Date(milliseconds: event.endsAtMs), isAllDay: event.firstDay != nil))
                if event.firstDay != nil { EventNote("All day") }
                if event.repeats { EventNote("Repeats") }
            }
            if !event.place.isEmpty { EventFact(icon: .house) { Text(verbatim: event.place) } }
            if let organizer = event.organizer {
                EventFact(icon: .user) {
                    Text(verbatim: organizer.shownName)
                    EventNote("Organizer")
                }
            }
        }
    }
}

/// What can be done with it here.
private struct InvitedActions: View {
    enum Action {
        case add(calendar: String)
        case update(EventKey)
        case remove(EventKey)
        case answer(EventAnswer)
    }

    let event: EventInvitation
    let act: (Action) -> Void
    let open: (EventKey) -> Void
    @Environment(AppModel.self) private var app
    /// The calendar it goes in, once another than the one proposed was picked.
    @State private var picked: String?

    var body: some View {
        switch event.stand {
        case .elsewhere: EmptyView()
        case .nothing:
            if event.cancelled { GroupFootnote("This event was called off.") }
        case .add(let proposed): add(to: picked ?? proposed)
        case .there(let key, let newer):
            GroupFootnote(newer ? "This email has a newer copy than your calendar." : "It is in your calendar.")
            if newer { PrimaryButton("Update in Calendar") { act(.update(key)) } }
            openRow(key)
        case .invited(let key, let answer, let serverTells):
            VStack(alignment: .leading, spacing: 6) {
                AnswerButtons(answer: answer) { act(.answer($0)) }
                if let organizer = event.organizer { AnswerNote(organizer: organizer, serverTells: serverTells) }
            }
            if let key { openRow(key) }
        case .calledOff(let key):
            GroupFootnote("This event was called off.")
            PrimaryButton("Remove from Calendar") { act(.remove(key)) }
            openRow(key)
        }
    }

    @ViewBuilder
    private func add(to calendar: String) -> some View {
        let calendars = app.calendar.calendars.filter(\.writable)
        if calendars.count > 1 {
            GroupCard {
                CalendarMenuRow(
                    title: "Calendar", icon: .calendar, divider: false, selection: Binding { calendar } set: { picked = $0 },
                    options: calendars.map(\.id), label: { app.calendar.calendar($0)?.shownName ?? "" }
                )
            }
        }
        PrimaryButton("Add to \(app.calendar.calendar(calendar)?.shownName ?? String(localized: "Calendar"))") { act(.add(calendar: calendar)) }
    }

    private func openRow(_ key: EventKey) -> some View {
        GroupCard {
            Button { open(key) } label: { ListRow(Text("Open in Calendar"), icon: .calendar, titleColor: .accent, divider: false) }
                .buttonStyle(.plain)
        }
    }
}
