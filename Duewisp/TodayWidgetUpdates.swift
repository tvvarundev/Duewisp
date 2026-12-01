import Foundation
import OSLog
import SwiftData
import UserNotifications
import WidgetKit

enum TodayWidgetUpdates {
    static let badgesEnabledKey = "showsAppIconBadge"
    @MainActor private static var pendingBadgeUpdate: Task<Void, Never>?

    @MainActor
    static func updateBadgePreference() {
        updateBadge(requestPermission: UserDefaults.standard.bool(forKey: badgesEnabledKey))
    }

    @MainActor
    private static func updateBadge(requestPermission: Bool = false) {
        let previous = pendingBadgeUpdate
        pendingBadgeUpdate = Task {
            await previous?.value
            let center = UNUserNotificationCenter.current()
            let preferences = UserDefaults.standard
            do {
                if requestPermission, preferences.bool(forKey: badgesEnabledKey) {
                    _ = try await center.requestAuthorization(options: [.badge])
                }
                guard await center.notificationSettings().badgeSetting == .enabled else { return }
                let count: Int
                if preferences.bool(forKey: badgesEnabledKey) {
                    guard let snapshot = TodayWidgetSnapshot.read() else { return }
                    count = snapshot.dueReminders(at: .now).count
                } else {
                    count = 0
                }
                try await center.setBadgeCount(count)
            } catch {
                Logger(subsystem: "com.duewisp.app", category: "Badge")
                    .error("Could not update the app icon badge: \(error.localizedDescription, privacy: .private)")
            }
        }
    }

    /// After a widget's own button changes the data, WidgetKit reloads only the widget that was
    /// tapped, so the other Duewisp widgets (Today, Calendar, Lock Screen) are reloaded here.
    @MainActor
    static func reloadOtherWidgets(except kind: String?) {
        WidgetCenter.shared.getCurrentConfigurations { result in
            guard case .success(let widgets) = result else { return }
            for other in Set(widgets.map(\.kind)) where other != kind {
                WidgetCenter.shared.reloadTimelines(ofKind: other)
            }
        }
    }

    @MainActor
    static func recordCompletion(
        id: String, isCalendarEvent: Bool, from context: ModelContext
    ) {
        guard let url = TodayWidgetSnapshot.fileURL,
              var snapshot = TodayWidgetSnapshot.read() else {
            refresh(from: context, reloadTimeline: false)
            return
        }

        if isCalendarEvent {
            var completedIDs = Set(snapshot.completedCalendarIDs ?? [])
            guard completedIDs.insert(id).inserted else { return }
            snapshot.completedCalendarIDs = completedIDs.sorted()
        } else {
            guard let index = snapshot.items.firstIndex(where: { $0.id == id }) else {
                refresh(from: context, reloadTimeline: false)
                return
            }
            snapshot.items.remove(at: index)
            snapshot.completionDates = (snapshot.completionDates ?? []) + [.now]
        }

        do {
            try JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
            if UserDefaults.standard.bool(forKey: badgesEnabledKey) { updateBadge() }
        } catch {
            refresh(from: context, reloadTimeline: false)
        }
    }

    /// Days in the next six weeks when a regularly repeating reminder comes due again,
    /// so the Lock Screen and Home Screen calendars can mark them before those occurrences exist.
    /// Only future days are projected (an overdue repeat must not fill in past days),
    /// and daily repeats are skipped because they would mark every day.
    private static func repeatDays(for reminders: [Reminder], now: Date = .now, calendar: Calendar = .current) -> [Date] {
        guard let end = calendar.date(byAdding: .day, value: 42, to: now) else { return [] }
        let today = calendar.startOfDay(for: now)
        var days = Set<Date>()
        for reminder in reminders where reminder.hasScheduledNextOccurrence != true {
            guard ReminderRepeatMode(rawValue: reminder.repeatMode ?? "") == .regularly,
                  let unit = ReminderRepeatUnit(rawValue: reminder.repeatUnit ?? ""),
                  let interval = reminder.repeatInterval,
                  !(unit == .days && interval == 1),
                  var due = reminder.dueDate else { continue }
            let anchor = reminder.repeatAnchor ?? due
            // Start from today so an overdue repeat jumps straight to its next future occurrence.
            var after = max(due, today.addingTimeInterval(-1))
            for _ in 0..<60 {
                guard let next = ReminderRepeatMode.regularly.nextDate(
                    dueDate: due, anchor: anchor, completedAt: after, interval: interval, unit: unit,
                    endsOn: reminder.repeatEndDate, calendar: calendar
                ), next > due, next <= end else { break }
                days.insert(calendar.startOfDay(for: next))
                due = next
                after = next
            }
        }
        return days.sorted()
    }

    @MainActor
    static func refresh(
        from context: ModelContext,
        calendarItems: [TodayWidgetSnapshot.Item]? = nil,
        calendarDays: [Date]? = nil,
        reloadTimeline: Bool = true
    ) {
        guard let url = TodayWidgetSnapshot.fileURL else { return }

        do {
            let query = FetchDescriptor<Reminder>(
                predicate: #Predicate { !$0.isCompleted && $0.deletedAt == nil },
                sortBy: [SortDescriptor(\Reminder.dueDate), SortDescriptor(\Reminder.createdAt)]
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            let reminders = try context.fetch(query)
            let items = try reminders.map { reminder in
                TodayWidgetSnapshot.Item(
                    title: reminder.title,
                    id: try encoder.encode(reminder.persistentModelID).base64EncodedString(),
                    folderID: try reminder.folder.map { try encoder.encode($0.persistentModelID).base64EncodedString() },
                    dueDate: reminder.dueDate,
                    availableAt: reminder.availableAt,
                    completionUnlockAt: reminder.completionUnlockAt,
                    isDateOnly: reminder.isDateOnly == true,
                    hasAlarm: reminder.alarmID != nil && reminder.alarmStopped != true
                )
            }
            let folders = try context.fetch(FetchDescriptor<ReminderFolder>(sortBy: [SortDescriptor(\.name)])).map {
                TodayWidgetSnapshot.Folder(id: try encoder.encode($0.persistentModelID).base64EncodedString(), name: $0.name)
            }
            let previous = TodayWidgetSnapshot.read()
            let events = calendarItems ?? previous?.calendarItems ?? []
            let eventIDs = Set(events.compactMap(\.id))
            var completedIDs: [String] = []
            if !eventIDs.isEmpty {
                let completions = FetchDescriptor<Reminder>(
                    predicate: #Predicate { $0.calendarOccurrenceID != nil && $0.deletedAt == nil }
                )
                completedIDs = Set(try context.fetch(completions).compactMap(\.calendarOccurrenceID))
                    .intersection(eventIDs).sorted()
            }
            let repeats = repeatDays(for: reminders)
            let dayStart = Calendar.current.startOfDay(for: .now)
            let completedToday = FetchDescriptor<Reminder>(
                predicate: #Predicate { $0.isCompleted && $0.deletedAt == nil && $0.completedAt != nil }
            )
            let completionDates = try context.fetch(completedToday)
                .compactMap(\.completedAt).filter { $0 >= dayStart }.sorted()
            let days = calendarDays ?? previous?.calendarDays ?? []
            let snapshot = TodayWidgetSnapshot(
                folders: folders,
                items: items,
                calendarItems: events.isEmpty ? nil : events,
                completedCalendarIDs: completedIDs.isEmpty ? nil : completedIDs,
                repeatDays: repeats.isEmpty ? nil : repeats,
                calendarDays: days.isEmpty ? nil : days,
                completionDates: completionDates.isEmpty ? nil : completionDates
            )
            if previous != snapshot {
                try JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
                if reloadTimeline { WidgetCenter.shared.reloadAllTimelines() }
            }
            if UserDefaults.standard.bool(forKey: badgesEnabledKey) { updateBadge() }
        } catch {
            Logger(subsystem: "com.duewisp.app", category: "Widget")
                .error("Could not refresh the Today widget: \(error.localizedDescription, privacy: .private)")
        }
    }
}
