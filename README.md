```
  ┌──────────────────────────────────────────────────────┐
  │                                                      │
  │    ██████╗ ███╗   ███╗ ███████╗                      │
  │   ██╔════╝ ████╗ ████║ ██╔════╝                      │
  │   ██║      ██╔████╔██║ ███████╗                      │
  │   ██║      ██║╚██╔╝██║ ╚════██║                      │
  │   ╚██████╗ ██║ ╚═╝ ██║ ███████║                      │
  │    ╚═════╝ ╚═╝     ╚═╝ ╚══════╝                      │
  │                                                      │
  │    F A M I L Y    &    F R I E N D S                  │
  │                                                      │
  ├──────────────────────────────────────────────────────┤
  │  Stay connected to the people who matter.   macOS 14+ │
  └──────────────────────────────────────────────────────┘
```

**Automatisches Kontakt-Tracking für macOS** – Bleib mit deiner Familie und deinen Freunden in Verbindung, ohne manuell etwas zu dokumentieren. Die App sammelt Kommunikationssignale aus Telefon, iMessage, WhatsApp und FaceTime in einer nativen SwiftUI-Oberfläche. Sie erkennt automatisch, wann der letzte Kontakt zu wichtigen Personen stattgefunden hat, und bewertet Kontaktpausen anhand individueller Gruppenregeln. Wer überfällig ist, bekommt eine Erinnerung – und sie verschwindet von selbst, sobald du dich gemeldet hast.

## 🎯 Was ist CMS Family & Friends?

CMS Family & Friends ist eine native macOS App, die automatisch deine Kommunikation mit wichtigen Menschen trackt. Statt manuell Einträge zu pflegen, gleicht die App automatisch mit Anrufhistorie, iMessage, WhatsApp und FaceTime ab. Kontakte, die die App nicht sehen kann (persönliche Treffen, ein anderes Telefon), trägst du in wenigen Klicks nach.

**Das Ziel:** Du wirst proaktiv erinnert, wenn der Kontakt zu jemandem zu lange ausgesetzt war – basierend auf individuellen Intervallen pro Kontaktgruppe.

## ✨ Features

### Automatisches Tracking
| Datenquelle | API/Zugriff | Status |
|------------|-------------|--------|
| 📞 Telefon | CallHistory DB | ✅ Aktiv |
| 💬 iMessage | Messages SQLite DB | ✅ Aktiv |
| 📱 WhatsApp | WhatsApp SQLite DB (nur 1:1-Chats) | ✅ Aktiv |
| 📹 FaceTime | Call History | ✅ Aktiv |
| 👤 Kontakte | Contacts Framework | ✅ Aktiv (Abgleich von Nummern/Adressen) |
| 📅 Kalender | EventKit | ⏸️ Deaktiviert |
| ✉️ E-Mail | Mail.app DB | ⏸️ Deaktiviert |

### 🔔 Erinnerungen
- **Tägliche Mitteilung** zur eingestellten Uhrzeit (Standard 18:00), solange Kontakte überfällig sind
- **Dock-Badge** und **Menüleisten-Zähler** zeigen die Anzahl überfälliger Kontakte
- **Dashboard-Bereich „Erinnerungen“** mit Schnellaktion „Erledigt“ pro Kontakt
- **Erledigt sich selbst:** Sobald ein Anruf, eine Nachricht oder ein manueller Eintrag erkannt wird, verschwindet der Kontakt aus Badge, Menüleiste und Dashboard; die Mitteilung wird zurückgezogen bzw. aktualisiert
- **Aktuelle Daten:** Sync beim Wechsel in die App und kurz vor der Erinnerung; die nächsten 7 Tage werden vorgeplant, auch wenn die App zwischendurch nicht läuft
- **Auch ohne ersten Kontakt:** Wurde noch nie ein Kontakt erfasst, läuft der Zyklus ab dem Anlegen der Person
- Ein-/Ausschalten und Uhrzeit in den Einstellungen

### ✍️ Kontakt nachdokumentieren
- Über die Personenkarte oder das Kontextmenü der Kontaktliste: **Datum frei wählbar** (ohne Uhrzeit) für nachträgliche Einträge
- **Medium wählbar:** Persönliches Treffen, Telefon, WhatsApp, iMessage, FaceTime, E-Mail, Brief, Karte oder Sonstiges – z.B. wenn du über ein anderes Telefon telefoniert oder geschrieben hast
- **Brief und Karte** lassen sich als gesendet oder erhalten eintragen
- Manuelle Einträge sind in der Historie markiert und lassen sich **bearbeiten und löschen**; automatisch erkannte Einträge bleiben unverändert
- Ein nachgetragener Eintrag setzt den letzten Kontakt nie zurück, sondern nur nach vorn

### Kontaktmanagement
- **Kontaktgruppen** mit individuellen Intervallen (z.B. Familie: 7 Tage, Freunde: 14 Tage) und optionalem eigenen Zyklus pro Kontakt
- **Geburtstage** der nächsten 30 Tage im Dashboard
- **Urgency-Level** – visuelle Anzeige der Dringlichkeit
- Kommunikationshistorie pro Medium mit Anzahl im letzten Jahr (automatisch Erkanntes wird 400 Tage aufbewahrt)
- JSON-Export/-Import von Kontakten, Gruppen und manuellen Einträgen; der Import ergänzt Fehlendes, ohne Duplikate anzulegen

### UI
- Native macOS SwiftUI App
- Dashboard mit Erinnerungen, Geburtstagen, Gruppen und letzten Aktivitäten
- Menüleisten-Icon mit Zähler und Liste der überfälligen Kontakte
- Hintergrund-Sync (läuft nicht auf dem Main Thread)
- Flüssige Navigation: Profilbilder werden verkleinert gecacht und beim Start vorgewärmt, die Kommunikationshistorie eines Kontakts wird im Hintergrund geladen

## 🏗️ Architektur

```
 ┌─────────────────────────────────────────────────────────────┐
 │  CMSFamilyFriends                                          │
 ├──────────┬──────────────────────────────────────────────────┤
 │          │                                                  │
 │  App     │  Entry Point & App Lifecycle                     │
 │          │                                                  │
 ├──────────┼──────────────────────────────────────────────────┤
 │          │                                                  │
 │  Models  │  TrackedContact ─ Kontakt + Tracking-Metadaten   │
 │          │  ContactGroup ──── Gruppen mit Intervallen       │
 │          │  CommunicationEvent  Kommunikations-Events       │
 │          │                                                  │
 ├──────────┼──────────────────────────────────────────────────┤
 │          │                                                  │
 │  Views   │  Dashboard ──── Erinnerungen & Übersicht         │
 │          │  Contacts ───── Listen, Details, Nachdokumentieren│
 │          │  Settings ───── Einstellungen                    │
 │          │  Components ─── Wiederverwendbare UI-Bausteine   │
 │          │                                                  │
 ├──────────┼──────────────────────────────────────────────────┤
 │          │                                                  │
 │ Services │  Telefon · iMessage · WhatsApp · FaceTime · Kontakte │
 │          │                                                  │
 ├──────────┼──────────────────────────────────────────────────┤
 │          │                                                  │
 │ Managers │  ContactManager ── Zentraler Sync-Manager        │
 │          │  SyncActor ─────── Sync im Hintergrund           │
 │          │  ReminderManager ─ Mitteilung, Badge, Menüleiste │
 │          │                                                  │
 ├──────────┼──────────────────────────────────────────────────┤
 │          │                                                  │
 │ Sonstige │  Utilities (ReminderLogic, Export) · Extensions  │
 │          │                                                  │
 └──────────┴──────────────────────────────────────────────────┘
```

## 🔒 Datenschutz

- **Alle Daten bleiben lokal** auf deinem Mac
- **Kein Server, keine Drittanbieter** – 100% Apple-Ökosystem
- Full Disk Access erforderlich für iMessage, WhatsApp, Anrufhistorie
- Es werden nur Zeitpunkte und Richtung gespeichert, keine Nachrichteninhalte

## 🛠️ Technischer Stack

- **Sprache:** Swift 5.9+
- **UI Framework:** SwiftUI
- **Datenbank:** SwiftData (Core Data successor)
- **Plattform:** macOS 14+ (Sonoma)
- **APIs:** Contacts, SQLite3, UserNotifications

## 📋 Voraussetzungen

- macOS 14 (Sonoma) oder neuer
- Swift-Toolchain (Xcode 15+ oder Command Line Tools)
- Full Disk Access (für iMessage, WhatsApp, Anrufhistorie)
- Kontakte-Berechtigung und Erlaubnis für Mitteilungen (für Erinnerungen)

## 🚀 Setup

1. Repository klonen:
   ```bash
   git clone https://github.com/AndreasDietzel/cms-family-friends.git
   cd cms-family-friends
   ```

2. Bauen und starten – ohne Xcode:
   ```bash
   make build          # Debug-Build
   make deploy-local   # Release-Build, signieren, nach /Applications installieren und starten
   ```
   Oder in Xcode öffnen: `open Package.swift` und Build & Run (⌘R).

3. In Systemeinstellungen: Full Disk Access für die App aktivieren und Mitteilungen erlauben.

   > Mitteilungen funktionieren nur in der gebauten `.app` (`make app` / `make deploy-local`), nicht bei `make run`.

## 🧪 Tests

```bash
swift test
```

Die Tests decken die Erinnerungslogik (wer ist überfällig, Mitteilungstext, Zeitplanung), die Datumsauflösung beim Nachdokumentieren, die Neuberechnung des letzten Kontakts, die Historien-Vorberechnung, das Sync-Zeitfenster, Export/Import und den Avatar-Cache ab.

## 📄 Lizenz

MIT – siehe [LICENSE](LICENSE).
