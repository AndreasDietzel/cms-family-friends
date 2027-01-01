import Foundation

/// Zeitfenster für Sync und Aufbewahrung – reine Logik, daher testbar.
struct SyncWindow: Equatable, Sendable {
    /// So weit reicht die Anzeige „im letzten Jahr“ zurück (inkl. Schaltjahr).
    static let historyDays = 366
    /// Automatisch erkannte Ereignisse werden erst danach gelöscht. Muss größer als
    /// `historyDays` sein, sonst zählt die Jahresanzeige zu wenig.
    static let retentionDays = 400
    /// Normales Fenster des ersten Syncs nach dem App-Start
    static let defaultDays = 90

    let daysPast: Int
    /// Ab hier werden gespeicherte Quell-IDs für den Duplikat-Abgleich geladen.
    /// Muss das gesamte Abruf-Fenster abdecken, sonst werden bereits gespeicherte
    /// Nachrichten bei jedem Sync erneut eingefügt.
    let idCutoffDate: Date

    /// - Parameter needsBackfill: Das letzte Jahr wurde noch nicht vollständig eingelesen.
    ///   Gilt nur für den ersten Sync nach dem Start, damit eine dauerhaft fehlende Quelle
    ///   nicht jeden Folge-Sync zum Jahres-Sync macht.
    init(lastSync: Date?, needsBackfill: Bool, now: Date = Date()) {
        if let lastSync {
            let daysSince = max(1, Int(now.timeIntervalSince(lastSync) / 86400) + 1)
            daysPast = min(daysSince, Self.defaultDays)
        } else {
            daysPast = needsBackfill ? Self.historyDays : Self.defaultDays
        }
        idCutoffDate = now.addingTimeInterval(-Double(daysPast) * 86400 - 3600)
    }

    /// Obergrenze der gelesenen Zeilen pro Quelle, wächst mit dem Zeitfenster.
    static func rowLimit(daysPast: Int) -> Int {
        daysPast > defaultDays ? 100_000 : 5_000
    }
}
