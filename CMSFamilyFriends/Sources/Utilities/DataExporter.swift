import Foundation
import SwiftData
import UniformTypeIdentifiers

/// Export/Import-Manager für Datensouveränität (ISO 25010: Portabilität)
/// Exportiert/importiert Kontaktdaten im JSON-Format ohne sensible Systemdaten
@MainActor
class DataExporter {
    
    // MARK: - Export-Modelle (ohne sensible Daten)
    
    struct ExportData: Codable {
        let version: String
        let exportDate: Date
        let contacts: [ExportContact]
        let groups: [ExportGroup]
    }
    
    struct ExportContact: Codable {
        let firstName: String
        let lastName: String
        let nickname: String?
        let birthday: Date?
        let groupName: String?
        let notes: String?
        let isActive: Bool
        // Seit Version 1.1 – optional, damit ältere Exporte lesbar bleiben
        let customContactIntervalDays: Int?
        let lastContactDate: Date?
        let manualEvents: [ExportEvent]?
        // Bewusst KEINE: appleContactIdentifier, profileImageData und automatisch erkannte
        // Ereignisse (die liest der Sync selbst wieder ein)
    }

    /// Manuell nachdokumentierter Kontakt
    struct ExportEvent: Codable {
        let channel: String
        let direction: String
        let date: Date
        let summary: String?
    }

    struct ImportResult: Equatable {
        var newContacts = 0
        var newGroups = 0
        var newEvents = 0
    }
    
    struct ExportGroup: Codable {
        let name: String
        let icon: String
        let colorHex: String
        let contactIntervalDays: Int
        let warningThresholdDays: Int
        let priority: Int
    }
    
    // MARK: - Export
    
    /// Exportiert alle Kontakte und Gruppen als JSON
    static func exportData(from context: ModelContext) throws -> Data {
        let contacts = try context.fetch(FetchDescriptor<TrackedContact>())
        let groups = try context.fetch(FetchDescriptor<ContactGroup>())
        let manualEvents = try manualEventsByContact(in: context)
        let exportContacts = contacts.map { contact in
            ExportContact(
                firstName: contact.firstName,
                lastName: contact.lastName,
                nickname: contact.nickname,
                birthday: contact.birthday,
                groupName: contact.group?.name,
                notes: contact.notes,
                isActive: contact.isActive,
                customContactIntervalDays: contact.customContactIntervalDays,
                lastContactDate: contact.lastContactDate,
                manualEvents: (manualEvents[contact.id] ?? [])
                    .sorted { $0.date < $1.date }
                    .map {
                        ExportEvent(channel: $0.channelRawValue, direction: $0.directionRawValue,
                                    date: $0.date, summary: $0.summary)
                    }
            )
        }
        
        let exportGroups = groups.map { group in
            ExportGroup(
                name: group.name,
                icon: group.icon,
                colorHex: group.colorHex,
                contactIntervalDays: group.contactIntervalDays,
                warningThresholdDays: group.warningThresholdDays,
                priority: group.priority
            )
        }
        
        let exportData = ExportData(
            version: "1.1",
            exportDate: Date(),
            contacts: exportContacts,
            groups: exportGroups
        )
        
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        
        return try encoder.encode(exportData)
    }
    
    // MARK: - Import
    
    /// Importiert Kontakte, Gruppen und manuelle Einträge aus JSON.
    /// Vorhandenes wird ergänzt, nie überschrieben; erneuter Import erzeugt keine Duplikate.
    static func importData(from data: Data, into context: ModelContext) throws -> ImportResult {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let importData = try decoder.decode(ExportData.self, from: data)

        // Offene Änderungen sichern, damit ein Rollback nur den Import betrifft
        try context.save()
        do {
            let result = try merge(importData, into: context)
            try context.save()
            return result
        } catch {
            context.rollback()
            throw error
        }
    }

    private static func merge(_ importData: ExportData, into context: ModelContext) throws -> ImportResult {
        var result = ImportResult()

        var groupMap: [String: ContactGroup] = [:]
        for group in try context.fetch(FetchDescriptor<ContactGroup>()) where groupMap[key(group.name)] == nil {
            groupMap[key(group.name)] = group
        }
        for exported in importData.groups where groupMap[key(exported.name)] == nil {
            let group = ContactGroup(
                name: exported.name,
                icon: exported.icon,
                colorHex: exported.colorHex,
                contactIntervalDays: exported.contactIntervalDays,
                warningThresholdDays: exported.warningThresholdDays,
                priority: exported.priority
            )
            context.insert(group)
            groupMap[key(exported.name)] = group
            result.newGroups += 1
        }

        // Jeder vorhandene Kontakt wird höchstens einmal zugeordnet, damit zwei
        // gleichnamige Personen in der Datei nicht zu einer verschmelzen.
        var unmatched = try context.fetch(FetchDescriptor<TrackedContact>())
        let existingEvents = try manualEventsByContact(in: context)

        for exported in importData.contacts {
            let contact: TrackedContact
            if let index = matchIndex(for: exported, in: unmatched) {
                contact = unmatched.remove(at: index)
            } else {
                contact = TrackedContact(firstName: exported.firstName, lastName: exported.lastName)
                contact.isActive = exported.isActive
                context.insert(contact)
                result.newContacts += 1
            }

            // Nur Lücken füllen
            if contact.nickname == nil { contact.nickname = exported.nickname }
            if contact.birthday == nil { contact.birthday = exported.birthday }
            if contact.notes == nil { contact.notes = exported.notes }
            if contact.customContactIntervalDays == nil {
                contact.customContactIntervalDays = exported.customContactIntervalDays
            }
            if contact.group == nil, let name = exported.groupName {
                contact.group = groupMap[key(name)]
            }
            if let last = exported.lastContactDate { contact.registerContact(on: last) }

            var known = Set((existingEvents[contact.id] ?? []).map {
                eventKey(channel: $0.channelRawValue, direction: $0.directionRawValue, date: $0.date)
            })
            for item in exported.manualEvents ?? [] {
                let itemKey = eventKey(channel: item.channel, direction: item.direction, date: item.date)
                guard known.insert(itemKey).inserted else { continue }
                let event = CommunicationEvent(
                    channel: CommunicationChannel(rawValue: item.channel) ?? .unknown,
                    direction: CommunicationDirection(rawValue: item.direction) ?? .unknown,
                    date: item.date,
                    summary: item.summary,
                    isAutoDetected: false
                )
                context.insert(event)
                event.contact = contact
                contact.registerContact(on: item.date)
                result.newEvents += 1
            }
        }
        return result
    }

    // MARK: - Hilfsfunktionen

    private static func manualEventsByContact(in context: ModelContext) throws -> [UUID: [CommunicationEvent]] {
        let events = try context.fetch(FetchDescriptor<CommunicationEvent>(
            predicate: #Predicate { !$0.isAutoDetected }
        ))
        var result: [UUID: [CommunicationEvent]] = [:]
        for event in events {
            if let id = event.contact?.id { result[id, default: []].append(event) }
        }
        return result
    }

    private static func key(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// ISO 8601 speichert nur ganze Sekunden, daher abgerundet vergleichen.
    private static func eventKey(channel: String, direction: String, date: Date) -> String {
        "\(channel)|\(direction)|\(Int(date.timeIntervalSince1970.rounded(.down)))"
    }

    /// Gleicher Name; bei beidseitig bekanntem Geburtstag muss auch dieser passen.
    /// Ein Treffer mit gleichem Geburtstag geht vor.
    private static func matchIndex(for exported: ExportContact, in contacts: [TrackedContact]) -> Int? {
        func sameName(_ c: TrackedContact) -> Bool {
            key(c.firstName) == key(exported.firstName) && key(c.lastName) == key(exported.lastName)
        }
        func sameBirthday(_ c: TrackedContact) -> Bool {
            guard let a = c.birthday, let b = exported.birthday else { return false }
            return abs(a.timeIntervalSince(b)) < 1
        }
        return contacts.firstIndex { sameName($0) && sameBirthday($0) }
            ?? contacts.firstIndex { sameName($0) && ($0.birthday == nil || exported.birthday == nil) }
    }
}

/// UTType für den Export
extension UTType {
    static let cmsExport = UTType(exportedAs: "com.cmsfamilyfriends.export", conformingTo: .json)
}
