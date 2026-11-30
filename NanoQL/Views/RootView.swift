import SwiftUI

struct RootView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var theme: ThemeSettings
    @State private var selectedTab = 0
    @State private var booted = false

    var body: some View {
        Group {
            if appState.profiles.isEmpty {
                ServerSetupView(isFirstRun: true)
            } else if !appState.isLoggedIn {
                LoginView()
            } else {
                mainTabs
            }
        }
        .task {
            if !booted {
                booted = true
                if appState.currentProfile != nil {
                    await appState.attemptLogin()
                }
            }
        }
    }

    private var mainTabs: some View {
        TabView(selection: $selectedTab) {
            if appState.dashboardSupported {
                DashboardView()
                    .tabItem { Label("仪表盘", systemImage: "gauge.with.dots.needle.33percent") }
                    .tag(0)
            }
            CronsView()
                .tabItem { Label("定时任务", systemImage: "clock") }
                .tag(1)
            EnvsView()
                .tabItem { Label("环境变量", systemImage: "list.bullet.rectangle") }
                .tag(2)
            ScriptsView()
                .tabItem { Label("脚本", systemImage: "doc.text") }
                .tag(3)
            MoreView()
                .tabItem { Label("更多", systemImage: "ellipsis.circle") }
                .tag(4)
        }
        .tint(theme.accent)
        .onChange(of: appState.dashboardSupported) { supported in
            if !supported && selectedTab == 0 { selectedTab = 1 }
        }
        .onAppear {
            if !appState.dashboardSupported && selectedTab == 0 { selectedTab = 1 }
        }
    }
}

struct MoreView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        NavigationStack {
            List {
                Section("面板管理") {
                    NavigationLink { SubscriptionsView() } label: {
                        Label("订阅管理", systemImage: "arrow.triangle.2.circlepath")
                    }
                    NavigationLink { DependenciesView() } label: {
                        Label("依赖管理", systemImage: "shippingbox")
                    }
                    NavigationLink { ConfigsView() } label: {
                        Label("配置文件", systemImage: "gearshape.2")
                    }
                    NavigationLink { LogsView() } label: {
                        Label("系统日志", systemImage: "doc.plaintext")
                    }
                    NavigationLink { AppsView() } label: {
                        Label("应用管理", systemImage: "app.badge")
                    }
                }
                Section("账户与系统") {
                    NavigationLink { SettingsView() } label: {
                        Label("设置", systemImage: "gearshape")
                    }
                    NavigationLink { BackupView() } label: {
                        Label("备份与恢复", systemImage: "externaldrive")
                    }
                    NavigationLink { MCPView() } label: {
                        Label("MCP 服务", systemImage: "antenna.radiowaves.left.and.right")
                    }
                }
                if appState.profiles.count > 1 {
                    Section("当前服务器") {
                        ForEach(appState.profiles) { p in
                            Button {
                                if p.id != appState.currentProfileID {
                                    Task { await appState.switchTo(p) }
                                }
                            } label: {
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(p.displayName).font(.subheadline)
                                        Text(p.baseURL).font(.caption).foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    if p.id == appState.currentProfileID {
                                        Image(systemName: "checkmark")
                                            .foregroundColor(.accentColor)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else if let p = appState.currentProfile {
                    Section("当前服务器") {
                        HStack {
                            Image(systemName: "server.rack")
                            VStack(alignment: .leading) {
                                Text(p.displayName).font(.subheadline)
                                Text(p.baseURL).font(.caption).foregroundColor(.secondary)
                            }
                        }
                    }
                }
                Section {
                    if appState.dashboardSupported {
                        Button(role: .destructive) {
                            appState.setDashboardHidden(true)
                        } label: {
                            Label("隐藏仪表盘", systemImage: "eye.slash")
                        }
                    } else {
                        Button {
                            appState.setDashboardHidden(false)
                        } label: {
                            Label("显示仪表盘", systemImage: "eye")
                        }
                    }
                }
            }
            .navigationTitle("更多")
        }
    }
}
