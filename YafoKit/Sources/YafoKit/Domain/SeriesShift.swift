import Foundation

/// Verschiebung einer Serie in Kalendertagen und Uhrzeit statt in Sekunden, damit die Uhrzeit auch
/// über die Zeitumstellung hinweg stimmt.
nonisolated struct SeriesShift {
    let calendar: Calendar
    let days: Int
    /// Änderung der Uhrzeit in Sekunden.
    let time: Int

    /// - Parameter calendar: Kalender der Serie, siehe `Event.seriesCalendar`.
    init(from old: Date, to new: Date, calendar: Calendar) {
        self.calendar = calendar
        days = calendar.dateComponents([.day], from: calendar.startOfDay(for: old),
                                       to: calendar.startOfDay(for: new)).day ?? 0
        time = Self.secondsOfDay(new, calendar) - Self.secondsOfDay(old, calendar)
    }

    func callAsFunction(_ date: Date) -> Date {
        guard days != 0 || time != 0 else { return date }
        let seconds = Self.secondsOfDay(date, calendar) + time
        let overflow = Int((Double(seconds) / 86_400).rounded(.down))
        let clock = seconds - overflow * 86_400
        guard let day = calendar.date(byAdding: .day, value: days + overflow, to: calendar.startOfDay(for: date))
        else { return date }
        // Wie in `RecurrenceRule.startDates`, damit Ausnahmen genau zu ihrem Vorkommen passen.
        return calendar.date(bySettingHour: clock / 3600, minute: clock / 60 % 60, second: clock % 60, of: day) ?? day
    }

    private static func secondsOfDay(_ date: Date, _ calendar: Calendar) -> Int {
        let time = calendar.dateComponents([.hour, .minute, .second], from: date)
        return (time.hour ?? 0) * 3600 + (time.minute ?? 0) * 60 + (time.second ?? 0)
    }
}
