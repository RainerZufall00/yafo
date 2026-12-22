import CoreData
import Foundation
import Testing
@testable import YafoKit

@Suite struct RepositoryTests {
    let persistence: PersistenceController
    let repository: Repository

    init() throws {
        persistence = try PersistenceController.makeTemporary()
        repository = Repository(persistence: persistence)
    }

    @Test func inviteURLAcceptsOnlyICloudShareLinks() {
        #expect(FamilySharing.inviteURL(from: " https://www.icloud.com/share/0abcDEF#Millers\n") != nil)
        #expect(FamilySharing.inviteURL(from: "https://icloud.com/share/0abc") != nil)
        #expect(FamilySharing.inviteURL(from: "http://www.icloud.com/share/0abc") == nil)
        #expect(FamilySharing.inviteURL(from: "https://evilicloud.com/share/0abc") == nil)
        #expect(FamilySharing.inviteURL(from: "https://www.icloud.com.evil.example/share/0abc") == nil)
        #expect(FamilySharing.inviteURL(from: "https://www.icloud.com/photos/0abc") == nil)
        #expect(FamilySharing.inviteURL(from: "WIFI:S:home;;") == nil)
    }

    @Test func deleteFamilyTakesEverythingAttachedWithIt() throws {
        let family = repository.createFamily(name: "Müller", ownerName: "Anna", ownerUserID: "user-anna",
                                             calendarName: "Familie")
        let calendar = try #require(family.calendars?.first)
        repository.createEvent(title: "Zahnarzt", start: .now, end: .now.addingTimeInterval(3600),
                               isAllDay: false, in: calendar, createdBy: nil)
        repository.setAppearance(of: calendar, color: "#FF0000")
        repository.addShoppingItem("Milch", to: .family(family))
        try repository.save()

        repository.deleteFamily(family)
        try repository.save()

        #expect(repository.families().isEmpty)
        #expect(repository.all(Member.self).isEmpty)
        #expect(repository.all(Event.self).isEmpty)
        #expect(repository.all(ShoppingItem.self).isEmpty)
        #expect(repository.all(CalendarAppearance.self).isEmpty)
    }

    @Test func deleteAllOwnDataKeepsSharedFamilies() throws {
        repository.createFamily(name: "Müller", ownerName: "Anna", ownerUserID: "user-anna", calendarName: "Familie")
        let personal = repository.ensurePersonalCalendar(name: "Ich")
        repository.createEvent(title: "Sport", start: .now, end: .now.addingTimeInterval(3600),
                               isAllDay: false, in: personal, createdBy: nil)
        repository.addShoppingItem("Brot", to: .personal)
        let shared = repository.insert(Family.self, into: persistence.sharedStore)
        shared.name = "Schmidt"
        repository.addMember(name: "Bea", kind: .adult, userID: "user-bea", to: shared)
        try repository.save()

        repository.deleteAllOwnData()
        try repository.save()

        #expect(repository.families().map(\.name) == ["Schmidt"])
        #expect(repository.all(Member.self).count == 1)
        #expect(repository.all(Event.self).isEmpty)
        #expect(repository.all(ShoppingItem.self).isEmpty)
        #expect(repository.all(EventCalendar.self).isEmpty)
    }

    @Test func createFamilyPutsEverythingIntoPrivateStore() throws {
        let family = repository.createFamily(name: "Müller", ownerName: "Anna Müller",
                                             ownerUserID: "user-anna", calendarName: "Familie")
        try repository.save()

        #expect(persistence.store(of: family) == persistence.privateStore)
        let owner = try #require(family.members?.first)
        #expect(owner.kind == .adult)
        #expect(owner.initials == "AM")
        #expect(persistence.store(of: owner) == persistence.privateStore)

        let calendar = try #require(family.calendars?.first)
        #expect(calendar.kind == .shared)
        #expect(calendar.defaultColor == CalendarColors.sharedDefault)
        #expect(repository.me(in: family, userID: "user-anna") == owner)
    }

    @Test func newObjectsFollowTheirFamilyIntoTheSharedStore() throws {
        // Simuliert eine Familie, in die man eingeladen wurde.
        let family = repository.insert(Family.self, into: persistence.sharedStore)
        family.name = "Großeltern"
        let child = repository.addChildProfile(name: "Lena", to: family)
        let calendar = repository.addSharedCalendar(name: "Oma & Opa", to: family)
        let event = repository.createEvent(title: "Zoo", start: .now, end: .now.addingTimeInterval(3600),
                                           isAllDay: false, in: calendar, participants: [child],
                                           createdBy: nil)
        try repository.save()

        for object in [family, child, calendar, event] as [NSManagedObject] {
            #expect(persistence.store(of: object) == persistence.sharedStore)
        }
        #expect(child.kind == .child)
        #expect(child.hasAccount == false)
        #expect(event.participants == [child])
    }

    @Test func secondSharedCalendarGetsItsOwnColor() {
        let family = repository.createFamily(name: "Müller", ownerName: "Anna", ownerUserID: nil,
                                             calendarName: "Familie")
        let second = repository.addSharedCalendar(name: "Sport", to: family)
        #expect(second.defaultColor == CalendarColors.additionalShared[0])
    }

    @Test func participantsFromOtherFamiliesAreDropped() throws {
        let mine = repository.createFamily(name: "A", ownerName: "Anna", ownerUserID: nil, calendarName: "A")
        let other = repository.createFamily(name: "B", ownerName: "Ben", ownerUserID: nil, calendarName: "B")
        let stranger = try #require(other.members?.first)
        let calendar = try #require(mine.calendars?.first)
        let event = repository.createEvent(title: "Test", start: .now, end: .now, isAllDay: false,
                                           in: calendar, participants: [stranger], createdBy: nil)
        #expect(event.participants?.isEmpty == true)
    }

    @Test func personalCalendarExistsOnce() throws {
        let first = repository.ensurePersonalCalendar(name: "Mein Kalender")
        try repository.save()
        let second = repository.ensurePersonalCalendar(name: "Mein Kalender")
        #expect(first == second)
        #expect(first.defaultColor == CalendarColors.personalDefault)
        #expect(persistence.store(of: first) == persistence.privateStore)
    }

    @Test func duplicatePersonalCalendarsAreMerged() throws {
        let keeper = repository.ensurePersonalCalendar(name: "Ich")
        // Zweites Gerät hat vor dem Sync ebenfalls einen eigenen Kalender angelegt.
        let duplicate = repository.insert(EventCalendar.self, into: persistence.privateStore)
        duplicate.kindRaw = CalendarKind.personal.rawValue
        let event = repository.createEvent(title: "Arzt", start: .now, end: .now, isAllDay: false,
                                           in: duplicate, createdBy: nil)
        try repository.save()

        repository.mergeDuplicatePersonalCalendars()
        try repository.save()
        #expect(repository.calendars() == [keeper])
        #expect(event.calendar == keeper)
    }

    /// Abos und Farbe des zweiten Kalenders gehen beim Zusammenführen nicht verloren.
    @Test func mergingKeepsSubscriptionsAndColor() throws {
        let keeper = repository.ensurePersonalCalendar(name: "Ich")
        repository.setHolidayRegion(.by, for: keeper)
        repository.addICSSubscription(address: "https://example.com/a.ics", name: nil, to: keeper)
        let duplicate = repository.insert(EventCalendar.self, into: persistence.privateStore)
        duplicate.kindRaw = CalendarKind.personal.rawValue
        repository.setHolidayRegion(.be, for: duplicate)
        repository.addICSSubscription(address: "https://example.com/a.ics", name: nil, to: duplicate)
        repository.addICSSubscription(address: "https://example.com/b.ics", name: nil, to: duplicate)
        repository.setAppearance(of: duplicate, color: "#123456")
        try repository.save()

        repository.mergeDuplicatePersonalCalendars()
        try repository.save()
        #expect(repository.calendars() == [keeper])
        #expect(repository.icsSubscriptions(of: keeper).compactMap(\.url).sorted()
                == ["https://example.com/a.ics", "https://example.com/b.ics"])
        #expect(repository.holidayRegion(of: keeper) == .by && keeper.subscriptions?.count == 3)
        #expect(repository.color(of: keeper) == "#123456")
    }

    @Test func joiningCanLinkAnExistingChildProfile() throws {
        let family = repository.insert(Family.self, into: persistence.sharedStore)
        let teen = repository.addChildProfile(name: "Tom", to: family)
        #expect(repository.familiesNeedingProfile(userID: "user-tom") == [family])

        let me = repository.join(family, userID: "user-tom", name: "Tom", linking: teen)
        #expect(me == teen)
        #expect(me.kind == .child)
        #expect(repository.familiesNeedingProfile(userID: "user-tom").isEmpty)
    }

    @Test func appearanceOverridesColorPerUser() throws {
        let calendar = repository.ensurePersonalCalendar(name: "Ich")
        #expect(repository.color(of: calendar) == CalendarColors.personalDefault)
        repository.setAppearance(of: calendar, color: "#123456", isVisible: false)
        try repository.save()
        #expect(repository.color(of: calendar) == "#123456")
        #expect(repository.isVisible(calendar) == false)
        #expect(repository.eventStyle(of: calendar) == .outlined)

        repository.setAppearance(of: calendar, eventStyle: .hatched)
        try repository.save()
        #expect(repository.eventStyle(of: calendar) == .hatched)
        #expect(repository.color(of: calendar) == "#123456")
    }

    @Test func eventsOverlappingInterval() throws {
        let calendar = repository.ensurePersonalCalendar(name: "Ich")
        let day = Calendar.current.startOfDay(for: .now)
        let inside = repository.createEvent(title: "In", start: day.addingTimeInterval(3600),
                                            end: day.addingTimeInterval(7200), isAllDay: false,
                                            in: calendar, createdBy: nil)
        repository.createEvent(title: "Out", start: day.addingTimeInterval(-7200),
                               end: day.addingTimeInterval(-3600), isAllDay: false,
                               in: calendar, createdBy: nil)
        try repository.save()
        let found = repository.occurrences(overlapping: DateInterval(start: day, duration: 86_400))
        #expect(found.map(\.event) == [inside])
    }

    @Test func leftMembersAreHiddenButKept() throws {
        let family = repository.createFamily(name: "A", ownerName: "Anna", ownerUserID: nil, calendarName: "A")
        let kid = repository.addChildProfile(name: "Kim", to: family)
        repository.markLeft(kid)
        #expect(repository.activeMembers(of: family).map(\.displayName) == ["Anna"])
        #expect(family.members?.contains(kid) == true)
    }
}
