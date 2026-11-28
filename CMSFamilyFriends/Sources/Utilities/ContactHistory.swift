import Foundation
import SwiftData

/// Vorberechnete Kommunikationshistorie eines Kontakts.
///
/// Wird einmal im Hintergrund geladen (eigener ModelContext) statt bei jedem Render
/// über `contact.communicationEvents`: Bei Kontakten mit >1000 Ereignissen dauerte das
/// Laden der Relationship auf dem Main-Thread ~0,8 s und blockierte die Oberfläche.
struct ContactHistory: Sendable, Equatable {
    struct Row: Identifiable, Sendable, Equatable {
        let id: PersistentIdentifier
        let date: Date
        let direction: CommunicationDirection
        let isAutoDetected: Bool
    }

    struct ChannelGroup: Identifiable, Sendable, Equatable {
        let channel: CommunicationChannel
        let lastYearCount: Int
        let rows: [Row]
        var id: CommunicationChannel { channel }
    }

    var totalInteractions: Int
    var groups: [ChannelGroup]

    var isEmpty: Bool { groups.isEmpty }

    /// Pro Kanal werden die letzten `latestPerChannel` Ereignisse plus alle manuellen angezeigt
    /// (manuelle bleiben so immer bearbeitbar).
    static func load(
        container: ModelContainer,
        contactID: UUID,
        latestPerChannel: Int = 5,
        now: Date = Date()
    ) -> ContactHistory {
        let context = ModelContext(container)
        let events = (try? context.fetch(FetchDescriptor<CommunicationEvent>(
            predicate: #Predicate { $0.contact?.id == contactID }
        ))) ?? []
        return build(from: events, latestPerChannel: latestPerChannel, now: now)
    }

    static func build(from events: [CommunicationEvent], latestPerChannel: Int = 5, now: Date = Date()) -> ContactHistory {
        let yearAgo = Calendar.current.date(byAdding: .year, value: -1, to: now) ?? .distantPast
        let groups = Dictionary(grouping: events, by: \.channel)
            .map { channel, events -> (ChannelGroup, Date) in
                let sorted = events.sorted { $0.date > $1.date }
                let rows = sorted.enumerated()
                    .filter { $0.offset < latestPerChannel || !$0.element.isAutoDetected }
                    .map { Row(id: $0.element.persistentModelID, date: $0.element.date,
                               direction: $0.element.direction, isAutoDetected: $0.element.isAutoDetected) }
                let lastYear = sorted.filter { $0.date >= yearAgo }.interactionCount
                return (ChannelGroup(channel: channel, lastYearCount: lastYear, rows: rows), sorted[0].date)
            }
            .sorted { ($0.0.lastYearCount, $0.1) > ($1.0.lastYearCount, $1.1) }
            .map(\.0)
        return ContactHistory(totalInteractions: events.interactionCount, groups: groups)
    }
}
