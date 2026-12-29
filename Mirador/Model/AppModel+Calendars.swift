import Foundation
import MiradorCore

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

    /// An account's calendars, or one by link, leave Mirador; nothing changes on the server.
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

    /// A Google account's calendars, with an app password made for it.
    func addGoogleCalendars(user: String, appPassword: String) async {
        let user = user.trimmingCharacters(in: .whitespacesAndNewlines)
        await add(ofGoogle: true) {
            try $0.addCalendarAccount(account: CalendarAccount(server: Self.googleServer, user: user, password: appPassword))
        }
    }

    /// An account on a CalDAV server. An address of Google or Microsoft goes to their own page
    /// where this build can sign in there. Where it can't, Google takes an app password, and
    /// Microsoft none.
    func addCalendarAccount(server: String, user: String, password: String, authenticate: WebAuthenticator) async {
        let server = server.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = user.trimmingCharacters(in: .whitespacesAndNewlines)
        var provider: CalendarProvider?
        if server.isEmpty { provider = await engine { $0.calendarProviderOf(address: user) } ?? nil }
        guard let provider else {
            return await add(ofGoogle: Self.isGoogles(server)) {
                try $0.addCalendarAccount(account: CalendarAccount(server: server, user: user, password: password))
            }
        }
        if calendar.providers.contains(provider) {
            await signInToCalendars(of: provider, hint: user, authenticate: authenticate)
        } else if provider == .google {
            await addGoogleCalendars(user: user, appPassword: password)
        } else {
            refuseAdding(String(localized: "Microsoft opens its calendars only to apps it has approved, so a password does not work. You can add one by link: in Outlook’s calendar settings, publish it and copy the ICS link."))
        }
    }

    /// An account's server, user or password changed; an empty `password` keeps the one there is.
    func changeCalendarAccount(_ source: String, server: String, user: String, password: String) async {
        let server = server.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = user.trimmingCharacters(in: .whitespacesAndNewlines)
        await add(ofGoogle: Self.isGoogles(server)) { engine in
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
    /// and it syncs. `ofGoogle`: Google's server is asked, which takes app passwords only.
    private func add(ofGoogle: Bool = false, _ call: @escaping @Sendable (any MailEngine) throws -> String) async {
        guard let host, let adding = calendar.adding, !adding.isBusy else { return }
        calendar.adding = AddingCalendar(way: adding.way, isBusy: true)
        do throws(MailError) {
            let source = try await host.call(call)
            await calendarAdded(source)
        } catch .calendar(.elsewhere(let url)) {
            calendar.adding?.isBusy = false
            calendar.adding?.elsewhere = url
        } catch {
            if case .mailAccount(let id, let email) = adding.way, appPasswords[id] == .google, let why = Self.googleRefusal(error) {
                // Its mail's password is no use there: another can be entered, unless its page
                // was closed meanwhile.
                guard calendar.adding?.way == adding.way else { return }
                calendar.adding = AddingCalendar(way: .google(user: email), refusal: why)
            } else {
                refuseAdding((ofGoogle ? Self.googleRefusal(error) : nil) ?? error.message)
            }
        }
    }

    /// Google's server for calendars, as the engine is asked for it: it knows the address there.
    private nonisolated static let googleServer = "google.com"

    /// `server` is one of Google's, by the host of its address: the ones the engine takes for it.
    nonisolated static func isGoogles(_ server: String) -> Bool {
        let server = server.trimmingCharacters(in: .whitespacesAndNewlines)
        let address = server.contains("://") ? server : "https://" + server
        guard let host = URL(string: address)?.host()?.lowercased() else { return false }
        return [googleServer, "gmail.com", "googlemail.com"].contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// What Google's no means for an app password; nil for what is not about Google, such as no
    /// network.
    private static func googleRefusal(_ error: MailError) -> String? {
        guard case .calendar(let problem) = error else { return nil }
        return switch problem {
        case .signIn: String(localized: "Google did not take that app password. Make a new one for this account and try again.")
        case .refused, .gone, .noCalendars: String(localized: "Google did not open this account’s calendars to Mirador. You can still add one by its secret link.")
        default: nil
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

    // MARK: With the mail of an account

    /// The calendars of the Microsoft accounts whose mail is here come with it, each account's
    /// once, where its sign-in was for both, and those of a Google account once it took an app
    /// password; the others' are offered. Asks no server when there is nothing to look for.
    func bringMailCalendars() async {
        guard let host, let found = await engine(work: { try $0.bringMailCalendars() }) else { return }
        // Microsoft's only where this build can come back from its page.
        calendar.offers = found.offers.filter { $0.provider == nil || host.oauth.redirect(for: .microsoft) != nil }
        guard !found.added.isEmpty else { return }
        await readCalendar()
        show(Toast(icon: .calendar, text: String(localized: "The calendars of \(found.added.formatted(.list(type: .and))) are in Calendar.")))
        await syncCalendars()
    }

    /// An offer taken: at Google with the app password its mail has, on the calendars' page, else
    /// on Microsoft's page, asked for the calendars. That covers the screen, so the calendars'
    /// own opens only to say what went wrong.
    func addOfferedCalendars(_ offer: CalendarMailLogin, authenticate: WebAuthenticator) async {
        if offer.provider == nil {
            startAdding(.mailAccount(id: offer.accountId, email: offer.email))
            calendar.sheet = .calendars
            return
        }
        await signInToCalendars(of: .microsoft, hint: offer.email, authenticate: authenticate)
        guard let adding = calendar.adding, calendar.sheet != .calendars else { return }
        if adding.refusal == nil { calendar.adding = nil } else { calendar.sheet = .calendars }
    }

    /// An offer turned down: not made again. They can still be added with the others.
    func declineMailCalendars(_ offer: CalendarMailLogin) async {
        calendar.offers.removeAll { $0.accountId == offer.accountId }
        await engine(report: true) { try $0.declineMailCalendars(accountId: offer.accountId) }
    }

    /// A mail account left Mirador: the calendars that used its sign-in went with it.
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
