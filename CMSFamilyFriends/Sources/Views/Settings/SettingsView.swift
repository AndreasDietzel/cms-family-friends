import SwiftUI
import ServiceManagement
import SwiftData
import UniformTypeIdentifiers

/// Einstellungsansicht
struct SettingsView: View {
    @AppStorage("syncIntervalMinutes") private var syncInterval = 30
    @AppStorage("enableNotifications") private var enableNotifications = true
    @AppStorage("reminderHour") private var reminderHour = 18
    @AppStorage("reminderMinute") private var reminderMinute = 0
    @AppStorage("enableBirthdayReminders") private var enableBirthdayReminders = true
    @AppStorage("birthdayReminderDays") private var birthdayReminderDays = 3
    @AppStorage("enableMenuBar") private var enableMenuBar = true
    @AppStorage("launchAtLogin") private var launchAtLogin = false
    @AppStorage("keepInDock") private var keepInDock = true
    
    @EnvironmentObject var contactManager: ContactManager
    @EnvironmentObject var reminderManager: ReminderManager
    @Environment(\.modelContext) private var modelContext
    
    @State private var dataMessage: String?
    @State private var dataError: String?
    @State private var showImportPicker = false
    @State private var loginError: String?
    
    /// Uhrzeit der täglichen Erinnerung als Date-Binding für den DatePicker
    private var reminderTime: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(bySettingHour: reminderHour, minute: reminderMinute, second: 0, of: Date()) ?? Date()
            },
            set: { newValue in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: newValue)
                reminderHour = parts.hour ?? 18
                reminderMinute = parts.minute ?? 0
            }
        )
    }
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Einstellungen")
                    .font(.largeTitle)
                    .fontWeight(.bold)
                
                // Allgemein
                settingsSection("Allgemein", icon: "gear") {
                    Toggle("Beim Anmelden starten", isOn: $launchAtLogin)
                        .onChange(of: launchAtLogin) { _, newValue in
                            setLaunchAtLogin(newValue)
                        }
                    if let loginError {
                        Text(loginError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    Toggle("Menüleisten-Symbol", isOn: $enableMenuBar)
                    
                    Toggle("Im Dock behalten (Hintergrund)", isOn: $keepInDock)
                    Text("Wenn aktiviert, läuft die App im Hintergrund weiter, auch wenn das Fenster geschlossen wird. Das Symbol bleibt im Dock sichtbar.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    
                    HStack {
                        Text("Sync-Intervall")
                        Spacer()
                        Picker("", selection: $syncInterval) {
                            Text("15 Minuten").tag(15)
                            Text("30 Minuten").tag(30)
                            Text("1 Stunde").tag(60)
                            Text("2 Stunden").tag(120)
                        }
                        .frame(width: 200)
                    }
                }
                
                // Benachrichtigungen
                settingsSection("Benachrichtigungen", icon: "bell") {
                    Toggle("Tägliche Erinnerung an überfällige Kontakte", isOn: $enableNotifications)
                    
                    if enableNotifications {
                        DatePicker("Uhrzeit", selection: reminderTime, displayedComponents: .hourAndMinute)
                        Text("Die Mitteilung verschwindet automatisch, sobald ein Kontakt erkannt oder nachgetragen wird. Kurz vor der Uhrzeit wird synchronisiert.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if reminderManager.notificationStatus == .denied {
                            Label("Mitteilungen sind blockiert – bitte in den Systemeinstellungen unter „Mitteilungen“ erlauben.", systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                    
                    Toggle("Geburtstags-Erinnerungen", isOn: $enableBirthdayReminders)
                    
                    if enableBirthdayReminders {
                        Stepper(
                            "\(birthdayReminderDays) Tage vorher erinnern",
                            value: $birthdayReminderDays,
                            in: 1...14
                        )
                    }
                }
                
                // Datenquellen-Status (dynamisch aus ContactManager)
                settingsSection("Datenquellen", icon: "tray.2") {
                    // Full Disk Access Warnung wenn nötig
                    if needsFullDiskAccess {
                        fullDiskAccessBanner
                    }
                    
                    ForEach(DataSource.allCases) { source in
                        dataSourceRow(source)
                    }
                    
                    if let lastSync = contactManager.lastSyncDate {
                        HStack {
                            Text("Letzter Sync")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(lastSync.relativeString)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.top, 4)
                    }
                    
                    Button(action: {
                        Task { await contactManager.performSync() }
                    }) {
                        if contactManager.isSyncing {
                            Label("Synchronisiere...", systemImage: "arrow.triangle.2.circlepath")
                        } else {
                            Label("Jetzt synchronisieren", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(contactManager.isSyncing)
                }
                
                // Daten-Export / Import
                settingsSection("Daten", icon: "square.and.arrow.up") {
                    Text("Exportiert Kontakte, Gruppen und manuelle Einträge als JSON. Der Import ergänzt Fehlendes und überschreibt nichts.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    
                    HStack {
                        Button("Exportieren") {
                            exportData()
                        }
                        .buttonStyle(.bordered)
                        
                        Button("Importieren") {
                            showImportPicker = true
                        }
                        .buttonStyle(.bordered)
                    }
                    
                    if let dataMessage {
                        Label(dataMessage, systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .font(.caption)
                    }
                    if let dataError {
                        Label(dataError, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .font(.caption)
                    }
                }
                
                // Datenschutz
                settingsSection("Datenschutz & Sicherheit", icon: "lock.shield") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Alle Daten werden ausschließlich lokal auf diesem Mac gespeichert.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("Es werden keine Nachrichteninhalte gelesen – nur Metadaten (Zeitpunkt, Kontakt, Richtung).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("Keine Drittanbieter-Server. Keine Telemetrie.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    
                    Button(action: openFullDiskAccessSettings) {
                        Label("Full Disk Access öffnen", systemImage: "lock.open")
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding()
        }
        .fileImporter(isPresented: $showImportPicker, allowedContentTypes: [.json]) { result in
            importData(result)
        }
    }
    
    // MARK: - Full Disk Access
    
    /// Prüft ob iMessage oder Telefon keinen Zugriff haben
    private var needsFullDiskAccess: Bool {
        let fdaSources: [DataSource] = [.imessage, .phone]
        return fdaSources.contains { source in
            let status = contactManager.dataSourceStatuses[source]
            switch status {
            case .needsAccess, .unavailable:
                return true
            default:
                return false
            }
        }
    }
    
    private var fullDiskAccessBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.title3)
                Text("Full Disk Access erforderlich")
                    .fontWeight(.semibold)
            }
            
            Text("iMessage und Telefon/FaceTime lesen lokale Datenbanken. Dafür muss die App unter **Systemeinstellungen → Datenschutz & Sicherheit → Festplattenvollzugriff** zugelassen werden.")
                .font(.caption)
                .foregroundStyle(.secondary)
            
            HStack(spacing: 12) {
                Button(action: openFullDiskAccessSettings) {
                    Label("Systemeinstellungen öffnen", systemImage: "gear")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                
                Button(action: {
                    Task { await contactManager.checkDataSourceAvailability() }
                }) {
                    Label("Erneut prüfen", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(.orange.opacity(0.3), lineWidth: 1)
        )
    }
    
    private func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }
    
    // MARK: - Helper Views
    
    private func settingsSection<Content: View>(
        _ title: String,
        icon: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon)
                .font(.title3)
                .fontWeight(.semibold)
            
            VStack(alignment: .leading, spacing: 8) {
                content()
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }
    
    private func dataSourceRow(_ source: DataSource) -> some View {
        let status = contactManager.dataSourceStatuses[source] ?? .checking
        return HStack {
            Image(systemName: source.icon)
                .frame(width: 20)
            Text(source.displayName)
            Spacer()
            
            if let count = contactManager.lastSyncResults[source] {
                Text("\(count)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            
            Circle()
                .fill(status.color)
                .frame(width: 8, height: 8)
            Text(status.label)
                .font(.caption)
                .foregroundStyle(status.color)
            
            // FDA-Quellen bekommen einen Button
            if case .needsAccess = status,
               [.imessage, .phone].contains(source) {
                Button(action: openFullDiskAccessSettings) {
                    Image(systemName: "arrow.right.circle")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.blue)
                .help("Full Disk Access in Systemeinstellungen öffnen")
            }
        }
        .accessibilityLabel("\(source.displayName): \(status.label)")
    }
    
    // MARK: - Export / Import
    
    private func exportData() {
        let panel = NSSavePanel()
        panel.title = "Kontakte exportieren"
        panel.nameFieldStringValue = "cms-family-friends-export.json"
        panel.allowedContentTypes = [.json]
        
        guard panel.runModal() == .OK, let url = panel.url else { return }
        dataMessage = nil
        dataError = nil
        
        do {
            try DataExporter.exportData(from: modelContext).write(to: url, options: .atomic)
            dataMessage = "Export erfolgreich!"
        } catch {
            dataError = "Export fehlgeschlagen: \(error.localizedDescription)"
        }
    }

    private func importData(_ selection: Result<URL, Error>) {
        dataMessage = nil
        dataError = nil
        do {
            let url = try selection.get()
            let hasScope = url.startAccessingSecurityScopedResource()
            defer { if hasScope { url.stopAccessingSecurityScopedResource() } }
            let result = try DataExporter.importData(from: Data(contentsOf: url), into: modelContext)
            dataMessage = "Import: \(result.newContacts) Kontakte, \(result.newGroups) Gruppen und \(result.newEvents) Einträge neu"
        } catch {
            dataError = "Import fehlgeschlagen: \(error.localizedDescription)"
        }
    }
    
    // MARK: - Launch at Login
    
    private func setLaunchAtLogin(_ enabled: Bool) {
        loginError = nil
        if enabled {
            if #available(macOS 13.0, *) {
                do {
                    try SMAppService.mainApp.register()
                } catch {
                    launchAtLogin = false
                    loginError = "Autostart konnte nicht aktiviert werden: \(error.localizedDescription)"
                }
            }
        } else {
            if #available(macOS 13.0, *) {
                do {
                    try SMAppService.mainApp.unregister()
                } catch {
                    loginError = "Autostart konnte nicht deaktiviert werden: \(error.localizedDescription)"
                }
            }
        }
    }
}
