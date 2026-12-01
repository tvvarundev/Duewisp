import Foundation

@MainActor
enum RelativeScheduleLabel {
    private static let formatter = RelativeDateTimeFormatter()

    static func text(for date: Date, from now: Date, dateOnly: Bool, calendar: Calendar = .current) -> String {
        let start = dateOnly ? calendar.startOfDay(for: now) : now
        let end = dateOnly ? calendar.startOfDay(for: date) : date
        if start == end {
            return dateOnly ? String(localized: "Today") : String(localized: "Now")
        }

        let units: [Calendar.Component] = dateOnly ? [.year, .month, .day] : [.year, .month, .day, .hour, .minute]
        let elapsed = calendar.dateComponents(Set(units), from: start, to: end)
        for unit in units {
            guard let value = elapsed.value(for: unit), value != 0 else { continue }
            var relative = DateComponents()
            relative.setValue(value, for: unit)
            return formatter.localizedString(from: relative)
        }
        return end > start ? String(localized: "In less than a minute") : String(localized: "Just now")
    }
}
