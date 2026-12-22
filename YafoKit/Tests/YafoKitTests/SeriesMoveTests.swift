import CoreData
import Foundation
import Testing
@testable import YafoKit

/// Serien mit festen Wochentagen oder Monatstagen in der Regel, z. B. aus einem Import.
@Suite struct SeriesMoveTests {
    let persistence: PersistenceController
    let repository: Repository
    let calendar: EventCalendar
    let cal = Calendar.current

    init() throws {
        persistence = try PersistenceController.makeTemporary()
        repository = Repository(persistence: persistence)
        calendar = repository.ensurePersonalCalendar(name: "Ich")
    }

    /// November 2026 beginnt mit einem Sonntag; der 2. ist ein Montag.
    func nov(_ day: Int, _ hour: Int = 17) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))!
    }

    func series(_ rule: String, from day: Int = 2) -> Event {
        repository.createEvent(title: "Training", start: nov(day), end: nov(day, 18), isAllDay: false, in: calendar,
                               recurrenceRule: rule, createdBy: nil)
    }

    /// Alle Vorkommen bis zum Ende der fünften Woche, als Tage im November (31 = 1. Dezember).
    func days(until last: Int = 34) -> [Int] {
        repository.occurrences(overlapping: DateInterval(start: nov(1, 0), end: nov(last, 23))).map {
            cal.dateComponents([.day], from: nov(1, 0), to: $0.start).day! + 1
        }
    }

    @Test func movingAllMovesTheWeekdays() {
        let event = series("FREQ=WEEKLY;BYDAY=MO,WE")
        repository.delete(event, occurrence: nov(9), scope: .thisOccurrence)
        #expect(days(until: 22) == [2, 4, 11, 16, 18])
        repository.move(event, occurrence: nov(2), toDay: nov(3), scope: .allOccurrences)
        #expect(days(until: 22) == [3, 5, 12, 17, 19])
        #expect(event.recurrenceRule == "FREQ=WEEKLY;BYDAY=TU,TH")
    }

    @Test func movingALaterOccurrenceMovesAll() {
        let event = series("FREQ=WEEKLY;BYDAY=MO")
        repository.move(event, occurrence: nov(9), toDay: nov(10), scope: .allOccurrences)
        #expect(days(until: 22) == [3, 10, 17])
    }

    @Test func movingFutureEventsKeepsTheMovedOne() {
        let event = series("FREQ=WEEKLY;BYDAY=MO;COUNT=4")
        repository.move(event, occurrence: nov(9), toDay: nov(10), scope: .thisAndFollowing)
        #expect(days() == [2, 10, 17, 24])
    }

    @Test func movingKeepsTheNumberOfOccurrences() {
        let event = series("FREQ=WEEKLY;UNTIL=" + RecurrenceRule(frequency: .weekly, until: nov(23)).rruleString
            .components(separatedBy: "UNTIL=")[1])
        #expect(days() == [2, 9, 16, 23])
        repository.move(event, occurrence: nov(2), toDay: nov(4), scope: .allOccurrences)
        #expect(days() == [4, 11, 18, 25])
        // Auch eine spätere Uhrzeit darf den letzten Termin nicht kosten.
        repository.update(event, occurrence: nov(4),
                          with: EventDraft(title: "Training", start: nov(4, 19), end: nov(4, 20), isAllDay: false,
                                           calendar: calendar, recurrenceRule: event.recurrenceRule))
        #expect(days() == [4, 11, 18, 25])
    }

    @Test func endOfDayStaysEndOfDay() throws {
        let lastDay = nov(23, 0).addingTimeInterval(86_399)
        let event = series(RecurrenceRule(frequency: .weekly, until: lastDay).rruleString)
        repository.update(event, occurrence: nov(2),
                          with: EventDraft(title: "Training", start: nov(3, 19), end: nov(3, 20), isAllDay: false,
                                           calendar: calendar, recurrenceRule: event.recurrenceRule))
        #expect(event.rule?.until == nov(24, 0).addingTimeInterval(86_399))
        #expect(days() == [3, 10, 17, 24])
    }

    @Test func biweeklyPairsStayTogether() {
        let event = series("FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,WE")
        #expect(days(until: 34) == [2, 4, 16, 18, 30, 32])
        // Von Montag auf Samstag: aus dem Mittwoch wird der Montag danach.
        repository.move(event, occurrence: nov(2), toDay: nov(7), scope: .allOccurrences)
        #expect(days(until: 34) == [7, 9, 21, 23])
    }

    @Test func movingAnAlreadyMovedOccurrence() {
        let event = series("FREQ=WEEKLY;BYDAY=MO")
        repository.move(event, occurrence: nov(9), toDay: nov(12), scope: .thisOccurrence)
        #expect(days(until: 22) == [2, 12, 16])
        repository.move(event, occurrence: nov(9), toDay: nov(13), scope: .allOccurrences)
        #expect(days(until: 22) == [3, 13, 17])
        repository.move(event, occurrence: nov(10), toDay: nov(14), scope: .thisAndFollowing)
        #expect(days(until: 22) == [3, 14, 18])
    }

    @Test func monthlyByDayOfMonthMoves() {
        let event = series("FREQ=MONTHLY;BYMONTHDAY=2")
        repository.move(event, occurrence: nov(2), toDay: nov(5), scope: .allOccurrences)
        #expect(event.recurrenceRule == "FREQ=MONTHLY;BYMONTHDAY=5")
        let yearly = series("FREQ=YEARLY;BYMONTH=11;BYMONTHDAY=2")
        repository.move(yearly, occurrence: nov(2), toDay: nov(33), scope: .allOccurrences)
        #expect(yearly.recurrenceRule == "FREQ=YEARLY;BYMONTHDAY=3;BYMONTH=12")
    }

    @Test func rulesWithoutAClearMoveKeepTheirDays() {
        // Jeden zweiten Montag im Monat: „einen Tag später“ ist nicht immer der zweite Dienstag.
        let event = series("FREQ=MONTHLY;BYDAY=2MO", from: 9)
        #expect(!repository.canMoveSeries(event, occurrence: nov(9), to: nov(10)))
        #expect(repository.canMoveSeries(event, occurrence: nov(9), to: nov(9, 19)))
        #expect(repository.canMoveSeries(series("FREQ=WEEKLY;BYDAY=MO"), occurrence: nov(9), to: nov(10)))
        repository.update(event, occurrence: nov(9),
                          with: EventDraft(title: "Elternrat", start: nov(10, 19), end: nov(10, 20), isAllDay: false,
                                           calendar: calendar, recurrenceRule: event.recurrenceRule))
        #expect(event.title == "Elternrat")
        #expect(event.start == nov(9, 19))
        #expect(event.recurrenceRule == "FREQ=MONTHLY;BYDAY=2MO")
    }

    @Test func aChangedPatternIsTakenAsChosen() {
        let event = series("FREQ=WEEKLY;BYDAY=MO")
        repository.update(event, occurrence: nov(2),
                          with: EventDraft(title: "Training", start: nov(3), end: nov(3, 18), isAllDay: false,
                                           calendar: calendar, recurrenceRule: "FREQ=WEEKLY;BYDAY=TU,FR"))
        #expect(event.recurrenceRule == "FREQ=WEEKLY;BYDAY=TU,FR")
        #expect(days(until: 14) == [3, 6, 10, 13])
        // Nur das Ende geändert: der Wochentag wandert mit, das neue Ende bleibt.
        let other = series("FREQ=WEEKLY;BYDAY=WE,MO")
        repository.update(other, occurrence: nov(2),
                          with: EventDraft(title: "Training", start: nov(3), end: nov(3, 18), isAllDay: false,
                                           calendar: calendar, recurrenceRule: "FREQ=WEEKLY;BYDAY=MO,WE;COUNT=2"))
        #expect(other.recurrenceRule == "FREQ=WEEKLY;BYDAY=TU,TH;COUNT=2")
    }
}
