import Foundation

struct TodayWidgetSnapshot: Codable, Equatable {
    static let kind = "DuewispToday"
    private static let group = "group.com.duewisp.app"
    private static let filename = "today-widget.json"

    struct Item: Codable, Equatable {
        let title: String
        var id: String? = nil
        var folderID: String? = nil
        let dueDate: Date?
        let availableAt: Date?
        var completionUnlockAt: Date? = nil
        var isDateOnly: Bool? = nil
        var hasAlarm: Bool? = nil
        var calendarDay: Date? = nil
    }

    struct Folder: Codable, Equatable {
        let id: String
        let name: String
    }

    var folders: [Folder]? = nil
    var items: [Item]
    var calendarItems: [Item]? = nil
    var completedCalendarIDs: [String]? = nil
    /// Upcoming days of repeating reminders, projected by the app for the Lock Screen calendar.
    var repeatDays: [Date]? = nil
    /// Days with calendar events of the kinds enabled in the app's Calendar settings.
    var calendarDays: [Date]? = nil
    /// When reminders were completed recently, for the Today progress ring.
    var completionDates: [Date]? = nil

    static var fileURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent(filename)
    }

    static func read() -> Self? {
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    func dueReminders(at date: Date, calendar: Calendar = .current) -> [Item] {
        items.filter {
            ($0.availableAt ?? .distantPast) <= date &&
                $0.dueDate.map { calendar.compare($0, to: date, toGranularity: .day) != .orderedDescending } == true
        }
    }

    /// Start-of-day dates that have an open reminder due, including projected repeats.
    func reminderDays(calendar: Calendar = .current) -> Set<Date> {
        Set((items.compactMap(\.dueDate) + (repeatDays ?? []) + (calendarDays ?? [])).map { calendar.startOfDay(for: $0) })
    }

    /// Share of today's items that are done (0...1), or nil when nothing was due today.
    func progress(on date: Date, calendar: Calendar = .current) -> Double? {
        let done = completedCount(on: date, calendar: calendar)
        let total = done + dueItems(at: date, calendar: calendar).count
        return total == 0 ? nil : Double(done) / Double(total)
    }

    /// Items finished today: reminders completed today plus today's calendar events marked done.
    func completedCount(on date: Date, calendar: Calendar = .current) -> Int {
        let reminders = (completionDates ?? []).filter { calendar.isDate($0, inSameDayAs: date) }.count
        let doneIDs = Set(completedCalendarIDs ?? [])
        let events = (calendarItems ?? []).filter { item in
            guard let day = item.calendarDay, let id = item.id else { return false }
            return calendar.isDate(day, inSameDayAs: date) && doneIDs.contains(id)
        }.count
        return reminders + events
    }

    func dueItems(at date: Date, calendar: Calendar = .current) -> [Item] {
        let completedIDs = Set(completedCalendarIDs ?? [])
        let events = (calendarItems ?? []).filter { item in
            guard let day = item.calendarDay, let id = item.id else { return false }
            return calendar.isDate(day, inSameDayAs: date) && !completedIDs.contains(id)
        }
        return dueReminders(at: date, calendar: calendar) + events
    }
}
