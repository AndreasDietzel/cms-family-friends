import Foundation
import SwiftData
import UserNotifications
import AppKit

/// Erinnerungen an überfällige Kontakte (Duolingo-Prinzip):
/// - tägliche Mitteilung zur eingestellten Uhrzeit, solange jemand überfällig ist
/// - Dock-Badge und Menüleisten-Zähler mit der Anzahl
/// - sobald ein Kontakt erkannt oder dokumentiert wird, verschwindet er automatisch
///   (Badge, Menüleiste, Dashboard, zugestellte und geplante Mitteilungen)
@MainActor
final class ReminderManager: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let idPrefix = "cms-reminder-"
    private static let updateId = "cms-reminder-update"
    private static let daysAhead = 7

    @Published private(set) var entries: [ReminderEntry] = []
    @Published private(set) var notificationStatus: UNAuthorizationStatus = .notDetermined

    private var container: ModelContainer?
    private var syncAction: (@MainActor () async -> Void)?
    private var refreshTask: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    private var heartbeat: Timer?
    private var preSyncTimer: Timer?

    /// `UNUserNotificationCenter.current()` stürzt außerhalb eines .app-Bundles ab
    /// (z.B. bei `swift run`/`make run`) – dort gibt es keine Mitteilungen.
    private lazy var center: UNUserNotificationCenter? =
        Bundle.main.bundleURL.pathExtension == "app" ? UNUserNotificationCenter.current() : nil

    // MARK: - Lifecycle

    func start(container: ModelContainer, syncAction: @escaping @MainActor () async -> Void) {
        guard self.container == nil else { return }
        self.container = container
        self.syncAction = syncAction
        center?.delegate = self

        // Jede Änderung (Sync, manueller Eintrag, Löschen) und jede Einstellungsänderung
        // führt – entprellt – zu einer Aktualisierung.
        let names: [Notification.Name] = [
            ModelContext.didSave,
            UserDefaults.didChangeNotification,
            NSApplication.didBecomeActiveNotification
        ]
        for name in names {
            let token = NotificationCenter.default.addObserver(
                forName: name, object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in self?.scheduleRefresh() }
            }
            observers.append(token)
        }

        // Tageswechsel: Kontakte werden auch ohne neue Daten überfällig.
        heartbeat = Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.scheduleRefresh(delay: 0) }
        }
        scheduleRefresh(delay: 2)
    }

    func scheduleRefresh(delay: Double = 1.0) {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            await self?.refresh()
        }
    }

    // MARK: - Refresh

    func refresh() async {
        guard let container else { return }
        let contacts = (try? container.mainContext.fetch(FetchDescriptor<TrackedContact>())) ?? []
        let now = Date()
        let current = ReminderLogic.entries(for: contacts, at: now)
        if current != entries { entries = current }

        NSApplication.shared.dockTile.badgeLabel = current.isEmpty ? nil : "\(current.count)"

        await updateNotifications(contacts: contacts, current: current, now: now)
    }

    private func updateNotifications(contacts: [TrackedContact], current: [ReminderEntry], now: Date) async {
        guard let center else { return }
        let defaults = UserDefaults.standard
        let enabled = defaults.object(forKey: "enableNotifications") as? Bool ?? true
        let hour = defaults.object(forKey: "reminderHour") as? Int ?? 18
        let minute = defaults.object(forKey: "reminderMinute") as? Int ?? 0

        preSyncTimer?.invalidate()
        preSyncTimer = nil

        let plannedIds = (0..<Self.daysAhead).map { "\(Self.idPrefix)\($0)" }
        center.removePendingNotificationRequests(withIdentifiers: plannedIds)

        guard enabled else {
            await removeDelivered(center)
            return
        }

        var settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            settings = await center.notificationSettings()
        }
        notificationStatus = settings.authorizationStatus
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }

        // Bereits zugestellte Mitteilung aktuell halten bzw. entfernen, wenn alles erledigt ist.
        let delivered = await center.deliveredNotifications()
            .filter { $0.request.identifier.hasPrefix(Self.idPrefix) }
        if !delivered.isEmpty {
            if let text = ReminderLogic.notificationText(for: current) {
                if delivered.contains(where: { $0.request.content.body != text.body }) {
                    center.removeDeliveredNotifications(withIdentifiers: delivered.map(\.request.identifier))
                    let content = UNMutableNotificationContent()
                    content.title = text.title
                    content.body = text.body
                    let request = UNNotificationRequest(
                        identifier: Self.updateId,
                        content: content,
                        trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
                    )
                    try? await center.add(request)
                }
            } else {
                center.removeDeliveredNotifications(withIdentifiers: delivered.map(\.request.identifier))
            }
        }

        // Die nächsten Tage vorplanen – mit projiziertem Inhalt pro Tag. So kommt die
        // Erinnerung auch, wenn die App zwischenzeitlich nicht läuft.
        let calendar = Calendar.current
        let fireDates = ReminderLogic.nextFireDates(hour: hour, minute: minute, after: now, count: Self.daysAhead)
        for (index, fire) in fireDates.enumerated() {
            let projected = ReminderLogic.entries(for: contacts, at: fire)
            guard let text = ReminderLogic.notificationText(for: projected) else { continue }
            let content = UNMutableNotificationContent()
            content.title = text.title
            content.body = text.body
            content.sound = .default
            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            let request = UNNotificationRequest(
                identifier: "\(Self.idPrefix)\(index)",
                content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            )
            try? await center.add(request)
        }

        // Kurz vor der Erinnerung synchronisieren, damit sie nicht auf veralteten Daten beruht.
        if let first = fireDates.first {
            let interval = first.addingTimeInterval(-120).timeIntervalSince(now)
            if interval > 0 {
                preSyncTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
                    Task { @MainActor [weak self] in await self?.syncAction?() }
                }
            }
        }
    }

    private func removeDelivered(_ center: UNUserNotificationCenter) async {
        let delivered = await center.deliveredNotifications()
            .filter { $0.request.identifier.hasPrefix(Self.idPrefix) }
        center.removeDeliveredNotifications(withIdentifiers: delivered.map(\.request.identifier))
    }

    // MARK: - UNUserNotificationCenterDelegate

    /// Auch bei geöffneter App als Banner anzeigen.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    /// Klick auf die Mitteilung öffnet die App.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        await MainActor.run {
            NSApplication.shared.activate(ignoringOtherApps: true)
            for window in NSApplication.shared.windows where window.canBecomeMain {
                window.makeKeyAndOrderFront(nil)
            }
        }
    }
}
