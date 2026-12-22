import CoreData
import Foundation
import Testing
@testable import YafoKit

/// Zeitumstellung: feste Tage mit 23 bzw. 25 Stunden in Deutschland, deshalb nur in dieser Zeitzone.
@Suite(.enabled(if: TimeZone.current.identifier == "Europe/Berlin"))
struct ClockChangeTests {
    let persistence: PersistenceController
    let repository: Repository
    let calendar: EventCalendar
    let cal = Calendar.current

    init() throws {
        persistence = try PersistenceController.makeTemporary()
        repository = Repository(persistence: persistence)
        calendar = repository.ensurePersonalCalendar(name: "Ich")
    }

    func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func series(_ rule: String, _ start: Date, _ end: Date, isAllDay: Bool = false) -> Event {
        repository.createEvent(title: "Training", start: start, end: end, isAllDay: isAllDay, in: calendar,
                               recurrenceRule: rule, createdBy: nil)
    }

    /// Die Tage, an denen das Vorkommen im Kalender steht, das an `day` beginnt.
    func days(_ event: Event, on day: Date) -> [Date] {
        let interval = DateInterval(start: day, end: cal.date(byAdding: .day, value: 1, to: day)!)
        return event.occurrences(overlapping: interval).first { $0.start == day }
            .map { cal.days(from: $0.start, to: $0.end) } ?? []
    }

    @Test func allDaySeriesStayOnOneDay() {
        let weekly = series("FREQ=WEEKLY", date(2026, 3, 1), date(2026, 3, 2), isAllDay: true)
        #expect(days(weekly, on: date(2026, 3, 29)) == [date(2026, 3, 29)])
        #expect(days(weekly, on: date(2026, 4, 5)) == [date(2026, 4, 5)])
        // Serienbeginn an einem Tag mit 23 Stunden: am Abend steht der Termin noch da.
        let short = series("FREQ=WEEKLY", date(2026, 3, 29), date(2026, 3, 30), isAllDay: true)
        let evening = DateInterval(start: date(2026, 4, 5, 23).addingTimeInterval(1800), duration: 60)
        #expect(short.occurrences(overlapping: evening).map(\.end) == [date(2026, 4, 6)])
    }

    @Test func birthdaysStayOnOneDay() {
        let mia = repository.createBirthday(name: "Mia", day: date(2020, 10, 25), birthYear: 2020, in: calendar,
                                            createdBy: nil)
        #expect(days(mia, on: date(2026, 10, 25)) == [date(2026, 10, 25)])
        #expect(days(mia, on: date(2027, 10, 25)) == [date(2027, 10, 25)])
    }

    @Test func subscribedAllDaySeriesStayOnOneDay() throws {
        let ics = """
        BEGIN:VCALENDAR
        BEGIN:VEVENT
        UID:x
        DTSTART;VALUE=DATE:20260301
        RRULE:FREQ=WEEKLY
        SUMMARY:Restmüll
        END:VEVENT
        END:VCALENDAR
        """
        let entries = SubscriptionFeed.entries(from: ICSParser.parse(ics),
                                               in: DateInterval(start: date(2026, 3, 1), end: date(2026, 5, 1)))
        #expect(entries.first { $0.start == date(2026, 3, 29) }?.end == date(2026, 3, 30))
    }

    @Test func movingAcrossTheClockChangeKeepsTheTime() {
        let event = series("FREQ=WEEKLY", date(2026, 1, 7, 17), date(2026, 1, 7, 18))
        repository.delete(event, occurrence: date(2026, 1, 14, 17), scope: .thisOccurrence)
        // Mittwoch vor der Umstellung auf den Montag danach.
        repository.move(event, occurrence: date(2026, 3, 25, 17), toDay: date(2026, 3, 30), scope: .allOccurrences)
        #expect(event.start == date(2026, 1, 12, 17))
        #expect(event.end == date(2026, 1, 12, 18))
        #expect(event.exceptions?.first?.originalDate == date(2026, 1, 19, 17))
    }

    @Test func movingAllDaySeriesAcrossTheClockChangeKeepsWholeDays() {
        let event = series("FREQ=WEEKLY", date(2026, 1, 4), date(2026, 1, 5), isAllDay: true)
        repository.move(event, occurrence: date(2026, 3, 22), toDay: date(2026, 3, 29), scope: .allOccurrences)
        #expect(event.start == date(2026, 1, 11))
        #expect(event.end == date(2026, 1, 12))
    }

    @Test func splittingAcrossTheClockChangeKeepsLaterExceptions() {
        let event = series("FREQ=WEEKLY", date(2026, 1, 7, 17), date(2026, 1, 7, 18))
        repository.delete(event, occurrence: date(2026, 4, 8, 17), scope: .thisOccurrence)
        let following = repository.move(event, occurrence: date(2026, 3, 25, 17), toDay: date(2026, 3, 30),
                                        scope: .thisAndFollowing)
        #expect(following.start == date(2026, 3, 30, 17))
        #expect(following.exceptions?.first?.originalDate == date(2026, 4, 13, 17))
    }

    @Test func exportedAllDayExceptionsStayOnOneDay() {
        let item = ICSWriter.Item(uid: "x", title: "Putzen", start: date(2026, 10, 25), end: date(2026, 10, 26),
                                  isAllDay: true, recurrenceRule: "FREQ=WEEKLY",
                                  overrides: [.init(originalStart: date(2026, 11, 1), isCancelled: false, title: "Fenster")])
        let document = ICSWriter.document(name: nil, items: [item])
        #expect(document.contains("DTSTART;VALUE=DATE:20261101\r\nDTEND;VALUE=DATE:20261102"))
    }
}
