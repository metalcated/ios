import Foundation
import MiradorCore
import UserNotifications

/// A reminder of an event as Mirador shows it, before it becomes a `UNNotificationRequest`:
/// which event, what it says, and when it shows.
nonisolated struct EventAlert: Equatable, Sendable, Identifiable {
    /// Says which event it opens (`NotificationID.parseEvent`), and when it shows: an event
    /// can have several reminders.
    let id: String
    let title: String
    let body: String
    let fireDate: Date
    /// It goes with this device's clock (whole days: "at nine that day"), rather than with a
    /// moment that is another time in another zone.
    let followsClock: Bool
    let sound: NotificationSoundOption

    /// How far ahead the reminders are handed to iOS: a refresh sets those that follow.
    static let ahead: TimeInterval = 14 * 24 * 60 * 60
    /// iOS keeps 64 of an app's notifications waiting, the soonest; the snoozes' returns are
    /// among them.
    static let most = 40

    init(_ reminder: EventReminder, sound: NotificationSoundOption) {
        let event = reminder.event
        id = NotificationID.event(calendar: event.key.calendarId, address: event.key.address, occurrence: event.occurrence, at: reminder.atMs)
        fireDate = Date(milliseconds: reminder.atMs)
        title = event.shownTitle
        followsClock = event.isAllDay
        self.sound = sound
        // Its times when it shows on the day it starts, with the day else.
        let isThatDay = !event.isAllDay && Day(event.start) == Day(fireDate)
        let time = isThatDay
            ? CalendarWords.times(event.start, event.end)
            : CalendarWords.when(event.start, event.end, isAllDay: event.isAllDay, short: true)
        body = [time, event.place].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// For iOS, which shows it at its time, also when Mirador is closed.
    var request: UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.threadIdentifier = "calendar"
        content.sound = sound.notificationSound
        var parts: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute, .second]
        if !followsClock { parts.insert(.timeZone) }
        let trigger = UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents(parts, from: fireDate), repeats: false)
        return UNNotificationRequest(identifier: id, content: content, trigger: trigger)
    }
}
