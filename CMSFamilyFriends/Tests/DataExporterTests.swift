import XCTest
import SwiftData
@testable import CMSFamilyFriends

@MainActor
final class DataExporterTests: XCTestCase {
    private func makeContext() throws -> ModelContext {
        let schema = Schema([TrackedContact.self, ContactGroup.self, CommunicationEvent.self])
        let container = try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(UUID().uuidString, schema: schema, isStoredInMemoryOnly: true)]
        )
        return ModelContext(container)
    }

    private func count<T: PersistentModel>(_ type: T.Type, in context: ModelContext) throws -> Int {
        try context.fetchCount(FetchDescriptor<T>())
    }

    /// Ein Kontakt mit Gruppe, eigenem Zyklus, gesendeter Karte und einem automatischen Anruf
    private func makeSource() throws -> ModelContext {
        let context = try makeContext()
        let group = ContactGroup(name: "Familie", contactIntervalDays: 7)
        let contact = TrackedContact(firstName: "Anna", lastName: "Test", birthday: Date(timeIntervalSince1970: 1_000))
        context.insert(group); context.insert(contact)
        contact.group = group
        contact.customContactIntervalDays = 21
        let card = CommunicationEvent(channel: .postcard, direction: .outgoing,
                                      date: Date().addingTimeInterval(-5 * 86400), summary: "Karte gesendet", isAutoDetected: false)
        let call = CommunicationEvent(channel: .phone, direction: .incoming, date: Date().addingTimeInterval(-2 * 86400))
        for event in [card, call] {
            context.insert(event)
            event.contact = contact
            contact.registerContact(on: event.date)
        }
        try context.save()
        return context
    }

    func testRoundTripKeepsIntervalGroupAndManualEvents() throws {
        let source = try makeSource()
        let target = try makeContext()
        let result = try DataExporter.importData(from: DataExporter.exportData(from: source), into: target)
        XCTAssertEqual(result, .init(newContacts: 1, newGroups: 1, newEvents: 1))

        let contact = try XCTUnwrap(target.fetch(FetchDescriptor<TrackedContact>()).first)
        XCTAssertEqual(contact.customContactIntervalDays, 21)
        XCTAssertEqual(contact.group?.name, "Familie")
        XCTAssertEqual(contact.daysSinceLastContact, 2)          // auch aus dem nicht exportierten Anruf
        let event = try XCTUnwrap(target.fetch(FetchDescriptor<CommunicationEvent>()).first)
        XCTAssertEqual(event.channel, .postcard)
        XCTAssertEqual(event.direction, .outgoing)
        XCTAssertEqual(event.contact?.id, contact.id)
        XCTAssertFalse(event.isAutoDetected)
    }

    func testImportIntoSameStoreCreatesNoDuplicates() throws {
        let context = try makeSource()
        let data = try DataExporter.exportData(from: context)
        XCTAssertEqual(try DataExporter.importData(from: data, into: context), .init())
        XCTAssertEqual(try count(TrackedContact.self, in: context), 1)
        XCTAssertEqual(try count(ContactGroup.self, in: context), 1)
        XCTAssertEqual(try count(CommunicationEvent.self, in: context), 2)
    }

    func testImportNeverOverwritesExistingValues() throws {
        let data = try DataExporter.exportData(from: makeSource())
        let target = try makeContext()
        let contact = TrackedContact(firstName: "anna", lastName: "Test ")
        target.insert(contact)
        contact.customContactIntervalDays = 3
        contact.isActive = false
        let recent = Date()
        contact.lastContactDate = recent
        let result = try DataExporter.importData(from: data, into: target)
        XCTAssertEqual(result.newContacts, 0)
        XCTAssertEqual(contact.customContactIntervalDays, 3)
        XCTAssertFalse(contact.isActive)
        XCTAssertEqual(contact.lastContactDate, recent)
        XCTAssertEqual(contact.group?.name, "Familie")           // Lücke gefüllt
    }

    func testSameNameWithDifferentBirthdayStaysSeparate() throws {
        let source = try makeContext()
        source.insert(TrackedContact(firstName: "Max", lastName: "M", birthday: Date(timeIntervalSince1970: 0)))
        source.insert(TrackedContact(firstName: "Max", lastName: "M", birthday: Date(timeIntervalSince1970: 86400 * 400)))
        try source.save()
        let data = try DataExporter.exportData(from: source)
        let target = try makeContext()
        XCTAssertEqual(try DataExporter.importData(from: data, into: target).newContacts, 2)
        XCTAssertEqual(try DataExporter.importData(from: data, into: target).newContacts, 0)
    }

    func testReadsVersion10Files() throws {
        let json = """
        {"version":"1.0","exportDate":"2026-01-01T00:00:00Z","groups":[],
         "contacts":[{"firstName":"Alt","lastName":"","isActive":true}]}
        """
        let context = try makeContext()
        XCTAssertEqual(try DataExporter.importData(from: Data(json.utf8), into: context).newContacts, 1)
    }

    func testInvalidFileChangesNothing() throws {
        let context = try makeContext()
        XCTAssertThrowsError(try DataExporter.importData(from: Data("{}".utf8), into: context))
        XCTAssertEqual(try count(TrackedContact.self, in: context), 0)
    }
}
