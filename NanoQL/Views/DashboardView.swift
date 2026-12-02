import SwiftUI

struct DashboardView: View {
    @EnvironmentObject var appState: AppState
    @State private var overview: DashboardOverview? = nil
    @State private var topTime: [TopTask] = []
    @State private var topCount: [TopTask] = []
    @State private var systemRuntime: SystemRuntime? = nil
    @State private var labels: [LabelStat] = []
    @State private var systemInfo: SystemInfo? = nil
    @State private var errorText: String? = nil
    @State private var unsupported = false
    @State private var isLoading = false
    @State private var updateInfo: UpdateCheckInfo? = nil
    @State private var checkingUpdate = false
    @State private var loadGeneration = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ServerSwitcher()
                    if unsupported {
                        Text("当前面板版本不支持仪表盘统计，仅显示任务概览")
                            .foregroundColor(.secondary).font(.subheadline)
                    }
                    overviewCards
                    topListsCard
                    labelsCard
                    runtimeCard
                }
                .padding()
            }
            .groupedPage()
            .errorToast(errorText)
            .navigationTitle("仪表盘")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        Task { await load() }
                    } label: { Image(systemName: "arrow.clockwise") }
                }
            }
            .refreshable { await load() }
            .task(id: appState.currentProfileID) { await load() }
            .task(id: appState.dashboardReloadTrigger) { await load() }
            .overlay {
                if isLoading && overview == nil { ProgressView().transition(.opacity) }
            }
            .animation(.easeInOut(duration: 0.2), value: isLoading)
            .animation(.nanoSpring, value: overview == nil)
        }
    }

    private var overviewCards: some View {
        let cols = [GridItem(.flexible()), GridItem(.flexible())]
        return LazyVGrid(columns: cols, spacing: 12) {
            StatCard(title: "定时任务", value: overview?.total.map(String.init) ?? "-", icon: "clock")
            StatCard(title: "启用中", value: overview?.enabled.map(String.init) ?? "-", icon: "play.circle")
            StatCard(title: "已禁用", value: overview?.disabled.map(String.init) ?? "-", icon: "pause.circle")
            StatCard(title: "今日运行", value: overview?.todayRuns.map(String.init) ?? "-", icon: "calendar")
            NavigationLink {
                DashboardTaskListView(mode: .success)
            } label: {
                StatCard(title: "今日成功", value: overview?.todaySuccess.map(String.init) ?? "-", icon: "checkmark.circle")
                    .overlay(alignment: .trailing) {
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.trailing, 12)
                    }
            }
            .buttonStyle(.plain)
            NavigationLink {
                DashboardTaskListView(mode: .fail)
            } label: {
                StatCard(title: "今日失败", value: overview?.todayFail.map(String.init) ?? "-", icon: "xmark.circle")
                    .overlay(alignment: .trailing) {
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.trailing, 12)
                    }
            }
            .buttonStyle(.plain)
            StatCard(title: "成功率", value: overview?.successRate.map { "\($0)%" } ?? "-", icon: "percent")
            StatCard(title: "平均耗时", value: formatDuration(overview?.avgTime.map { $0 / 1000 }), icon: "timer")
        }
    }

    private var runtimeCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let s = systemRuntime {
                Text("系统资源").font(.headline)
                if let heapUsed = s.heapUsed, let heapTotal = s.heapTotal, heapTotal > 0 {
                    ResourceRow(title: "内存（堆）", fraction: min(max(heapUsed / heapTotal, 0), 1),
                                text: "\(Int(heapUsed)) / \(Int(heapTotal)) MB")
                }
                if let load = s.loadAvg, !load.isEmpty {
                    Text("负载：" + load.map { String(format: "%.2f", $0) }.joined(separator: " / "))
                        .font(.caption).foregroundColor(.secondary)
                }
                if let up = s.uptime {
                    Text("面板已运行 \(formatDuration(up))").font(.caption).foregroundColor(.secondary)
                }
            }
            if let info = systemInfo {
                Divider().padding(.vertical, 2)
                Text("面板信息").font(.headline)
                if let v = info.version { infoRow("版本", v) }
                if let b = info.branch { infoRow("分支", b) }
                if let t = info.publishTime { infoRow("发布时间", formatDateTime(t)) }
                Button {
                    Task { await checkForUpdate() }
                } label: {
                    HStack {
                        Text("检测更新").foregroundColor(.accentColor)
                        Spacer()
                        if checkingUpdate { ProgressView() }
                    }
                    .font(.subheadline)
                }
                if let u = updateInfo {
                    if u.hasNewVersion == true {
                        Text("发现新版本 \(u.lastVersion ?? "")")
                            .font(.caption).foregroundColor(.orange)
                    } else {
                        Text("已是最新版本 \(u.lastVersion ?? "")")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    if let log = u.lastLog, !log.isEmpty {
                        Text(log).font(.caption).foregroundColor(.secondary).lineLimit(5)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .cardStyle()
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundColor(.secondary)
            Spacer()
            Text(value)
        }
        .font(.subheadline)
    }

    private var topListsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !topTime.isEmpty {
                Text("耗时最长").font(.headline)
                ForEach(topTime.prefix(5)) { t in
                    HStack {
                        Text(t.name).lineLimit(1)
                        Spacer()
                        Text(formatDuration(t.avgTime.map { $0 / 1000 })).foregroundColor(.secondary)
                    }
                    .font(.subheadline)
                }
            }
            if !topCount.isEmpty {
                Text("运行最多").font(.headline)
                ForEach(topCount.prefix(5)) { t in
                    HStack {
                        Text(t.name).lineLimit(1)
                        Spacer()
                        Text("\(t.runCount ?? 0) 次").foregroundColor(.secondary)
                    }
                    .font(.subheadline)
                }
            }
            if topTime.isEmpty && topCount.isEmpty {
                Text("排行榜暂无数据").font(.headline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .cardStyle()
    }

    private var labelsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("任务标签").font(.headline)
            if labels.isEmpty {
                Text("暂无标签").foregroundColor(.secondary)
            } else {
                ForEach(labels) { l in
                    HStack {
                        Text(l.label)
                        Spacer()
                        Text("任务 \(l.count) · 今日 \(l.todayRuns)").foregroundColor(.secondary)
                    }
                    .font(.subheadline)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .cardStyle()
    }

    private func frac(_ used: Double?, _ total: Double?) -> Double {
        guard let u = used, let t = total, t > 0 else { return 0 }
        return min(max(u / t, 0), 1)
    }

    private func load() async {
        loadGeneration += 1
        let generation = loadGeneration
        guard let api = appState.api else {
            isLoading = false
            return
        }
        if overview == nil, let pid = appState.currentProfileID {
            let cachedOverview = await CacheStore.load(DashboardOverview.self, profileID: pid, key: "dashboardOverview")
            let cachedSystemInfo = await CacheStore.load(SystemInfo.self, profileID: pid, key: "systemInfo")
            // 等待期间切了服务器或触发了新 load：丢弃这次读到的旧缓存
            guard generation == loadGeneration else { return }
            overview = cachedOverview
            systemInfo = cachedSystemInfo
        }
        isLoading = true
        defer { if generation == loadGeneration { isLoading = false } }
        errorText = nil

        let pid = appState.currentProfileID
        let flagKey = pid.map { "dashboardUnsupported.\($0)" }
        if let flagKey, UserDefaults.standard.bool(forKey: flagKey) {
            unsupported = true
            _ = await loadFallbackOverview(api: api, generation: generation)
            if let v = try? await api.systemInfo() {
                guard generation == loadGeneration else { return }
                systemInfo = v
                if let pid { Task { await CacheStore.save(v, profileID: pid, key: "systemInfo") } }
            }
            return
        }

        func opt<T>(_ op: @escaping () async throws -> T) async -> T? { try? await op() }
        async let systemR = opt { try await api.dashboardSystem() }
        async let topTimeR = opt { try await api.dashboardTopTime() }
        async let topCountR = opt { try await api.dashboardTopCount() }
        async let labelsR = opt { try await api.dashboardLabels() }
        async let infoR = opt { try await api.systemInfo() }
        do {
            let ov = try await api.dashboardOverview()
            guard generation == loadGeneration else { return }
            overview = ov
            unsupported = false
            if let flagKey { UserDefaults.standard.removeObject(forKey: flagKey) }
            if let pid = appState.currentProfileID, let overview {
                Task { await CacheStore.save(overview, profileID: pid, key: "dashboardOverview") }
            }
        } catch {
            guard generation == loadGeneration else { return }
            if !error.isCancellation {

                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if let v = try? await api.dashboardOverview() {
                    guard generation == loadGeneration else { return }
                    overview = v
                    unsupported = false
                    if let flagKey { UserDefaults.standard.removeObject(forKey: flagKey) }
                    if let pid = appState.currentProfileID {
                        Task { await CacheStore.save(v, profileID: pid, key: "dashboardOverview") }
                    }
                } else {
                    let loadedFallback = await loadFallbackOverview(api: api, generation: generation)
                    guard generation == loadGeneration else { return }
                    if loadedFallback {
                        unsupported = true
                        if let flagKey { UserDefaults.standard.set(true, forKey: flagKey) }
                        appState.refreshDashboardSupported()
                    } else if overview == nil {
                        errorText = error.localizedDescription
                    }
                }
            }
        }
        let system = await systemR
        let topTime = await topTimeR
        let topCount = await topCountR
        let labels = await labelsR
        let info = await infoR
        guard generation == loadGeneration else { return }
        systemRuntime = system ?? systemRuntime
        if let topTime { self.topTime = topTime }
        if let topCount { self.topCount = topCount }
        if let labels { self.labels = labels }
        if let info {
            systemInfo = info
            if let pid = appState.currentProfileID {
                Task { await CacheStore.save(info, profileID: pid, key: "systemInfo") }
            }
        }
    }

    private func checkForUpdate() async {
        guard let api = appState.api else { return }
        checkingUpdate = true
        defer { checkingUpdate = false }
        if let u = try? await api.checkUpdate() {
            updateInfo = u
        }
    }

    private func loadFallbackOverview(api: APIClient, generation: Int) async -> Bool {
        guard let crons = try? await api.listCrons(), generation == loadGeneration else { return false }
        var o = DashboardOverview()
        o.total = crons.count
        o.enabled = crons.filter { $0.isEnabled }.count
        o.disabled = crons.count - (o.enabled ?? 0)
        overview = o
        return true
    }

}


struct StatCard: View {
    var title: String
    var value: String
    var icon: String
    var action: (() -> Void)? = nil
    var body: some View {
        Group {
            if let action {
                Button(action: action) { content }
                    .buttonStyle(.plain)
            } else {
                content
            }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: icon).foregroundColor(.accentColor)
                Text(title).font(.caption).foregroundColor(.secondary)
            }
            Text(value).font(.title2.bold())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .cardStyle()
        .contentShape(Rectangle())
    }
}

struct ResourceRow: View {
    var title: String
    var fraction: Double
    var text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.subheadline)
                Spacer()
                Text(text).font(.caption).foregroundColor(.secondary)
            }
            ProgressView(value: fraction)
        }
    }
}

enum DashboardTaskListMode: String, Identifiable, Hashable {
    case success, fail
    var id: String { rawValue }
    var title: String { self == .success ? "今日成功" : "今日失败" }
    var isSuccess: Bool { self == .success }
}

struct DashboardTaskListView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) var dismiss
    let mode: DashboardTaskListMode
    @State private var tasks: [DashboardTask] = []
    @State private var crons: [CronItem] = []
    @State private var isLoading = false

    var body: some View {
        NavigationStack {
            List {
                ForEach(tasks) { t in
                    if let cron = crons.first(where: { $0.id == t.id }) {
                        NavigationLink {
                            CronDetailView(cron: cron) { await load() }
                        } label: {
                            taskRow(t)
                        }
                    } else {
                        taskRow(t)
                    }
                }
                if tasks.isEmpty && !isLoading {
                    Text(mode.isSuccess ? "今日暂无成功任务" : "今日暂无失败任务")
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle(mode.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("关闭") { dismiss() } }
            }
            .task { await load() }
            .overlay { if isLoading && tasks.isEmpty { ProgressView() } }
        }
    }

    private func load() async {
        guard let api = appState.api else { return }
        isLoading = true
        defer { isLoading = false }
        if mode.isSuccess {
            if let v = try? await api.dashboardSuccesses() { tasks = v.filter { !$0.deleted } }
        } else {
            if let v = try? await api.dashboardFailures() { tasks = v.filter { !$0.deleted } }
        }
        if let c = try? await api.listCrons() { crons = c }
    }

    @ViewBuilder
    private func taskRow(_ t: DashboardTask) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(t.name).lineLimit(1)
                if !t.command.isEmpty {
                    Text(t.command).font(.caption).foregroundColor(.secondary).lineLimit(1)
                }
            }
            Spacer()
            if let c = mode.isSuccess ? t.successCount : t.failCount {
                Text("\(c) 次")
                    .font(.caption)
                    .foregroundColor(mode.isSuccess ? .green : .red)
            }
        }
    }
}
