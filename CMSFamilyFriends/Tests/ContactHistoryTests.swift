import XCTest
import SwiftData
@testable import CMSFamilyFriends

@MainActor
final class ContactHistoryTests: XCTestCase {
    private let day: TimeInterval = 86400

    private func makeContainer() throws -> ModelContainer {
        let schema = Schema([TrackedContact.self, ContactGroup.self, CommunicationEvent.self])
        return try ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
    }

    func testLoadGroupsByChannelAndKeepsManualEntries() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let contact = TrackedContact(firstName: "Mama", lastName: "")
        let other = TrackedContact(firstName: "Fremd", lastName: "")
        context.insert(contact); context.insert(other)

        // 8 automatische Anrufe + 1 alter manueller Anruf (soll trotz Limit 5 sichtbar bleiben)
        for i in 0..<8 {
            let e = CommunicationEvent(channel: .phone, direction: .outgoing, date: Date().addingTimeInterval(-Double(i) * day), isAutoDetected: true)
            e.contact = contact; context.insert(e)
        }
        let manual = CommunicationEvent(channel: .phone, direction: .mutual, date: Date().addingTimeInterval(-100 * day), isAutoDetected: false)
        manual.contact = contact; context.insert(manual)
        let reallife = CommunicationEvent(channel: .reallife, direction: .mutual, date: Date().addingTimeInterval(-3 * day), isAutoDetected: false)
        reallife.contact = contact; context.insert(reallife)
        // Ereignis eines anderen Kontakts darf nicht auftauchen
        let foreign = CommunicationEvent(channel: .whatsapp, direction: .incoming, date: Date(), isAutoDetected: true)
        foreign.contact = other; context.insert(foreign)
        try context.save()

        let history = ContactHistory.load(container: container, contactID: contact.id)

        XCTAssertEqual(history.totalInteractions, 10)
        XCTAssertEqual(Set(history.groups.map(\.channel)), [.phone, .reallife])
        let phone = try XCTUnwrap(history.groups.first { $0.channel == .phone })
        XCTAssertEqual(phone.rows.count, 6)                       // 5 neueste + 1 manueller
        XCTAssertEqual(phone.rows.filter { !$0.isAutoDetected }.count, 1)
        XCTAssertEqual(phone.lastYearCount, 9)
        XCTAssertTrue(zip(phone.rows, phone.rows.dropFirst()).allSatisfy { $0.date >= $1.date })
    }

    func testEmptyHistory() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let contact = TrackedContact(firstName: "Neu", lastName: "")
        context.insert(contact)
        try context.save()
        let history = ContactHistory.load(container: container, contactID: contact.id)
        XCTAssertTrue(history.isEmpty)
        XCTAssertEqual(history.totalInteractions, 0)
    }

    func testRowResolvesBackToModel() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let contact = TrackedContact(firstName: "A", lastName: "")
        context.insert(contact)
        let manual = CommunicationEvent(channel: .manual, direction: .mutual, date: Date(), isAutoDetected: false)
        manual.contact = contact; context.insert(manual)
        try context.save()

        let history = ContactHistory.load(container: container, contactID: contact.id)
        let row = try XCTUnwrap(history.groups.first?.rows.first)
        let resolved = context.model(for: row.id) as? CommunicationEvent
        XCTAssertEqual(resolved?.id, manual.id)
    }

    func testAvatarThumbnailIsDownsampledAndCached() throws {
        // 1000x1000 PNG erzeugen
        let size = 1000
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        let thumb = try XCTUnwrap(AvatarImageCache.thumbnail(from: data))
        XCTAssertLessThanOrEqual(max(thumb.size.width, thumb.size.height), 192)

        let id = UUID()
        let first = AvatarImageCache.shared.image(id: id, data: data)
        let second = AvatarImageCache.shared.image(id: id, data: data)
        XCTAssertNotNil(first)
        XCTAssertTrue(first === second)                            // Cache-Treffer: gleiches Objekt
    }
}
