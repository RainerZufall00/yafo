import Foundation
import Testing
@testable import YafoKit

@Suite struct ICSParserTests {
    var berlin: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    func local(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        berlin.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    @Test func parsesTimedAllDayAndUTCEvents() {
        let ics = """
        BEGIN:VCALENDAR\r
        VERSION:2.0\r
        BEGIN:VEVENT\r
        UID:a1@example.com\r
        DTSTART;TZID=Europe/Berlin:20261103T100000\r
        DTEND;TZID=Europe/Berlin:20261103T113000\r
        SUMMARY:Zahnarzt\\, Kontrolle\r
        LOCATION:Praxis Dr. Müller\r
        DESCRIPTION:Erste Zeile\\nZweite Zeile\r
        BEGIN:VALARM\r
        TRIGGER:-PT15M\r
        DESCRIPTION:Alarm\r
        END:VALARM\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        UID:b2\r
        DTSTART;VALUE=DATE:20261224\r
        DTEND;VALUE=DATE:20261227\r
        SUMMARY:Weihnachten\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        UID:c3\r
        DTSTART:20261105T170000Z\r
        DURATION:PT1H30M\r
        SUMMARY:Call\r
        END:VEVENT\r
        END:VCALENDAR\r
        """
        let events = ICSParser.parse(ics, calendar: berlin)
        #expect(events.count == 3)

        let dentist = events[0]
        #expect(dentist.uid == "a1@example.com")
        #expect(dentist.summary == "Zahnarzt, Kontrolle")
        #expect(dentist.notes == "Erste Zeile\nZweite Zeile")
        #expect(dentist.start == local(2026, 11, 3, 10))
        #expect(dentist.end == local(2026, 11, 3, 11, 30))
        #expect(dentist.timeZone == "Europe/Berlin")
        #expect(!dentist.isAllDay)

        let christmas = events[1]
        #expect(christmas.isAllDay)
        #expect(christmas.start == local(2026, 12, 24))
        #expect(christmas.end == local(2026, 12, 27))

        let call = events[2]
        #expect(call.start == local(2026, 11, 5, 18))
        #expect(call.end == local(2026, 11, 5, 19, 30))
    }

    @Test func foldedLinesAndMissingEnd() {
        let ics = """
        BEGIN:VEVENT
        UID:long
        SUMMARY:Ein sehr langer
          Titel
        DTSTART;VALUE=DATE:20260101
        END:VEVENT
        """
        let event = ICSParser.parse(ics, calendar: berlin).first
        #expect(event?.summary == "Ein sehr langer Titel")
        #expect(event?.end == local(2026, 1, 2))
    }

    @Test func seriesWithExceptionsAndOverrides() {
        let ics = """
        BEGIN:VEVENT
        UID:swim
        DTSTART;TZID=Europe/Berlin:20261102T160000
        DTEND;TZID=Europe/Berlin:20261102T170000
        RRULE:FREQ=WEEKLY;BYDAY=MO;UNTIL=20261231T230000Z
        EXDATE;TZID=Europe/Berlin:20261109T160000,20261116T160000
        SUMMARY:Schwimmen
        ATTENDEE;CN=Anna:mailto:anna@example.com
        END:VEVENT
        BEGIN:VEVENT
        UID:swim
        RECURRENCE-ID;TZID=Europe/Berlin:20261123T160000
        DTSTART;TZID=Europe/Berlin:20261123T170000
        DTEND;TZID=Europe/Berlin:20261123T180000
        SUMMARY:Schwimmen (später)
        END:VEVENT
        """
        let events = ICSParser.parse(ics, calendar: berlin)
        #expect(events.count == 2)
        #expect(events[0].recurrenceRule == "FREQ=WEEKLY;BYDAY=MO;UNTIL=20261231T230000Z")
        #expect(events[0].excludedDates == [local(2026, 11, 9, 16), local(2026, 11, 16, 16)])
        #expect(events[0].hasAttendees)
        #expect(events[1].recurrenceID == local(2026, 11, 23, 16))
        #expect(events[1].start == local(2026, 11, 23, 17))
    }

    @Test func windowsTimeZonesAndDurations() {
        #expect(ICSParser.timeZone(for: "W. Europe Standard Time")?.identifier == "Europe/Berlin")
        #expect(ICSParser.timeZone(for: "/mozilla.org/20050126_1/Europe/Vienna")?.identifier == "Europe/Vienna")
        #expect(ICSParser.parseDuration("P1W") == DateComponents(day: 7))
        #expect(ICSParser.parseDuration("P1DT2H") == DateComponents(day: 1, hour: 2))
    }
}

/// Defekte oder böswillige Kalender: yafo lädt Abos bei jedem Start, ein Absturz käme immer wieder.
@Suite struct ICSLimitTests {
    let huge = "9223372036854775807"

    func event(_ lines: String) throws -> ICSEvent {
        let text = "BEGIN:VCALENDAR\nBEGIN:VEVENT\nUID:x\nSUMMARY:X\n\(lines)\nEND:VEVENT\nEND:VCALENDAR"
        return try #require(ICSParser.parse(text).first)
    }

    @Test func hugeNumbersInRulesDoNotCrash() {
        #expect(RecurrenceRule(rrule: "FREQ=WEEKLY;INTERVAL=\(huge)") == nil)
        #expect(RecurrenceRule(rrule: "FREQ=MONTHLY;BYMONTHDAY=-9223372036854775808,5")?.byMonthDay == [5])
        let picky = RecurrenceRule(rrule: "FREQ=MONTHLY;COUNT=\(huge);BYDAY=\(huge)MO,-9223372036854775808TU;BYSETPOS=\(huge)")
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(picky?.startDates(seriesStart: start, from: start, to: start.addingTimeInterval(1e7),
                                  calendar: .current).isEmpty == true)
    }

    @Test(arguments: ["P9223372036854775807W", "P9999999999D", "PT9223372036854775807S"])
    func hugeDurationsAreIgnored(duration: String) throws {
        let event = try event("DTSTART:20261103T090000Z\nDURATION:\(duration)")
        #expect(event.end == event.start)
    }

    @Test func endlessEventsEndSomewhere() throws {
        let endless = try event("DTSTART;VALUE=DATE:20261103\nDTEND;VALUE=DATE:99991231")
        #expect(Calendar.current.dateComponents([.year], from: endless.start, to: endless.end).year == 100)
    }

    @Test func weekLayoutHandlesEndlessEvents() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let entry = WeekLayout<Int>.Entry(id: 1, start: start, end: .distantFuture, isAllDay: true)
        let clock = ContinuousClock()
        var layout: WeekLayout<Int>?
        let time = clock.measure { layout = WeekLayout(weekStart: start, entries: [entry], maxLanes: 3) }
        #expect(layout?.items.first.map { $0.lastColumn - $0.firstColumn } == 6)
        #expect(time < .milliseconds(200))
    }
}

@Suite struct ICSWriterFormatTests {
    let berlin = TimeZone(identifier: "Europe/Berlin")!

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0) -> Date {
        Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    /// Das Ende einer ganztägigen Serie ist wie ihr Beginn ein Datum ohne Uhrzeit (RFC 5545).
    @Test func allDaySeriesEndsWithADate() throws {
        let until = date(2026, 12, 31).addingTimeInterval(86_399)
        let rule = RecurrenceRule(frequency: .weekly, until: until).rruleString
        func text(isAllDay: Bool) -> String {
            ICSWriter.document(name: nil, items: [
                .init(uid: "x", title: "Putzen", start: date(2026, 11, 5), end: date(2026, 11, 6), isAllDay: isAllDay,
                      timeZone: isAllDay ? nil : "Europe/Berlin", recurrenceRule: rule)])
        }
        #expect(text(isAllDay: true).contains("RRULE:FREQ=WEEKLY;UNTIL=20261231\r\n"))
        #expect(text(isAllDay: false).contains("RRULE:\(rule)\r\n"))
        // Zurückgelesen sind es dieselben Tage.
        let parsed = try #require(ICSParser.parse(text(isAllDay: true)).first)
        let days = try #require(RecurrenceRule(rrule: parsed.recurrenceRule ?? ""))
            .startDates(seriesStart: parsed.start, from: .distantPast, to: .distantFuture, calendar: .current)
        #expect(days.count == 9 && days.last == date(2026, 12, 31))
    }

    @Test func timeZonesAreDescribed() {
        func item(_ zone: String) -> ICSWriter.Item {
            .init(uid: zone, title: "A", start: date(2026, 11, 5, 9), end: date(2026, 11, 5, 10), isAllDay: false,
                  timeZone: zone)
        }
        let text = ICSWriter.document(name: nil, items: [item("Europe/Berlin"), item("Europe/Berlin"),
                                                         item("America/New_York"), item("Asia/Tokyo"), item("UTC")])
        #expect(text.components(separatedBy: "BEGIN:VTIMEZONE").count == 4)
        #expect(text.contains("""
            BEGIN:VTIMEZONE
            TZID:Europe/Berlin
            BEGIN:DAYLIGHT
            DTSTART:19700329T020000
            RRULE:FREQ=YEARLY;BYMONTH=3;BYDAY=-1SU
            TZOFFSETFROM:+0100
            TZOFFSETTO:+0200
            END:DAYLIGHT
            BEGIN:STANDARD
            DTSTART:19701025T030000
            RRULE:FREQ=YEARLY;BYMONTH=10;BYDAY=-1SU
            TZOFFSETFROM:+0200
            TZOFFSETTO:+0100
            END:STANDARD
            END:VTIMEZONE
            """.replacingOccurrences(of: "\n", with: "\r\n")))
        #expect(text.contains("DTSTART:19700308T020000\r\nRRULE:FREQ=YEARLY;BYMONTH=3;BYDAY=2SU"))
        #expect(text.contains("TZID:Asia/Tokyo\r\nBEGIN:STANDARD\r\nDTSTART:19700101T000000\r\nTZOFFSETFROM:+0900"))
        #expect(ICSParser.parse(text).count == 5)
        #expect(ICSParser.parse(text).allSatisfy { $0.start == date(2026, 11, 5, 9) })
    }
}

@Suite struct ICSImportTests {
    let persistence: PersistenceController
    let repository: Repository
    let calendar: EventCalendar
    let cal = Calendar.current

    init() throws {
        persistence = try PersistenceController.makeTemporary()
        repository = Repository(persistence: persistence)
        calendar = repository.ensurePersonalCalendar(name: "Me")
    }

    func local(_ m: Int, _ d: Int, _ h: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: m, day: d, hour: h))!
    }

    func ics(_ m: Int, _ d: Int, _ h: Int) -> String {
        String(format: "2026%02d%02dT%02d0000", m, d, h)
    }

    var seriesICS: String {
        """
        BEGIN:VEVENT
        UID:swim
        DTSTART:\(ics(11, 2, 16))
        DTEND:\(ics(11, 2, 17))
        RRULE:FREQ=WEEKLY;COUNT=4
        EXDATE:\(ics(11, 9, 16))
        SUMMARY:Swimming
        END:VEVENT
        BEGIN:VEVENT
        UID:swim
        RECURRENCE-ID:\(ics(11, 16, 16))
        DTSTART:\(ics(11, 16, 18))
        DTEND:\(ics(11, 16, 19))
        SUMMARY:Swimming late
        END:VEVENT
        BEGIN:VEVENT
        UID:trip
        DTSTART;VALUE=DATE:20261120
        DTEND;VALUE=DATE:20261122
        SUMMARY:Trip
        ATTENDEE:mailto:x@example.com
        END:VEVENT
        """
    }

    /// Outlook lädt oft nur zu einem einzelnen Termin einer Serie ein: ohne die Serie selbst.
    @Test func singleOccurrencesWithoutTheirSeriesAreKept() throws {
        func occurrence(_ day: Int, _ status: String = "CONFIRMED") -> String {
            """
            BEGIN:VEVENT
            UID:board
            RECURRENCE-ID:\(ics(11, day, 9))
            DTSTART:\(ics(11, day, 10))
            DTEND:\(ics(11, day, 11))
            STATUS:\(status)
            SUMMARY:Board \(day)
            END:VEVENT
            """
        }
        let events = ICSParser.parse([occurrence(9), occurrence(16), occurrence(23, "CANCELLED")].joined(separator: "\n"))
        #expect(ICSImportPreview(events).eventCount == 2)
        let result = repository.importICS(events, into: calendar, createdBy: nil)
        #expect(result.created == 2 && result.exceptions == 0)
        let month = DateInterval(start: local(11, 1), end: local(12, 1))
        #expect(repository.occurrences(overlapping: month).map(\.start) == [local(11, 9, 10), local(11, 16, 10)])
        // Noch einmal importiert: nichts doppelt.
        #expect(repository.importICS(events, into: calendar, createdBy: nil).skipped == 2)
        #expect(SubscriptionFeed.entries(from: events, in: month).map(\.title) == ["Board 9", "Board 16"])
        // Gehört die Serie dazu, bleibt es bei den Ausnahmen.
        #expect(ICSImportPreview(ICSParser.parse(seriesICS)).eventCount == 2)
    }

    @Test func allDayEventsLastAtLeastOneDay() throws {
        let text = """
        BEGIN:VEVENT
        UID:bin
        DTSTART;VALUE=DATE:20261109
        DTEND;VALUE=DATE:20261109
        SUMMARY:Bins
        END:VEVENT
        """
        let event = try #require(ICSParser.parse(text).first)
        #expect(event.end == local(11, 10))
    }

    @Test func importsSeriesWithExceptionsAndSkipsDuplicates() throws {
        let events = ICSParser.parse(seriesICS)
        let preview = ICSImportPreview(events)
        #expect(preview.eventCount == 2 && preview.seriesCount == 1 && preview.withAttendees == 1)

        let result = repository.importICS(events, into: calendar, createdBy: nil)
        #expect(result.created == 2 && result.exceptions == 2)
        try repository.save()

        let month = DateInterval(start: local(11, 1), end: local(12, 1))
        let occurrences = repository.occurrences(overlapping: month)
        #expect(occurrences.map(\.title) == ["Swimming", "Swimming late", "Trip", "Swimming"])
        #expect(occurrences[1].start == local(11, 16, 18))
        #expect(occurrences[2].isAllDay && occurrences[2].end == local(11, 22))

        let again = repository.importICS(events, into: calendar, createdBy: nil)
        #expect(again.created == 0 && again.skipped == 2)
    }
}
