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

    private init(calendar: Calendar, days: Int, time: Int) {
        self.calendar = calendar
        self.days = days
        self.time = time
    }

    /// Nur die Uhrzeit bzw. nur die Tage.
    var timeOnly: SeriesShift { SeriesShift(calendar: calendar, days: 0, time: time) }
    var daysOnly: SeriesShift { SeriesShift(calendar: calendar, days: days, time: 0) }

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

    /// Ende einer Serie. Der Tagesschluss (so schreibt es der Editor) bleibt Tagesschluss.
    fileprivate func until(_ date: Date) -> Date {
        Self.secondsOfDay(date, calendar) == 86_399 ? daysOnly(date) : self(date)
    }
}

nonisolated extension RecurrenceRule {
    /// Gleiche Tage, nur vielleicht ein anderes Ende.
    func hasSamePattern(as other: RecurrenceRule) -> Bool {
        func pattern(_ rule: RecurrenceRule) -> RecurrenceRule {
            var rule = rule
            (rule.count, rule.until) = (nil, nil)
            rule.byDay.sort { ($0.weekday, $0.ordinal ?? 0) < ($1.weekday, $1.ordinal ?? 0) }
            return rule
        }
        return pattern(self) == pattern(other)
    }

    /// Dieselbe Regel für die verschobene Serie: aus „jeden Montag“ wird „jeden Dienstag“. `nil`, wenn das
    /// nicht eindeutig geht, z. B. bei „jeden zweiten Montag im Monat“.
    /// - Parameter start: bisheriger Beginn der Serie.
    func moved(by shift: SeriesShift, seriesStart start: Date) -> RecurrenceRule? {
        var rule = self
        rule.until = until.map(shift.until)
        let calendar = shift.calendar
        let old = calendar.startOfDay(for: start)
        let new = calendar.startOfDay(for: shift(start))
        // Ohne feste Tage folgt die Regel dem Beginn der Serie.
        guard old != new, !(byDay.isEmpty && byMonthDay.isEmpty && byMonth.isEmpty) else { return rule }
        guard setPositions.isEmpty, isComputable else { return nil }

        switch frequency {
        case .daily where byMonthDay.isEmpty && byMonth.isEmpty,
             .weekly where byMonthDay.isEmpty && byMonth.isEmpty:
            let days = calendar.dateComponents([.day], from: old, to: new).day ?? 0
            func moved(_ weekday: Int) -> Int { ((weekday - 1 + days) % 7 + 7) % 7 + 1 }
            rule.byDay = byDay.map { Weekday(moved($0.weekday)) }
            // Bei „alle zwei Wochen“ entscheidet der Wochenanfang, welche Tage zusammengehören.
            if frequency == .weekly, interval > 1 { rule.weekStart = moved(weekStart) }
            return rule
        case .monthly where byDay.isEmpty && byMonth.isEmpty && byMonthDay == [calendar.component(.day, from: old)],
             .yearly where byDay.isEmpty && byMonth.count < 2
                && (byMonth.first ?? calendar.component(.month, from: old)) == calendar.component(.month, from: old)
                && (byMonthDay.isEmpty || byMonthDay == [calendar.component(.day, from: old)]):
            if !byMonthDay.isEmpty { rule.byMonthDay = [calendar.component(.day, from: new)] }
            if !byMonth.isEmpty { rule.byMonth = [calendar.component(.month, from: new)] }
            return rule
        default:
            return nil
        }
    }
}
