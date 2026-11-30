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
                DashboardView().tag(0)
            }
            CronsView().tag(1)
            EnvsView().tag(2)
            ScriptsView().tag(3)
            MoreView().tag(4)
        }
        .toolbar(.hidden, for: .tabBar)
        .safeAreaInset(edge: .bottom) { tabBar }
        .onChange(of: appState.dashboardSupported) { supported in
            if !supported && selectedTab == 0 { selectedTab = 1 }
        }
        .onAppear {
            if !appState.dashboardSupported && selectedTab == 0 { selectedTab = 1 }
        }
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            if appState.dashboardSupported {
                tabButton(tag: 0, title: "仪表盘", icon: "gauge.with.dots.needle.33percent")
                    .contextMenu {
                        Button(role: .destructive) {
                            appState.setDashboardHidden(true)
                            if selectedTab == 0 { selectedTab = 1 }
                        } label: {
                            Label("隐藏仪表盘", systemImage: "eye.slash")
                        }
                    }
            }
            tabButton(tag: 1, title: "定时任务", icon: "clock")
            tabButton(tag: 2, title: "环境变量", icon: "list.bullet.rectangle")
            tabButton(tag: 3, title: "脚本", icon: "doc.text")
            tabButton(tag: 4, title: "更多", icon: "ellipsis.circle")
        }
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background { tabBarBackground }
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    @ViewBuilder
    private var tabBarBackground: some View {
        if #available(iOS 26.0, *) {

            Rectangle()
                .fill(.clear)
                .glassEffect(.regular, in: Rectangle())
                .ignoresSafeArea(edges: .bottom)
        } else {
            Rectangle().fill(.ultraThinMaterial)
                .ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .top) {
                    Rectangle().fill(Color.primary.opacity(0.12)).frame(height: 0.5)
                }
        }
    }

    private func tabButton(tag: Int, title: String, icon: String) -> some View {
        let selected = selectedTab == tag
        return Button {
            withAnimation(.nanoSpring) { selectedTab = tag }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 20))
                Text(title)
                    .font(.caption2)
            }

            .foregroundColor(selected ? theme.accent : .secondary)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
                if let p = appState.currentProfile {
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
            }
            .navigationTitle("更多")
        }
    }
}
