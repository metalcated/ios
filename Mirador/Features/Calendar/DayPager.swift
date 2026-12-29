import SwiftUI

/// Pages of days side by side, a swipe apart: months, weeks or single days. A swipe moves the
/// day in front, and another day picked moves the pages.
struct DayPager<Page: View>: View {
    /// The day in front.
    let day: Day
    /// Which page a day is on, and the day a page brings in front.
    let pageOf: (Day) -> Int
    let dayOf: (Int) -> Day
    let show: (Day) -> Void
    @ViewBuilder let page: (Int) -> Page
    /// The page on screen.
    @State private var shown: Int?

    /// As many pages before the first one as after it: centuries of months, decades of days.
    private let reach = 6_000

    init(
        day: Day, pageOf: @escaping (Day) -> Int, dayOf: @escaping (Int) -> Day, show: @escaping (Day) -> Void,
        @ViewBuilder page: @escaping (Int) -> Page
    ) {
        self.day = day
        self.pageOf = pageOf
        self.dayOf = dayOf
        self.show = show
        self.page = page
        _shown = State(initialValue: pageOf(day))
    }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(-reach...reach, id: \.self) { index in
                    page(index).containerRelativeFrame([.horizontal, .vertical])
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $shown)
        .scrollIndicators(.hidden)
        // The pages beside it stay out of the safe area, where the clock is on an unfolded Duo.
        .clipped()
        .contentShape(.rect)
        .onScrollPhaseChange { _, phase in
            guard phase == .idle, let shown, pageOf(day) != shown else { return }
            show(dayOf(shown))
        }
        .onChange(of: day) { _, day in
            let wanted = pageOf(day)
            guard let shown, shown != wanted else { return }
            // The next page slides in; one further away is there at once.
            if abs(shown - wanted) == 1 {
                withAnimation(.smooth) { self.shown = wanted }
            } else {
                self.shown = wanted
            }
        }
    }
}

extension EnvironmentValues {
    /// What covers the foot of the calendar's lists and grids: the tab bar and the home
    /// indicator. They scroll under it, and their last row clear of it.
    @Entry var calendarFoot: CGFloat = 0
}
