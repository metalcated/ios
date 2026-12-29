import MiradorCore
import SwiftUI

extension View {
    /// The window's part of the calendar: what it opens over any screen, its syncing and its
    /// reminders while Mirador is in front, and the changes a server would not take.
    func keepsCalendar() -> some View {
        modifier(CalendarUpkeep())
            .calendarDemo()
    }
}

private struct CalendarUpkeep: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        @Bindable var app = app
        content
            .sheet(isPresented: $app.showsCalendarSheet, onDismiss: app.calendarSheetClosed) {
                CalendarSheetView()
            }
            .task(id: scenePhase == .active && app.phase == .signedIn) {
                guard scenePhase == .active, app.phase == .signedIn else { return }
                await app.keepCalendarCurrent()
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange).receive(on: RunLoop.main)) { _ in
                Task { await app.clockChanged() }
            }
            .alert("Not saved on the server", isPresented: showsRefused, presenting: app.calendar.list?.refused) { _ in
                Button("OK") { Task { await app.refusedChangesSeen() } }
            } message: { refused in
                Text(verbatim: refused.map(Self.words).joined(separator: "\n\n"))
            }
    }

    /// OK takes the notice away, once the engine has forgotten it.
    private var showsRefused: Binding<Bool> {
        Binding { app.showsRefusedChanges } set: { _ in }
    }

    private static func words(_ change: RefusedEventChange) -> String {
        let title = change.title.isEmpty ? String(localized: "(No title)") : change.title
        return String(localized: "“\(title)” was not saved on the server. \(MailError.calendarMessage(change.problem))")
    }
}

private extension View {
    @ViewBuilder
    func calendarDemo() -> some View {
        #if DEBUG
        modifier(CalendarDemo())
        #else
        self
        #endif
    }
}

#if DEBUG
/// What the calendar opens at launch, for screenshots: `-Tab calendar -CalendarOpen edit`
/// (`event`, `new`, `calendars`, `add`, `google`, `google-link`, `account`, `offer`,
/// `google-offer`, `none`), in the view `-Calendar.Span week` keeps.
private struct CalendarDemo: ViewModifier {
    @Environment(AppModel.self) private var app
    private static let offer = CalendarMailLogin(accountId: SampleData.work.id, email: SampleData.work.email, provider: .microsoft)

    func body(content: Content) -> some View {
        content.task(id: app.phase) {
            guard app.phase == .signedIn, let open = DemoLaunch.string("CalendarOpen") else { return }
            try? await Task.sleep(for: .seconds(1))
            let row = app.calendar.on(app.calendar.today).first { $0.writable && !$0.isLong } ?? app.calendar.on(app.calendar.today).first
            switch open {
            case "event": if let row { await app.openEvent(row) }
            case "edit": if let row { await app.editEvent(row) }
            case "new": await app.startEvent()
            case "calendars": app.calendar.sheet = .calendars
            case "add":
                app.calendar.sheet = .calendars
                app.startAdding(.account)
            case "google":
                app.calendar.sheet = .calendars
                app.startAdding(.google())
            case "google-link":
                app.calendar.sheet = .calendars
                app.startAdding(.link(ofGoogle: true))
            case "account":
                app.calendar.sheet = .calendars
                app.startAdding(.edit(source: "account", server: "https://caldav.riangle.com", user: SampleData.work.email))
            case "offer":
                app.calendar.offers = [Self.offer]
                app.calendar.sheet = .calendars
            case "google-offer":
                app.calendar.offers = [CalendarMailLogin(accountId: SampleData.personal.id, email: SampleData.personal.email, provider: nil)]
                app.calendar.sheet = .calendars
            case "none":
                app.calendar.list = CalendarList(sources: [], calendars: [], refused: [], updatedMs: nil)
                app.calendar.offers = [Self.offer]
            default: break
            }
        }
    }
}
#endif
