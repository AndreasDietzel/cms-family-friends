import XCTest
import SwiftData
@testable import CMSFamilyFriends

@MainActor
final class ReminderLogicTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private let day: TimeInterval = 86400

    override func setUp() async throws {
        let schema = Schema([TrackedContact.self, ContactGroup.self, CommunicationEvent.self])
        container = try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        )
        context = ModelContext(container)
    }

    private func makeContact(_ name: String, interval: Int?, lastContactDaysAgo: Double?, active: Bool = true) -> TrackedContact {
        let contact = TrackedContact(firstName: name, lastName: "")
        contact.customContactIntervalDays = interval
        contact.lastContactDate = lastContactDaysAgo.map { Date().addingTimeInterval(-$0 * day) }
        contact.isActive = active
        context.insert(contact)
        return contact
    }

    // MARK: Erinnerungen

    func testOnlyOverdueActiveContactsRemind() {
        let overdue = makeContact("Mama", interval: 7, lastContactDaysAgo: 10)
        _ = makeContact("Papa", interval: 7, lastContactDaysAgo: 3)
        _ = makeContact("Inaktiv", interval: 7, lastContactDaysAgo: 30, active: false)
        _ = makeContact("OhneZyklus", interval: nil, lastContactDaysAgo: 30)
        _ = makeContact("GeradeAngelegt", interval: 7, lastContactDaysAgo: nil)

        let entries = ReminderLogic.entries(for: try! context.fetch(FetchDescriptor<TrackedContact>()))
        XCTAssertEqual(entries.map(\.id), [overdue.id])
        XCTAssertEqual(entries.first?.daysOverdue, 3)
    }

    func testNeverContactedRemindsOneCycleAfterCreation() {
        let contact = makeContact("Neu", interval: 7, lastContactDaysAgo: nil)
        XCTAssertTrue(ReminderLogic.entries(for: [contact]).isEmpty)
        XCTAssertFalse(contact.isOverdue)

        contact.createdAt = Date().addingTimeInterval(-10 * day)
        XCTAssertEqual(ReminderLogic.entries(for: [contact]).first?.daysOverdue, 3)
        XCTAssertTrue(contact.isOverdue)
        XCTAssertGreaterThan(contact.urgencyLevel, 1)

        contact.registerContact(on: Date())
        XCTAssertTrue(ReminderLogic.entries(for: [contact]).isEmpty)
        XCTAssertFalse(contact.isOverdue)
    }

    func testReminderDisappearsWhenContactIsRegistered() {
        let contact = makeContact("Mama", interval: 7, lastContactDaysAgo: 10)
        XCTAssertEqual(ReminderLogic.entries(for: [contact]).count, 1)
        contact.registerContact(on: Date())          // z.B. Anruf erkannt
        XCTAssertTrue(ReminderLogic.entries(for: [contact]).isEmpty)
    }

    func testProjectionIncludesContactsThatBecomeOverdueLater() {
        let contact = makeContact("Lisa", interval: 7, lastContactDaysAgo: 6)
        XCTAssertTrue(ReminderLogic.entries(for: [contact]).isEmpty)
        let inThreeDays = Date().addingTimeInterval(3 * day)
        XCTAssertEqual(ReminderLogic.entries(for: [contact], at: inThreeDays).count, 1)
    }

    func testSortedByMostOverdueFirst() {
        let a = makeContact("A", interval: 7, lastContactDaysAgo: 9)
        let b = makeContact("B", interval: 7, lastContactDaysAgo: 20)
        XCTAssertEqual(ReminderLogic.entries(for: [a, b]).map(\.id), [b.id, a.id])
    }

    func testNotificationText() {
        XCTAssertNil(ReminderLogic.notificationText(for: []))
        let one = ReminderEntry(id: UUID(), name: "Mama", daysSinceContact: 10, intervalDays: 7)
        XCTAssertEqual(ReminderLogic.notificationText(for: [one])?.title, "1 Kontakt überfällig")
        XCTAssertEqual(ReminderLogic.notificationText(for: [one])?.body, "Mama")

        let five = (1...5).map { ReminderEntry(id: UUID(), name: "K\($0)", daysSinceContact: 10, intervalDays: 7) }
        let text = ReminderLogic.notificationText(for: five)
        XCTAssertEqual(text?.title, "5 Kontakte überfällig")
        XCTAssertEqual(text?.body, "K1, K2, K3 und 2 weitere")
    }

    func testNextFireDates() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 19, minute: 0))!
        let dates = ReminderLogic.nextFireDates(hour: 18, minute: 30, after: now, count: 3, calendar: cal)
        XCTAssertEqual(dates.count, 3)
        // 19:00 ist nach 18:30 → erster Termin ist morgen
        XCTAssertEqual(cal.dateComponents([.day, .hour, .minute], from: dates[0]),
                       DateComponents(day: 29, hour: 18, minute: 30))
        XCTAssertEqual(cal.component(.day, from: dates[2]), 1) // 1. Dezember
    }

    // MARK: Datum ohne Uhrzeit

    func testEventDateForToday_isNow() {
        let now = Date()
        XCTAssertEqual(ContactDateLogic.eventDate(forDay: now.addingTimeInterval(-60), now: now), now)
    }

    func testEventDateForPastDay_isNoon() {
        let cal = Calendar.current
        let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 9))!
        let past = cal.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 23, minute: 59))!
        let result = ContactDateLogic.eventDate(forDay: past, now: now)
        XCTAssertEqual(cal.dateComponents([.year, .month, .day, .hour, .minute], from: result),
                       DateComponents(year: 2026, month: 11, day: 20, hour: 12, minute: 0))
    }

    func testEventDateInFuture_isClampedToNow() {
        let now = Date()
        XCTAssertEqual(ContactDateLogic.eventDate(forDay: now.addingTimeInterval(5 * day), now: now), now)
    }

    // MARK: Letzter Kontakt

    func testBackdatedEntryNeverLowersLastContact() {
        let contact = makeContact("Mama", interval: 7, lastContactDaysAgo: 1)
        let before = contact.lastContactDate
        contact.registerContact(on: Date().addingTimeInterval(-10 * day))
        XCTAssertEqual(contact.lastContactDate, before)
    }

    func testBackdatedEntryRaisesLastContactWhenNewer() {
        let contact = makeContact("Mama", interval: 7, lastContactDaysAgo: 20)
        let date = Date().addingTimeInterval(-2 * day)
        contact.registerContact(on: date)
        XCTAssertEqual(contact.lastContactDate, date)
        XCTAssertFalse(contact.isOverdue)
    }

    func testDeletingLatestEventFallsBackToPreviousOne() {
        let contact = makeContact("Mama", interval: 7, lastContactDaysAgo: nil)
        let older = CommunicationEvent(channel: .phone, direction: .outgoing, date: Date().addingTimeInterval(-12 * day), isAutoDetected: true)
        let newer = CommunicationEvent(channel: .reallife, direction: .mutual, date: Date().addingTimeInterval(-1 * day), isAutoDetected: false)
        for e in [older, newer] { e.contact = contact; context.insert(e) }
        contact.lastContactDate = newer.date

        contact.recalculateLastContact(removing: newer)
        context.delete(newer)

        XCTAssertEqual(contact.lastContactDate, older.date)
        XCTAssertTrue(contact.isOverdue)
    }

    func testDeletingOlderEventKeepsLastContact() {
        let contact = makeContact("Mama", interval: 7, lastContactDaysAgo: nil)
        let older = CommunicationEvent(channel: .phone, direction: .outgoing, date: Date().addingTimeInterval(-12 * day), isAutoDetected: false)
        let newer = CommunicationEvent(channel: .reallife, direction: .mutual, date: Date().addingTimeInterval(-1 * day), isAutoDetected: true)
        for e in [older, newer] { e.contact = contact; context.insert(e) }
        contact.lastContactDate = newer.date

        contact.recalculateLastContact(removing: older)
        XCTAssertEqual(contact.lastContactDate, newer.date)
    }

    func testManualChoicesCoverOtherMedia() {
        let choices = CommunicationChannel.manualChoices
        for channel in [CommunicationChannel.phone, .whatsapp, .imessage, .facetime, .email, .reallife, .manual, .letter, .postcard] {
            XCTAssertTrue(choices.contains(channel))
        }
        XCTAssertFalse(choices.contains(.unknown))
        XCTAssertFalse(choices.contains(.calendar))
    }

    func testLetterAndPostcardSummaryAndDirection() {
        XCTAssertEqual(ContactDateLogic.summary(for: .postcard, direction: .outgoing), "Karte gesendet")
        XCTAssertEqual(ContactDateLogic.summary(for: .letter, direction: .incoming), "Brief erhalten")
        XCTAssertEqual(ContactDateLogic.direction(for: .postcard, chosen: .outgoing), .outgoing)
        XCTAssertEqual(ContactDateLogic.direction(for: .phone, chosen: .outgoing), .mutual)
    }
}
