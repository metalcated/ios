import Foundation
import NimbraCore

/// The calendars themselves: shown, named and coloured here, added and removed. A provider's
/// sign-in is on its own page, as an account's is (`AppModel+Accounts`), and is for its
/// calendars only.
extension AppModel {
    // MARK: Shown, named, removed

    func showCalendar(_ calendar: EventCalendar, _ shown: Bool) async {
        await changeCalendars { try $0.showCalendar(calendarId: calendar.id, shown: shown) }
    }

    func showOnly(_ calendar: EventCalendar) async {
        let others = self.calendar.calendars.filter { $0.id != calendar.id && $0.shown }.map(\.id)
        await changeCalendars { engine in
            try engine.showCalendar(calendarId: calendar.id, shown: true)
            for other in others { try engine.showCalendar(calendarId: other, shown: false) }
        }
    }

    /// Its name and colour here, whatever its server says.
    func setLook(of calendar: EventCalendar, name: String, color: UInt32) async {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        await changeCalendars { engine in
            if !name.isEmpty, name != calendar.name { try engine.setCalendarName(calendarId: calendar.id, name: name) }
            if color != calendar.color { try engine.setCalendarColor(calendarId: calendar.id, color: color) }
        }
    }

    /// A calendar kept only here, deleted with its events.
    func deleteCalendar(_ calendar: EventCalendar) async {
        await changeCalendars { try $0.deleteDeviceCalendar(calendarId: calendar.id) }
    }

    /// An account's calendars, or one by link, leave Nimbra; nothing changes on the server.
    func removeCalendarSource(_ source: String) async {
        await changeCalendars { try $0.removeCalendarSource(sourceId: source) }
    }

    private func changeCalendars(_ change: @escaping @Sendable (any MailEngine) throws -> Void) async {
        await engine(report: true, work: change)
        await readCalendar()
        await scheduleEventAlerts()
    }

    // MARK: Adding

    /// What Add a calendar can offer: the mail accounts whose calendars can be asked for, and
    /// the providers with a sign-in in this build.
    func loadCalendarOffers() async {
        let read = await engine { (try $0.calendarMailLogins(), $0.calendarProviders()) }
        guard let (logins, providers) = read, let host else { return }
        calendar.logins = logins
        // Only those this build can come back from.
        calendar.providers = providers.filter { host.oauth.redirect(for: $0.oauth) != nil }
    }

    func startAdding(_ way: AddWay) { calendar.adding = AddingCalendar(way: way) }

    func addDeviceCalendar(name: String, color: UInt32) async {
        await add { try $0.addDeviceCalendar(name: name.trimmingCharacters(in: .whitespacesAndNewlines), color: color) }
    }

    func addCalendarLink(_ link: String, name: String) async {
        await add {
            try $0.addCalendarLink(link: link.trimmingCharacters(in: .whitespacesAndNewlines), name: name.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    func addMailAccountCalendars(_ account: Account.ID, server: String = "") async {
        await add { try $0.addMailAccountCalendars(accountId: account, server: server.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    /// An account on a CalDAV server. An address of Google or Microsoft goes to their own page
    /// where this build can sign in there: they take no password for calendars.
    func addCalendarAccount(server: String, user: String, password: String, authenticate: WebAuthenticator) async {
        let server = server.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = user.trimmingCharacters(in: .whitespacesAndNewlines)
        var provider: CalendarProvider?
        if server.isEmpty { provider = await engine { $0.calendarProviderOf(address: user) } ?? nil }
        guard let provider else {
            return await add { try $0.addCalendarAccount(account: CalendarAccount(server: server, user: user, password: password)) }
        }
        guard calendar.providers.contains(provider) else { return refuseAdding(Self.needsLink(provider)) }
        await signInToCalendars(of: provider, hint: user, authenticate: authenticate)
    }

    /// Why an address of Google or Microsoft cannot be added here, and what can.
    private static func needsLink(_ provider: CalendarProvider) -> String {
        switch provider {
        case .google:
            String(localized: "Google opens its calendars only to apps it has approved, so a password does not work. You can add one by link: in Google Calendar’s settings, copy its secret address in iCal format.")
        case .microsoft:
            String(localized: "Microsoft opens its calendars only to apps it has approved, so a password does not work. You can add one by link: in Outlook’s calendar settings, publish it and copy the ICS link.")
        }
    }

    /// An account's server, user or password changed; an empty `password` keeps the one there is.
    func changeCalendarAccount(_ source: String, server: String, user: String, password: String) async {
        let server = server.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = user.trimmingCharacters(in: .whitespacesAndNewlines)
        await add { engine in
            try engine.changeCalendarAccount(sourceId: source, account: CalendarAccount(server: server, user: user, password: password))
            return source
        }
    }

    /// An account added by one calendar's address has all of its calendars from now on: tried on
    /// `way`'s page, which stays when it cannot.
    func showWholeCalendarAccount(_ source: String, on way: AddWay) async {
        startAdding(way)
        await add { engine in
            try engine.showWholeCalendarAccount(sourceId: source)
            return source
        }
    }

    /// Runs what adds a source, saying in its page how it goes; once it is in, its page closes
    /// and it syncs.
    private func add(_ call: @escaping @Sendable (any MailEngine) throws -> String) async {
        guard let host, let adding = calendar.adding, !adding.isBusy else { return }
        calendar.adding = AddingCalendar(way: adding.way, isBusy: true)
        do throws(MailError) {
            let source = try await host.call(call)
            await calendarAdded(source)
        } catch .calendar(.elsewhere(let url)) {
            calendar.adding?.isBusy = false
            calendar.adding?.elsewhere = url
        } catch {
            refuseAdding(error.message)
        }
    }

    private func refuseAdding(_ why: String?) {
        calendar.adding?.isBusy = false
        calendar.adding?.refusal = why
    }

    private func calendarAdded(_ source: String) async {
        await readCalendar()
        calendar.adding = nil
        // One of those offered may be the one that is here now.
        if !calendar.offers.isEmpty { await bringMailCalendars() }
        await syncCalendars(source)
    }

    // MARK: With the mail of a Microsoft account

    /// The calendars of the Microsoft accounts whose mail is here come with it, each account's
    /// once, where its sign-in was for both; the others' are offered. Asks no server when there
    /// is nothing to look for.
    func bringMailCalendars() async {
        guard let host, let found = await engine(work: { try $0.bringMailCalendars() }) else { return }
        // Only where this build can come back from Microsoft's page.
        calendar.offers = host.oauth.redirect(for: .microsoft) == nil ? [] : found.offers
        guard !found.added.isEmpty else { return }
        await readCalendar()
        show(Toast(icon: .calendar, text: String(localized: "The calendars of \(found.added.formatted(.list(type: .and))) are in Calendar.")))
        await syncCalendars()
    }

    /// An offer taken: Microsoft's page, asked for the calendars. That covers the screen, so the
    /// calendars' own page opens only to say what went wrong.
    func addOfferedCalendars(_ offer: CalendarMailLogin, authenticate: WebAuthenticator) async {
        await signInToCalendars(of: .microsoft, hint: offer.email, authenticate: authenticate)
        guard let adding = calendar.adding, calendar.sheet != .calendars else { return }
        if adding.refusal == nil { calendar.adding = nil } else { calendar.sheet = .calendars }
    }

    /// An offer turned down: not made again. They can still be added with the others.
    func declineMailCalendars(_ offer: CalendarMailLogin) async {
        calendar.offers.removeAll { $0.accountId == offer.accountId }
        await engine(report: true) { try $0.declineMailCalendars(accountId: offer.accountId) }
    }

    /// A mail account left Nimbra: the calendars that used its sign-in went with it.
    func calendarsWithoutMail(of account: Account.ID) async {
        calendar.offers.removeAll { $0.accountId == account }
        guard calendar.list != nil else { return }
        await readCalendar()
        await scheduleEventAlerts()
    }

    /// The calendars of a mail account that is here: with its password, or on its provider's
    /// page. Microsoft's mail may be signed in for both, which is tried before its page.
    func addCalendars(of login: CalendarMailLogin) async {
        guard let provider = login.provider else { return startAdding(.mailAccount(id: login.accountId, email: login.email)) }
        let way = AddWay.provider(provider, hint: login.email)
        startAdding(way)
        guard provider == .microsoft, let host else { return }
        calendar.adding?.isBusy = true
        do throws(MailError) {
            await calendarAdded(try await host.call { try $0.addMailAccountCalendars(accountId: login.accountId, server: "") })
        } catch {
            // Its page was closed meanwhile, or another opened.
            guard calendar.adding?.way == way else { return }
            if error == .calendar(.signIn) { calendar.adding?.isBusy = false } else { refuseAdding(error.message) }
        }
    }

    // MARK: A provider's own page

    /// Signs in on Microsoft's or Google's page for its calendars, or, for a `source` that is
    /// here, signs in to it again. A page closed without an answer leaves its row to be tapped
    /// again.
    func signInToCalendars(of provider: CalendarProvider, source: String? = nil, hint: String? = nil, authenticate: WebAuthenticator) async {
        guard let host, calendar.adding?.isBusy != true else { return }
        let way = AddWay.provider(provider, source: source, hint: hint)
        guard let redirect = host.oauth.redirect(for: provider.oauth) else {
            calendar.adding = AddingCalendar(way: way, refusal: MailError.notConfigured(provider.oauth).message)
            return
        }
        calendar.adding = AddingCalendar(way: way, isBusy: true)
        do throws(MailError) {
            let request = try await host.call { try $0.beginCalendarSignIn(provider: provider, redirectUri: redirect.uri, sourceId: source, hint: hint) }
            guard let url = URL(string: request.url) else { return refuseAdding(nil) }
            let callback: URL?
            do {
                callback = try await authenticate(url, redirect.scheme)
            } catch {
                await engine { $0.cancelSignIn(requestId: request.id) }
                return refuseAdding(String(localized: "The sign-in page could not open. Try again."))
            }
            guard let callback else {
                await engine { $0.cancelSignIn(requestId: request.id) }
                return refuseAdding(nil)
            }
            let added = try await host.call { try $0.finishCalendarSignIn(requestId: request.id, callbackUrl: callback.absoluteString) }
            await calendarAdded(added)
        } catch {
            refuseAdding(error.message)
        }
    }
}
