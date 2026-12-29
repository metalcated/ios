import AuthenticationServices
import MiradorCore
import SwiftUI

/// The calendars: shown or hidden, named and coloured, added and removed.
struct CalendarsPage: View {
    let close: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var looking: EventCalendar?
    @State private var deleting: EventCalendar?
    @State private var removing: Removal?

    /// A source that is about to leave, as it is called here.
    struct Removal {
        let source: String
        let name: String
    }

    var body: some View {
        Group {
            if let adding = app.calendar.adding {
                AddCalendarPage(adding: adding).id(adding.way)
            } else {
                calendars
            }
        }
        .task(id: app.calendar.sources.map(\.id)) { await app.loadCalendarOffers() }
    }

    private var calendars: some View {
        VStack(spacing: 0) {
            CalendarPageBar(Text("Calendars"), action: close) {
                if app.calendar.isSyncing {
                    ProgressView().tint(Color.accent).accessibilityLabel(Text("Syncing the calendars"))
                } else if app.calendar.syncs {
                    GlassIconButton(icon: .reload, label: "Sync the calendars") { Task { await app.syncCalendars() } }
                }
            }
            CalendarPageScroll(spacing: 8) {
                ForEach(app.calendar.offers, id: \.accountId) { offer in
                    OfferCard(offer: offer) {
                        let authenticate = webAuthenticationSession.authenticator
                        Task { await app.addOfferedCalendars(offer, authenticate: authenticate) }
                    }
                }
                ForEach(app.calendar.sources, id: \.id) { source in
                    let calendars = app.calendar.calendars(of: source.id)
                    if !calendars.isEmpty || source.origin != .device {
                        SourceGroup(source: source, calendars: calendars, look: { looking = $0 }, delete: { deleting = $0 }) { removing = $0 }
                    }
                }
                if app.calendar.syncs, let at = app.calendar.list?.updatedMs {
                    GroupFootnote("Synced at \(CalendarWords.time(Date(milliseconds: at)))")
                }
                AddRows()
            }
        }
        .sheet(isPresented: isPresent($looking)) {
            if let looking { CalendarLook(calendar: looking) }
        }
        .alert(Text("Delete “\(deleting?.shownName ?? "")”?"), isPresented: isPresent($deleting), presenting: deleting) { calendar in
            Button("Delete", role: .destructive) { Task { await app.deleteCalendar(calendar) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("It is only on this device, so its events are gone for good.")
        }
        .alert(Text("Remove \(removing?.name ?? "")?"), isPresented: isPresent($removing), presenting: removing) { removal in
            Button("Remove", role: .destructive) { Task { await app.removeCalendarSource(removal.source) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Its calendars leave Mirador. Nothing changes on the server, but changes that have not synced yet are lost.")
        }
    }

    private func isPresent<Value>(_ value: Binding<Value?>) -> Binding<Bool> {
        Binding { value.wrappedValue != nil } set: { if !$0 { value.wrappedValue = nil } }
    }
}

/// An account whose mail is here without its calendars: Microsoft's page adds them, or at Google
/// the app password it has, or they are not wanted.
struct OfferCard: View {
    let offer: CalendarMailLogin
    let add: () -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SourceName(name: offer.email)
                .frame(minHeight: 32)
                .padding(.top, 8)
            GroupCard {
                if isAdding {
                    NoticeRow(icon: .loader, iconColor: .accent, text: Text("Looking for the calendars"), spins: true)
                } else {
                    NoticeRow(icon: .calendar, iconColor: .accent, text: why)
                    Button(action: add) { ListRow(Text("Add them"), icon: .plus, titleColor: .accent) }.buttonStyle(.plain)
                    Button { Task { await app.declineMailCalendars(offer) } } label: { ListRow(Text("No thanks"), icon: .x) }.buttonStyle(.plain)
                }
            }
        }
        .multilineTextAlignment(.leading)
    }

    private var why: Text {
        offer.provider == nil
            ? Text("Its mail is in Mirador, but not its calendars. The same app password opens them.")
            : Text("Its mail is in Mirador, but not its calendars. Microsoft asks you to allow them once.")
    }

    /// Microsoft's page was answered, and its calendars are looked for.
    private var isAdding: Bool {
        guard let adding = app.calendar.adding, adding.isBusy else { return false }
        return adding.way == .provider(.microsoft, hint: offer.email)
    }
}

/// Where some calendars come from, over them.
private struct SourceName: View {
    let name: String

    var body: some View {
        Text(verbatim: name)
            .textCase(.uppercase)
            .miradorText(.overline)
            .foregroundStyle(Color.textTertiary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Where some calendars come from: its name, what is wrong with it, and each of them.
private struct SourceGroup: View {
    let source: CalendarSource
    let calendars: [EventCalendar]
    let look: (EventCalendar) -> Void
    let delete: (EventCalendar) -> Void
    let remove: (CalendarsPage.Removal) -> Void
    @Environment(AppModel.self) private var app

    /// A link has one calendar, which has the menu itself.
    private var isLink: Bool {
        if case .link = source.origin { true } else { false }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 0) {
                SourceName(name: source.shownName)
                if source.origin != .device, !(isLink && calendars.count == 1) {
                    CalendarOptions(name: source.shownName) {
                        if let again = source.again {
                            Button { app.startAdding(again) } label: { Label { Text(again.signsIn) } icon: { Icon(again.icon) } }
                            if source.oneCalendar {
                                Button { Task { await app.showWholeCalendarAccount(source.id, on: again) } } label: {
                                    Label { Text("Show all of its calendars") } icon: { Icon(.calendar) }
                                }
                            }
                        }
                        Button(role: .destructive) { remove(.init(source: source.id, name: source.shownName)) } label: {
                            Label { Text("Remove from Mirador") } icon: { Icon(.trash) }
                        }
                    }
                }
            }
            .frame(minHeight: 32)
            .padding(.top, 8)
            GroupCard {
                if let problem = source.problem {
                    NoticeRow(icon: problem == .offline ? .wifiOff : .alert, iconColor: .accentAmber, text: Text(verbatim: MailError.calendarMessage(problem)))
                    if problem == .signIn, let again = source.again {
                        Button { app.startAdding(again) } label: { ListRow(Text(again.signsIn), icon: again.icon, titleColor: .accent) }
                            .buttonStyle(.plain)
                    }
                }
                ForEach(Array(calendars.enumerated()), id: \.element.id) { index, calendar in
                    CalendarRow(calendar: calendar, divider: index > 0 || source.problem != nil) {
                        Button { Task { await app.showOnly(calendar) } } label: { Label { Text("Show only this one") } icon: { Icon(.eye) } }
                        Button { look(calendar) } label: { Label { Text("Name and color") } icon: { Icon(.palette) } }
                        if source.origin == .device {
                            Button(role: .destructive) { delete(calendar) } label: { Label { Text("Delete calendar") } icon: { Icon(.trash) } }
                        } else if isLink {
                            Button(role: .destructive) { remove(.init(source: source.id, name: calendar.shownName)) } label: {
                                Label { Text("Remove from Mirador") } icon: { Icon(.trash) }
                            }
                        }
                    }
                }
            }
        }
    }
}

private extension CalendarSource {
    /// How it is signed in to again: on its provider's page, or with what is changed of its account.
    var again: AddWay? {
        switch origin {
        case .device, .link: nil
        case .microsoft(let user, _): .provider(.microsoft, source: id, hint: user)
        case .google(let user): .provider(.google, source: id, hint: user)
        case .account(let address, let user, _): .edit(source: id, server: address, user: user)
        }
    }
}

private extension AddWay {
    var signsIn: LocalizedStringKey {
        if case .edit = self { "Edit the account" } else { "Sign in again" }
    }

    var icon: MiradorIcon {
        if case .edit = self { .pencil } else { .key }
    }
}

/// A calendar: a tick in its colour while it is shown, its name, and its menu.
private struct CalendarRow<Options: View>: View {
    let calendar: EventCalendar
    let divider: Bool
    @ViewBuilder let options: Options
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: 0) {
            Button { Task { await app.showCalendar(calendar, !calendar.shown) } } label: {
                HStack(spacing: 12) {
                    tick
                    Text(verbatim: calendar.shownName)
                        .miradorText(.body)
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(1)
                    if !calendar.writable {
                        Text("Read only").miradorText(.footnote).foregroundStyle(Color.textTertiary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, 16)
                .frame(minHeight: 50)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(calendar.shown ? [.isToggle, .isSelected] : .isToggle)
            CalendarOptions(name: calendar.shownName) { options }
        }
        .overlay(alignment: .top) {
            if divider { Divider().overlay(Color.borderSubtle) }
        }
    }

    private var tick: some View {
        let color = Color(hex: calendar.color)
        return ZStack {
            if calendar.shown {
                Circle().fill(color)
                Icon(.check, size: 14).foregroundStyle(.white)
            } else {
                Circle().strokeBorder(color, lineWidth: 2)
            }
        }
        .frame(width: 22, height: 22)
    }
}

/// The three dots of a row, and what they open.
private struct CalendarOptions<Items: View>: View {
    let name: String
    @ViewBuilder let items: Items

    var body: some View {
        Menu { items } label: {
            Icon(.more)
                .foregroundStyle(Color.textTertiary)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Options for \(name)"))
    }
}

/// What can be added: the calendars of the mail accounts here, an account, a link, one only here.
private struct AddRows: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        // An account of Google or Microsoft only where this build has a sign-in for its calendars.
        let logins = app.calendar.logins.filter { login in login.provider.map { app.calendar.providers.contains($0) } ?? true }
        let providers = app.calendar.providers
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("ADD A CALENDAR", color: .textTertiary)
            GroupCard {
                ForEach(Array(logins.enumerated()), id: \.element.accountId) { index, login in
                    row(.mail, Text(verbatim: login.email), "The calendars of this mail account", divider: index > 0) {
                        Task { await app.addCalendars(of: login) }
                    }
                }
                ForEach(Array(providers.enumerated()), id: \.element) { index, provider in
                    row(.calendar, Text(provider.title), provider.about, divider: !logins.isEmpty || index > 0) { app.startAdding(.provider(provider)) }
                }
                // With an app password, where this build has no sign-in on Google's page.
                if !providers.contains(.google) {
                    row(.calendar, Text(CalendarProvider.google.title), CalendarProvider.google.about, divider: !logins.isEmpty || !providers.isEmpty) { app.startAdding(.google()) }
                }
                row(.user, Text("Another account"), "iCloud, Fastmail, Nextcloud and any other CalDAV server") { app.startAdding(.account) }
                row(.link, Text("By link"), "A calendar someone shares, to read") { app.startAdding(.link()) }
                row(.house, Text("On this device"), "A calendar that is only here") { app.startAdding(.device) }
            }
        }
        .padding(.top, 6)
    }

    private func row(_ icon: MiradorIcon, _ title: Text, _ about: LocalizedStringKey, divider: Bool = true, open: @escaping () -> Void) -> some View {
        EventFact(icon: icon, tint: .accent, divider: divider, open: open) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    title
                    Text(about).miradorText(.footnote).foregroundStyle(Color.textTertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ListRowChevron()
            }
        }
    }
}

extension CalendarProvider {
    /// What its calendars are called where one is added.
    var title: LocalizedStringKey { self == .microsoft ? "Microsoft 365 or Outlook.com" : "Google Calendar" }
    var about: LocalizedStringKey { self == .microsoft ? "Work, school and personal accounts" : "Gmail and Google Workspace" }
}

/// A calendar's name and colour here.
private struct CalendarLook: View {
    let calendar: EventCalendar
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var color: UInt32

    init(calendar: EventCalendar) {
        self.calendar = calendar
        _name = State(initialValue: calendar.name)
        _color = State(initialValue: calendar.color)
    }

    private var canSave: Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            CalendarPageBar(Text("Name and color")) { dismiss() } trailing: {
                Button(action: save) {
                    Text("Save").miradorText(.bodyMedium).foregroundStyle(Color.accent).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(!canSave)
                .opacity(canSave ? 1 : 0.5)
            }
            CalendarPageScroll {
                GroupCard { CalendarNameRow(name: $name, divider: false).onSubmit { if canSave { save() } } }
                CalendarSwatches(selection: $color)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color.surfaceRaised)
        .presentationDragIndicator(.visible)
    }

    private func save() {
        Task { await app.setLook(of: calendar, name: name, color: color) }
        dismiss()
    }
}
