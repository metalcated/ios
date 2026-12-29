import AuthenticationServices
import MiradorCore
import SwiftUI

/// The calendar: a month, the hours of a few days or of one, or a list, with the buttons over
/// them. The phone's month has dots and the day's events under it; a wide window's has the
/// events in the grid, and its week seven days.
struct CalendarView: View {
    /// A New event button in the bar, where the tab bar has none.
    var showsNewEvent = false
    /// Before the title: the iPad's Show sidebar, while that is hidden.
    var leading: ListColumn.SidebarButton?
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.tabBarRoom) private var tabBarRoom
    @Environment(\.tabReselections) private var reselections
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var width: CGFloat = 0
    @State private var bottomInset: CGFloat = 0
    @State private var hours: HoursPlace?
    @State private var isSearching = false
    @State private var query = ""
    @FocusState private var isTyping: Bool

    /// The narrowest window with the events in the month's grid.
    private static let wideWidth: CGFloat = 600
    /// And the narrowest with the views beside the title.
    private static let oneBarWidth: CGFloat = 740
    /// As wide as the longest month and its year.
    private static let monthWidth: CGFloat = 140

    private var calendar: CalendarState { app.calendar }
    private var isWide: Bool { width >= Self.wideWidth }
    private var isOneBar: Bool { width >= Self.oneBarWidth }

    var body: some View {
        VStack(spacing: 0) {
            bar
            if isSearching {
                TemplateSearchField(query: $query, prompt: "Find an event", isFocused: $isTyping)
                    .padding(.bottom, 12)
            } else if !isOneBar {
                spans
                    .padding(.horizontal, FloatingChrome.margin)
                    .padding(.bottom, 10)
            }
            // Not before its width is known: the phone's month would flash up on an iPad.
            if width > 0 {
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea(.container, edges: .bottom)
                    .environment(\.calendarFoot, tabBarRoom + bottomInset)
            } else {
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.bgList.ignoresSafeArea())
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // Without the keyboard: its height in the room under the list laid the list out without end.
        .background {
            Color.clear
                .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { bottomInset = $0 }
                .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        .task(id: scenePhase == .active) {
            guard scenePhase == .active else { return }
            await app.calendarShown()
        }
        .task(id: query) { await app.searchCalendar(query) }
        // Its tab tapped again: back to today.
        .onChange(of: reselections) { _, _ in app.showToday() }
    }

    // MARK: The bar

    private var bar: some View {
        HStack(spacing: FloatingChrome.itemGap) {
            if let leading {
                GlassIconButton(icon: .sidebar, label: leading.label, action: leading.action)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: title)
                    .miradorText(.headline)
                    .foregroundStyle(Color.textPrimary)
                if let status {
                    status
                        .textCase(.uppercase)
                        .miradorText(.overline)
                        .foregroundStyle(Color.textTertiary)
                        .minimumScaleFactor(0.8)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if isOneBar { spans.frame(maxWidth: 380) }
            GlassIconButton(icon: isSearching ? .x : .search, label: isSearching ? "Close" : "Find an event") { setSearching(!isSearching) }
            GlassIconButton(icon: .layers, label: "Calendars") { app.calendar.sheet = .calendars }
            today
            if showsNewEvent {
                GlassIconButton(icon: .plus, label: "New event") { Task { await app.startEvent() } }
            }
        }
        .padding(.leading, leading?.leadingInset ?? FloatingChrome.margin)
        .padding(.trailing, FloatingChrome.margin)
        .frame(minHeight: FloatingChrome.itemSize)
        // As the other screens' bars: beyond this the month is cut and the icons leave their circles.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.bottom, 10)
    }

    private var spans: some View {
        SegmentedControl(options: CalendarSpan.allCases, selection: Binding { calendar.span } set: { app.showDay(calendar.day, in: $0) }) { span in
            switch span {
            case .month: Text("Month")
            case .week: isWide ? Text("Week") : Text("3 days")
            case .day: Text("Day")
            case .agenda: Text("Agenda")
            }
        }
    }

    /// Back to today, its number on it.
    private var today: some View {
        Button { app.showToday() } label: {
            Text(verbatim: calendar.today.ofMonth.formatted())
                .miradorText(.subheadMedium)
                .foregroundStyle(Color.accent)
                .frame(width: GlassIconButton.size, height: GlassIconButton.size)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(Text(verbatim: "\(String(localized: "Today")), \(CalendarWords.day(calendar.today))"))
    }

    private var title: String {
        // The first of the days side by side, which the day in front may not be.
        let first = calendar.span == .week ? pages(isWide ? 7 : 3).first(with: calendar.day) : calendar.day
        // "Dec 2026" where large text, or the bar beside a phone's sidebar, would cut the full name.
        if !isWide, dynamicTypeSize > .xLarge || titleRoom < Self.monthWidth { return CalendarWords.shortMonth(first) }
        guard calendar.span == .week else { return CalendarWords.month(first) }
        return CalendarWords.months(from: first, to: first.adding(isWide ? 6 : 2))
    }

    /// What the bar's buttons leave the title.
    private var titleRoom: CGFloat {
        let buttons: CGFloat = leading == nil ? 3 : 4
        return width - 2 * FloatingChrome.margin - buttons * (GlassIconButton.size + FloatingChrome.itemGap)
    }

    private var status: Text? {
        guard calendar.syncs else { return nil }
        if calendar.isSyncing { return Text("Syncing the calendars") }
        guard isWide, let at = calendar.list?.updatedMs else { return nil }
        return Text("Synced at \(CalendarWords.time(Date(milliseconds: at)))")
    }

    private func setSearching(_ on: Bool) {
        isSearching = on
        isTyping = on
        if !on { query = "" }
    }

    // MARK: What is under it

    @ViewBuilder
    private var content: some View {
        if isSearching {
            found
        } else if calendar.isEmpty {
            NoCalendars(offers: calendar.offers) { app.calendar.sheet = .calendars }
        } else {
            switch calendar.span {
            case .month where isWide: wideMonths
            case .month: months.dynamicTypeSize(...DynamicTypeSize.xxLarge)
            case .week: days(isWide ? 7 : 3)
            case .day: days(1)
            case .agenda: AgendaView(calendar: calendar, open: open, later: app.showLaterEvents)
            }
        }
    }

    private func open(_ event: EventRow) { Task { await app.openEvent(event) } }

    private func write(_ start: DayTime, _ allDay: Bool = false) { Task { await app.startEvent(at: start, allDay: allDay) } }

    /// Months counted from year 0.
    private static func month(_ day: Day) -> Int { day.year * 12 + day.month - 1 }

    /// A month swiped to: today in its own, else its first day.
    private func day(inMonth month: Int) -> Day {
        month == Self.month(calendar.today) ? calendar.today : Day(year: month / 12, month: month % 12 + 1, day: 1)
    }

    private func pagesOfMonths(@ViewBuilder _ page: @escaping (Day) -> some View) -> some View {
        // Counted from this month: the pager's pages are around 0.
        let now = Self.month(Day(.now))
        return DayPager(day: calendar.day, pageOf: { Self.month($0) - now }, dayOf: { day(inMonth: $0 + now) }, show: { app.showDay($0) }) { index in
            page(Day(year: (index + now) / 12, month: (index + now) % 12 + 1, day: 1))
        }
    }

    private var wideMonths: some View {
        pagesOfMonths { month in
            WideMonth(month: month, calendar: calendar, open: open, show: { app.showDay($0, in: .day) }, write: { write(DayTime($0, minutes: 9 * 60)) })
        }
    }

    private var months: some View {
        PhoneMonth(calendar: calendar, open: open) { number in
            pagesOfMonths { month in
                MonthOfDots(month: month, calendar: calendar) { app.showDay($0) }
            }
            .frame(height: MonthOfDots.height(number: number))
        }
    }

    private func pages(_ count: Int) -> CalendarLayout.DayPages {
        CalendarLayout.DayPages(count: count, today: calendar.today, firstWeekday: CalendarLayout.firstWeekday())
    }

    private func days(_ count: Int) -> some View {
        let place = hours ?? HoursPlace(day: calendar.day)
        let pages = pages(count)
        return DayPager(day: calendar.day, pageOf: pages.page(of:), dayOf: pages.first(of:), show: { app.showDay($0) }) { index in
            HoursView(
                days: pages.days(of: index), calendar: calendar, place: place, isFront: pages.page(of: calendar.day) == index,
                open: open, show: { app.showDay($0, in: .day) }, write: write
            )
        }
        .onAppear { if hours == nil { hours = place } }
        // Another count is another set of pages.
        .id(pages)
    }

    // MARK: Search

    @ViewBuilder
    private var found: some View {
        if let found = calendar.found {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if found.isEmpty {
                        Text("No event matches “\(calendar.query)”.")
                            .miradorText(.subhead)
                            .foregroundStyle(Color.textTertiary)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 8)
                    }
                    ForEach(found, id: \.listID) { event in
                        EventLine(event: event, day: nil) {
                            isTyping = false
                            open(event)
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.immediately)
            .contentMargins(.bottom, tabBarRoom + bottomInset, for: .scrollContent)
        } else {
            Color.clear
        }
    }
}

/// The phone's month over the events of the day picked in it.
private struct PhoneMonth<Months: View>: View {
    let calendar: CalendarState
    let open: (EventRow) -> Void
    @ViewBuilder let months: (_ number: CGFloat) -> Months
    @ScaledMetric(relativeTo: .subheadline) private var number: CGFloat = DayNumber.size

    var body: some View {
        VStack(spacing: 0) {
            months(number)
            Divider().overlay(Color.borderSubtle)
            DayList(calendar: calendar, open: open)
        }
    }
}

/// No calendar yet: what the calendar is for, and the way to add one. Those of a Microsoft
/// account whose mail is here are offered first.
private struct NoCalendars: View {
    let offers: [CalendarMailLogin]
    let add: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @Environment(\.calendarFoot) private var foot
    /// The visible height: a short page sits in the middle, and a taller one scrolls.
    @State private var visible: CGFloat = 0

    var body: some View {
        ScrollView {
            page.frame(maxWidth: .infinity, minHeight: visible)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onScrollGeometryChange(for: CGFloat.self) { $0.containerSize.height - $0.contentInsets.top - $0.contentInsets.bottom } action: { _, height in
            visible = max(0, height)
        }
    }

    private var page: some View {
        VStack(spacing: 0) {
            ForEach(offers, id: \.accountId) { offer in
                OfferCard(offer: offer) {
                    let authenticate = webAuthenticationSession.authenticator
                    Task { await app.addOfferedCalendars(offer, authenticate: authenticate) }
                }
                .frame(maxWidth: 420)
                .padding(.bottom, 28)
            }
            Icon(.calendar, size: 40).foregroundStyle(Color.accent)
            Text("Your calendar, beside your mail")
                .miradorText(.title)
                .foregroundStyle(Color.textPrimary)
                .padding(.top, 16)
                .accessibilityAddTraits(.isHeader)
            Text("Add the calendars of an account, one shared by link, or one kept only on this device.")
                .miradorText(.subhead)
                .foregroundStyle(Color.textSecondary)
                .frame(maxWidth: 420)
                .padding(.top, 8)
                .padding(.bottom, 20)
            PrimaryButton("Add a calendar", action: add).frame(maxWidth: 320)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 32)
        .padding(.bottom, foot)
    }
}
