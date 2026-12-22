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

    // MARK: In einen Kalender aus einem anderen Store, z. B. einer Familie, der man beigetreten ist

    func sharedCalendar() -> (EventCalendar, Family) {
        let family = repository.insert(Family.self, into: persistence.sharedStore)
        let shared = repository.insert(EventCalendar.self, into: persistence.sharedStore)
        shared.kindRaw = CalendarKind.shared.rawValue
        shared.family = family
        return (shared, family)
    }

    func member(_ name: String, _ userID: String?, in family: Family?) -> Member {
        let member = family.map { repository.insert(Member.self, near: $0) }
            ?? repository.insert(Member.self, into: persistence.privateStore)
        member.displayName = name
        member.cloudKitUserID = userID
        member.family = family
        return member
    }

    func comment(_ text: String, by author: Member?, on event: Event, minute: Int) {
        let comment = repository.insert(Comment.self, near: event)
        comment.text = text
        comment.author = author
        comment.createdAt = nov(1).addingTimeInterval(Double(minute) * 60)
        comment.event = event
    }

    @Test func changingTheStoreKeepsCommentsAndImportID() {
        let (shared, family) = sharedCalendar()
        let me = member("Anna", "anna", in: family)
        let event = series("FREQ=WEEKLY;BYDAY=MO")
        event.importUID = "abc"
        event.timeZone = "America/New_York"
        comment("Schläger mitbringen", by: member("Anna", "anna", in: nil), on: event, minute: 1)
        comment("Bin dabei", by: member("Oma", nil, in: nil), on: event, minute: 2)
        comment("Ohne Absender", by: nil, on: event, minute: 3)

        let moved = repository.update(event, with: EventDraft(title: "Training", start: nov(2), end: nov(2, 18),
                                                              isAllDay: false, calendar: shared,
                                                              recurrenceRule: event.recurrenceRule))
        #expect(moved != event)
        #expect(moved.importUID == "abc")
        #expect(moved.timeZone == "America/New_York")
        let comments = (moved.comments ?? []).sorted { $0.createdAt! < $1.createdAt! }
        // Omas Profil gibt es in der Familie nicht, ihr Name steht dann im Text.
        #expect(comments.map(\.text) == ["Schläger mitbringen", "Oma: Bin dabei", "Ohne Absender"])
        #expect(comments.map(\.author) == [me, nil, nil])
        #expect(comments.first?.createdAt == nov(1).addingTimeInterval(60))
    }

    @Test func movingABirthdayToAnotherStoreKeepsComments() {
        let (shared, _) = sharedCalendar()
        let birthday = repository.createBirthday(name: "Oma", day: nov(5, 0), birthYear: 1950, in: calendar, createdBy: nil)
        birthday.importUID = "contact:1"
        comment("Blumen!", by: nil, on: birthday, minute: 1)
        let moved = repository.updateBirthday(birthday, name: "Oma", day: nov(5, 0), birthYear: 1950, calendar: shared,
                                              notes: nil)
        #expect(moved.importUID == "contact:1")
        #expect(moved.comments?.first?.text == "Blumen!")
    }

    @Test func splittingIntoAnotherStoreKeepsExceptions() {
        let (shared, _) = sharedCalendar()
        let event = series("FREQ=WEEKLY;BYDAY=MO")
        repository.delete(event, occurrence: nov(16), scope: .thisOccurrence)
        repository.move(event, occurrence: nov(23), toDay: nov(26), scope: .thisOccurrence)
        repository.update(event, occurrence: nov(9),
                          with: EventDraft(title: "Training", start: nov(10), end: nov(10, 18), isAllDay: false,
                                           calendar: shared, recurrenceRule: event.recurrenceRule),
                          scope: .thisAndFollowing)
        #expect(days() == [2, 10, 26, 31])
        #expect(event.exceptions?.isEmpty == true)
    }
}
