import SwiftUI
import SwiftData

struct ContentView: View {
    @EnvironmentObject var contactManager: ContactManager
    @EnvironmentObject var reminderManager: ReminderManager
    @Environment(\.modelContext) private var modelContext
    @State private var selectedTab: SidebarTab = .dashboard
    @State private var selectedGroup: ContactGroup?
    @State private var searchText = ""
    
    var body: some View {
        NavigationSplitView {
            SidebarView(selectedTab: $selectedTab, selectedGroup: $selectedGroup)
        } detail: {
            switch selectedTab {
            case .settings:
                SettingsView()
            default:
                if let group = selectedGroup {
                    ContactListView(searchText: $searchText, filterGroup: group)
                        .id(group.id)
                } else {
                    switch selectedTab {
                    case .dashboard:
                        DashboardView(searchText: searchText)
                    case .contacts:
                        ContactListView(searchText: $searchText)
                    case .groups:
                        GroupListView()
                    case .settings:
                        SettingsView()
                    }
                }
            }
        }
        .searchable(text: $searchText, prompt: "Kontakte durchsuchen...")
        .navigationTitle(selectedGroup?.name ?? selectedTab.title)
        .onAppear {
            contactManager.setContainer(modelContext.container)
            AvatarImageCache.shared.warmUp(container: modelContext.container)
            contactManager.startTracking()
            reminderManager.start(container: modelContext.container) {
                await contactManager.performSync()
            }
        }
        // Nach einem Anruf/einer Nachricht zur App wechseln → sofort synchronisieren,
        // damit die Erinnerung ohne Wartezeit verschwindet (ContactManager drosselt auf 60 s).
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await contactManager.performSync() }
        }
        .safeAreaInset(edge: .bottom) {
            // Sync-Fehler Banner
            if !contactManager.syncErrors.isEmpty {
                syncErrorBanner
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut, value: contactManager.syncErrors.isEmpty)
    }
    
    // MARK: - Sync Error Banner
    private var syncErrorBanner: some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
            Text("\(contactManager.syncErrors.count) Datenquelle(n) mit Fehlern")
                .font(.caption)
            Spacer()
            Button("Details") {
                selectedTab = .settings
            }
            .font(.caption)
            .buttonStyle(.bordered)
        }
        .padding(8)
        .background(.red.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .padding(.horizontal)
    }
}

enum SidebarTab: String, CaseIterable {
    case dashboard = "Dashboard"
    case contacts = "Kontakte"
    case groups = "Gruppen"
    case settings = "Einstellungen"
    
    var title: String { rawValue }
    
    var icon: String {
        switch self {
        case .dashboard: return "square.grid.2x2"
        case .contacts: return "person.2"
        case .groups: return "person.3"
        case .settings: return "gear"
        }
    }
}

struct SidebarView: View {
    @Binding var selectedTab: SidebarTab
    @Binding var selectedGroup: ContactGroup?
    @EnvironmentObject var contactManager: ContactManager
    @Query(sort: \ContactGroup.priority, order: .reverse) private var groups: [ContactGroup]
    
    var body: some View {
        List(selection: $selectedTab) {
            Section {
                Label(SidebarTab.dashboard.title, systemImage: SidebarTab.dashboard.icon)
                    .tag(SidebarTab.dashboard)
                
                Label(SidebarTab.contacts.title, systemImage: SidebarTab.contacts.icon)
                    .tag(SidebarTab.contacts)
                    // Gruppenfilter zurücksetzen, auch wenn selectedTab bereits .contacts ist
                    .simultaneousGesture(TapGesture().onEnded {
                        selectedGroup = nil
                    })
                
                Label(SidebarTab.groups.title, systemImage: SidebarTab.groups.icon)
                    .tag(SidebarTab.groups)
            }
            
            if !groups.isEmpty {
                Section("Gruppen") {
                    ForEach(groups, id: \.id) { group in
                        Label {
                            HStack {
                                Text(group.name)
                                Spacer()
                                if group.overdueCount > 0 {
                                    Text("\(group.overdueCount)")
                                        .font(.caption2)
                                        .fontWeight(.bold)
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1)
                                        .background(.red)
                                        .clipShape(Capsule())
                                } else {
                                    Text("\(group.contacts.count)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        } icon: {
                            Image(systemName: group.icon)
                                .foregroundStyle(Color(hex: group.colorHex) ?? .blue)
                        }
                        .tag(SidebarTab.contacts)
                        .onTapGesture {
                            selectedGroup = group
                            selectedTab = .contacts
                        }
                    }
                }
            }
            
            Section {
                Label(SidebarTab.settings.title, systemImage: SidebarTab.settings.icon)
                    .tag(SidebarTab.settings)
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 180, ideal: 220)
        .onChange(of: selectedTab) { _, newValue in
            if newValue != .contacts {
                selectedGroup = nil
            }
        }
    }
}

struct MenuBarView: View {
    @EnvironmentObject var contactManager: ContactManager
    @EnvironmentObject var reminderManager: ReminderManager
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Erinnerungen")
                .font(.headline)
            
            Divider()
            
            if reminderManager.entries.isEmpty {
                Text("Keine überfälligen Kontakte")
                    .foregroundStyle(.secondary)
                    .font(.caption)
            } else {
                ForEach(reminderManager.entries.prefix(8)) { entry in
                    HStack {
                        Text(entry.name)
                            .lineLimit(1)
                        Spacer()
                        Text("\(entry.daysOverdue) T. überfällig")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                if reminderManager.entries.count > 8 {
                    Text("und \(reminderManager.entries.count - 8) weitere")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            
            if contactManager.isSyncing {
                Label("Synchronisiere...", systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            
            Divider()

            Button("CMS öffnen") {
                NSApplication.shared.activate(ignoringOtherApps: true)
                for window in NSApplication.shared.windows where window.canBecomeMain {
                    window.makeKeyAndOrderFront(nil)
                }
            }
            
            Button("Beenden") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
        .padding()
        .frame(width: 250)
    }
}

#Preview {
    ContentView()
        .environmentObject(ContactManager())
        .environmentObject(ReminderManager())
}
