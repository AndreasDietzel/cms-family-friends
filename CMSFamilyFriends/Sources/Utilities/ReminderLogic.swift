import Foundation

/// Momentaufnahme eines überfälligen Kontakts (Sendable, ohne Model-Referenz).
struct ReminderEntry: Identifiable, Equatable, Sendable {
    let id: UUID
    let name: String
    /// Tage seit dem letzten Kontakt bzw. – falls noch keiner erfasst ist – seit dem Anlegen
    let daysSinceContact: Int
    let intervalDays: Int

    /// Wie viele Tage über dem Kontaktzyklus
    var daysOverdue: Int { daysSinceContact - intervalDays }
}

/// Reine Logik für Erinnerungen – ohne Systemabhängigkeiten, daher testbar.
enum ReminderLogic {
    /// Tage zwischen letztem Kontakt und `now` (gleiche Rundung wie `TrackedContact.daysSinceLastContact`)
    static func daysSince(_ last: Date, at now: Date) -> Int {
        let seconds = now.timeIntervalSince(last)
        return seconds > 0 ? Int(seconds / 86400) : 0
    }

    /// Überfällige, aktive Kontakte zum Zeitpunkt `now`, am stärksten überfällige zuerst.
    /// Mit zukünftigem `now` lässt sich projizieren, wer bis dahin überfällig wird.
    static func entries(for contacts: [TrackedContact], at now: Date = Date()) -> [ReminderEntry] {
        contacts
            .compactMap { contact -> ReminderEntry? in
                guard contact.isActive,
                      let interval = contact.effectiveIntervalDays else { return nil }
                let days = daysSince(contact.cycleStartDate, at: now)
                guard days > interval else { return nil }
                return ReminderEntry(
                    id: contact.id,
                    name: contact.fullName,
                    daysSinceContact: days,
                    intervalDays: interval
                )
            }
            .sorted {
                if $0.daysOverdue != $1.daysOverdue { return $0.daysOverdue > $1.daysOverdue }
                return $0.name < $1.name
            }
    }

    /// Text der Mitteilung. Bewusst ohne Tageszahlen, damit er nicht veraltet.
    static func notificationText(for entries: [ReminderEntry]) -> (title: String, body: String)? {
        guard !entries.isEmpty else { return nil }
        let title = entries.count == 1 ? "1 Kontakt überfällig" : "\(entries.count) Kontakte überfällig"
        let names = entries.prefix(3).map(\.name).joined(separator: ", ")
        let rest = entries.count - 3
        let body = rest > 0 ? "\(names) und \(rest) weitere" : names
        return (title, body)
    }

    /// Die nächsten `count` Zeitpunkte zur gewünschten Uhrzeit, beginnend nach `now`.
    static func nextFireDates(
        hour: Int,
        minute: Int,
        after now: Date = Date(),
        count: Int = 7,
        calendar: Calendar = .current
    ) -> [Date] {
        var result: [Date] = []
        var cursor = now
        let components = DateComponents(hour: hour, minute: minute, second: 0)
        while result.count < count,
              let next = calendar.nextDate(after: cursor, matching: components, matchingPolicy: .nextTime) {
            result.append(next)
            cursor = next
        }
        return result
    }
}

/// Reine Logik für das manuelle Nachdokumentieren von Kontakten.
enum ContactDateLogic {
    /// Der Nutzer wählt nur einen Tag. Heute → jetzt, frühere Tage → 12:00 Uhr
    /// (mittags, damit Zeitzonen-/Sommerzeitwechsel den Tag nicht verschieben).
    /// Zukünftige Tage werden auf "jetzt" begrenzt.
    static func eventDate(forDay day: Date, now: Date = Date(), calendar: Calendar = .current) -> Date {
        if calendar.isDate(day, inSameDayAs: now) || day > now { return now }
        return calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day
    }

    static func summary(for channel: CommunicationChannel, direction: CommunicationDirection = .mutual) -> String {
        switch channel {
        case .reallife: return "Persönliches Treffen"
        case .letter, .postcard:
            let name = channel.displayName
            switch direction {
            case .outgoing: return "\(name) gesendet"
            case .incoming: return "\(name) erhalten"
            default: return name
            }
        default: return "Manuell nachdokumentiert"
        }
    }

    /// Richtung für den manuellen Eintrag: nur Brief/Karte unterscheiden gesendet/erhalten.
    static func direction(for channel: CommunicationChannel, chosen: CommunicationDirection) -> CommunicationDirection {
        channel.supportsDirectionChoice ? chosen : .mutual
    }
}

extension TrackedContact {
    /// Neuer Kontakt am `date`: letzter Kontakt wird nur vorgezogen, nie zurückgesetzt.
    func registerContact(on date: Date, now: Date = Date()) {
        guard date <= now else { return }
        if let last = lastContactDate, last >= date { return }
        lastContactDate = date
    }

    /// Vor dem Löschen/Ändern eines Ereignisses aufrufen: war es der letzte Kontakt,
    /// wird der letzte Kontakt aus den übrigen Ereignissen neu bestimmt.
    func recalculateLastContact(removing event: CommunicationEvent, now: Date = Date()) {
        guard let last = lastContactDate, event.date >= last.addingTimeInterval(-1) else { return }
        lastContactDate = communicationEvents
            .filter { $0.id != event.id && $0.date <= now }
            .map(\.date)
            .max()
    }
}
