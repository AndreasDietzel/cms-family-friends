import Foundation
import SwiftData

/// Ein einzelnes Kommunikationsereignis
@Model
final class CommunicationEvent {
    var id: UUID
    
    /// Art der Kommunikation
    var channelRawValue: String
    var channel: CommunicationChannel {
        get { CommunicationChannel(rawValue: channelRawValue) ?? .unknown }
        set { channelRawValue = newValue.rawValue }
    }
    
    /// Richtung der Kommunikation
    var directionRawValue: String
    var direction: CommunicationDirection {
        get { CommunicationDirection(rawValue: directionRawValue) ?? .unknown }
        set { directionRawValue = newValue.rawValue }
    }
    
    /// Zeitpunkt
    var date: Date
    
    /// Dauer (für Anrufe/FaceTime) in Sekunden
    var durationSeconds: Int?
    
    /// Kurze Beschreibung/Betreff
    var summary: String?
    
    /// Zugehöriger Kontakt
    @Relationship
    var contact: TrackedContact?
    
    /// Automatisch erkannt oder manuell eingetragen
    var isAutoDetected: Bool
    
    /// Quell-Identifier (z.B. EventKit ID, Message ID)
    var sourceIdentifier: String?
    
    init(
        channel: CommunicationChannel,
        direction: CommunicationDirection,
        date: Date,
        durationSeconds: Int? = nil,
        summary: String? = nil,
        isAutoDetected: Bool = true,
        sourceIdentifier: String? = nil
    ) {
        self.id = UUID()
        self.channelRawValue = channel.rawValue
        self.directionRawValue = direction.rawValue
        self.date = date
        self.durationSeconds = durationSeconds
        self.summary = summary
        self.isAutoDetected = isAutoDetected
        self.sourceIdentifier = sourceIdentifier
    }
}

/// Kommunikationskanäle
enum CommunicationChannel: String, CaseIterable, Codable {
    case phone = "phone"
    case facetime = "facetime"
    case imessage = "imessage"
    case whatsapp = "whatsapp"
    case email = "email"
    case calendar = "calendar"      // Persönliches Treffen (Kalender-Event)
    case reallife = "reallife"      // Real-Life Treffen (manuell per Klick)
    case manual = "manual"          // Manueller Eintrag
    case letter = "letter"          // Brief (manuell erfasst)
    case postcard = "postcard"      // Karte/Postkarte (manuell erfasst)
    case unknown = "unknown"
    
    var displayName: String {
        switch self {
        case .phone: return "Telefon"
        case .facetime: return "FaceTime"
        case .imessage: return "iMessage"
        case .whatsapp: return "WhatsApp"
        case .email: return "E-Mail"
        case .calendar: return "Kalender-Treffen"
        case .reallife: return "Persönliches Treffen"
        case .manual: return "Sonstiges"
        case .letter: return "Brief"
        case .postcard: return "Karte"
        case .unknown: return "Unbekannt"
        }
    }
    
    var icon: String {
        switch self {
        case .phone: return "phone.fill"
        case .facetime: return "video.fill"
        case .imessage: return "message.fill"
        case .whatsapp: return "bubble.left.fill"
        case .email: return "envelope.fill"
        case .calendar: return "calendar"
        case .reallife: return "person.2.circle.fill"
        case .manual: return "pencil"
        case .letter: return "envelope.open.fill"
        case .postcard: return "photo.on.rectangle.angled"
        case .unknown: return "questionmark.circle"
        }
    }
}

extension CommunicationChannel {
    /// Medien, die beim manuellen Nachdokumentieren zur Auswahl stehen
    /// (z.B. wenn über ein anderes Telefon/Gerät kommuniziert wurde).
    static let manualChoices: [CommunicationChannel] = [
        .reallife, .phone, .whatsapp, .imessage, .facetime, .email, .letter, .postcard, .manual
    ]

    /// Medien mit Richtung (gesendet/erhalten) im manuellen Dialog
    var supportsDirectionChoice: Bool { self == .letter || self == .postcard }
}

/// Richtung der Kommunikation
enum CommunicationDirection: String, CaseIterable, Codable {
    case incoming = "incoming"
    case outgoing = "outgoing"
    case mutual = "mutual"    // z.B. Treffen
    case unknown = "unknown"
    
    var displayName: String {
        switch self {
        case .incoming: return "Eingehend"
        case .outgoing: return "Ausgehend"
        case .mutual: return "Gegenseitig"
        case .unknown: return "Unbekannt"
        }
    }
}

extension Sequence where Element == CommunicationEvent {
    /// Anzahl echter Interaktionen: Nachrichten (iMessage, WhatsApp, E-Mail) innerhalb
    /// von 60 Minuten zählen als ein Gespräch, sonst würde jede Einzelnachricht mitgezählt.
    /// Anrufe, Treffen und manuelle Einträge zählen einzeln.
    var interactionCount: Int {
        let messagingChannels: Set<CommunicationChannel> = [.imessage, .whatsapp, .email]
        let gap: TimeInterval = 60 * 60
        var count = 0
        var lastMessageDate: Date?
        for event in sorted(by: { $0.date < $1.date }) {
            guard messagingChannels.contains(event.channel) else {
                count += 1
                continue
            }
            if let last = lastMessageDate, event.date.timeIntervalSince(last) <= gap {
                lastMessageDate = event.date
                continue
            }
            count += 1
            lastMessageDate = event.date
        }
        return count
    }
}
