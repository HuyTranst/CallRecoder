import SwiftUI

@main
struct CallRecorderProApp: App {
    @StateObject private var dataStore = DataStore.shared
    @StateObject private var security = SecurityService.shared
    @ObservedObject private var player = AudioPlayerService.shared
    @Environment(\.scenePhase) private var scenePhase

    @State private var selectedTab: Int = 0
    @State private var openedRecord: CallRecord?
    @State private var isAppInactiveOverlayVisible: Bool = false

    var body: some Scene {
        WindowGroup {
            ZStack {
                VStack(spacing: 0) {
                    TabView(selection: $selectedTab) {
                        DashboardView(selectedTab: $selectedTab) { rec in
                            openedRecord = rec
                        }
                        .tabItem {
                            Label("Trang chủ", systemImage: "house.fill")
                        }
                        .tag(0)

                        RecorderView { rec in
                            openedRecord = rec
                        }
                        .tabItem {
                            Label("Ghi âm", systemImage: "mic.fill")
                        }
                        .tag(1)

                        SearchView { rec in
                            openedRecord = rec
                        }
                        .tabItem {
                            Label("Tìm kiếm", systemImage: "magnifyingglass")
                        }
                        .tag(2)

                        LibraryView { rec in
                            openedRecord = rec
                        }
                        .tabItem {
                            Label("Thư viện", systemImage: "folder.fill")
                        }
                        .tag(3)

                        SettingsView()
                            .tabItem {
                                Label("Cài đặt", systemImage: "gearshape.fill")
                            }
                            .tag(4)
                    }
                    .tint(AppTheme.primaryBlue)

                    if player.currentRecord != nil {
                        MiniPlayerBar(player: player) { rec in
                            openedRecord = rec
                        }
                    }
                }

                // Che mờ nội dung trong App Switcher nếu bật bảo mật
                if isAppInactiveOverlayVisible && (dataStore.settings.hidePreviewContent || security.shouldLockApp(settings: dataStore.settings)) {
                    Color.black.opacity(0.92)
                        .ignoresSafeArea()
                        .overlay(
                            VStack(spacing: 12) {
                                Image(systemName: "lock.shield.fill")
                                    .font(.system(size: 48))
                                    .foregroundColor(AppTheme.accentTeal)
                                Text("Call Recorder Pro")
                                    .font(.title3.bold())
                                    .foregroundColor(.white)
                            }
                        )
                }

                if security.isLocked {
                    LockScreenView()
                        .transition(.opacity)
                }
            }
            .environmentObject(dataStore)
            .preferredColorScheme(dataStore.settings.appearanceMode.colorScheme)
            .sheet(item: $openedRecord) { rec in
                RecordDetailPlayerView(record: rec)
                    .environmentObject(dataStore)
            }
            .onAppear {
                if security.shouldLockApp(settings: dataStore.settings) {
                    security.isLocked = true
                }
                CallMonitorService.shared.syncWithSettings(dataStore.settings)
            }
            .onChange(of: scenePhase) { newPhase in
                switch newPhase {
                case .inactive:
                    isAppInactiveOverlayVisible = true
                case .background:
                    isAppInactiveOverlayVisible = true
                    security.lockIfNeeded(settings: dataStore.settings)
                case .active:
                    isAppInactiveOverlayVisible = false
                @unknown default:
                    break
                }
            }
        }
    }
}
