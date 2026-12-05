import SwiftUI
import UIKit

enum CronPageSheet: Identifiable {
    case editCron(CronItem?)
    case manageViews
    case editView(CronView?)

    var id: String {
        switch self {
        case .editCron(let cron): return "editCron-\(cron?.id ?? -1)"
        case .manageViews: return "manageViews"
        case .editView(let view): return "editView-\(view?.id ?? -1)"
        }
    }
}

struct CronsView: View {
    @EnvironmentObject var appState: AppState
    @State private var crons: [CronItem] = []
    @State private var search = ""
    @State private var filteredItems: [CronItem] = []
    @State private var errorText: String? = nil
    @State private var isLoading = false
    @State private var cronViews: [CronView] = []
    @State private var activeViewID: Int? = nil
    @State private var cronsViewID: Int? = nil
    @State private var viewsAvailable = false
    @State private var adhocStatuses: Set<Int> = []
    @State private var adhocLabels: Set<String> = []
    @State private var adhocAllLabels: [String] = []
    @State private var pageSheet: CronPageSheet? = nil
    @State private var deleteViewTarget: CronView? = nil
    @State private var deleteCronTarget: [Int]? = nil
    @State private var loadGeneration = 0
    @State private var scrollID: Int? = nil
    @State private var viewsProfileID: String? = nil
    @AppStorage("crons.sortMode") private var sortMode: String = "default"
    @State private var selection = Set<Int>()
    @State private var editMode: EditMode = .inactive
    @State private var manualOrder: [Int] = []

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !adhocStatuses.isEmpty || !adhocLabels.isEmpty {
                    activeFilterChips
                }

                List(selection: $selection) {
                    ForEach(filteredItems) { cron in
                        cronRow(cron)
                    }
                    .onMove { from, to in moveCrons(from: from, to: to) }
                    .moveDisabled(sortMode != "default")
                }
                .searchable(text: $search, prompt: "")
                .ignoresSafeArea(.keyboard)
                .safeAreaInset(edge: .top, spacing: 0) {
                    viewBar
                        .fixedSize(horizontal: false, vertical: true)
                }
                .onChange(of: crons) { _ in scheduleFilterUpdate() }
                .onChange(of: viewsAvailable) { _ in scheduleFilterUpdate() }
                .onChange(of: activeViewID) { _ in scheduleFilterUpdate() }
                .onChange(of: adhocStatuses) { _ in scheduleFilterUpdate() }
                .onChange(of: adhocLabels) { _ in scheduleFilterUpdate() }
                .onChange(of: cronViews) { _ in scheduleFilterUpdate() }
                .onChange(of: manualOrder) { _ in scheduleFilterUpdate() }
                .onChange(of: sortMode) { _ in scheduleFilterUpdate() }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .modifier(TopAnchoredScrollPositionModifier(scrollID: $scrollID))
                .refreshable { await load(animated: false, resetScroll: true) }
                .environment(\.editMode, $editMode)
                .animation(.nanoSpring, value: editMode)
                .overlay {
                    if !search.isEmpty {
                        VStack(spacing: 0) {
                            Color.clear.frame(height: 55)
                            ZStack(alignment: .top) {
                                Color(.systemGroupedBackground)
                                List {
                                    ForEach(searchResults) { cron in
                                        cronRow(cron)
                                    }
                                }
                                .listStyle(.plain)
                                .scrollContentBackground(.hidden)
                            }
                        }
                    }
                }
                .errorToast(errorText)
            }

            .groupedPage()
            .navigationTitle(editMode == .active ? "已选 \(selection.count) 项" : "定时任务")
            .navigationDestination(for: CronItem.self) { cron in
                LogView(title: "任务日志", chunkLoader: { offset, cursor, prev in
                    guard let api = appState.api else { throw APIError.notLoggedIn }
                    return try await api.cronLogChunk(cron.id, offset: offset, cursor: cursor, previousPath: prev)
                }, stillRunning: {
                    guard let api = appState.api else { return false }
                    let detail = try? await api.cronDetail(cron.id)
                    return detail?.isRunning ?? cron.isRunning
                })
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(editMode == .active ? "完成" : "编辑") {
                        withAnimation(.nanoSpring) {
                            editMode = editMode == .active ? .inactive : .active
                            if editMode == .inactive { selection.removeAll() }
                        }
                    }
                }
                if editMode == .active {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button(selection.count >= filteredItems.count && !filteredItems.isEmpty ? "取消全选" : "全选") {
                            if selection.count >= filteredItems.count && !filteredItems.isEmpty {
                                selection.removeAll()
                            } else {
                                selection = Set(filteredItems.map { $0.id })
                            }
                        }
                    }
                } else {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        sortMenu
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        adhocFilterButton
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button {
                            pageSheet = .editCron(nil)
                        } label: { Image(systemName: "plus") }
                    }
                }
                if editMode == .active {
                    ToolbarItemGroup(placement: .bottomBar) {
                        Button {
                            Task { await act(ids: Array(selection), op: { try await $0.runCrons(Array(selection)) }, apply: { $0.status = 0 }) }
                        } label: { Image(systemName: "play.fill").font(.system(size: 22)).padding(.bottom, 8) }
                        .disabled(selection.isEmpty)
                        Spacer()
                        Button {
                            Task { await act(ids: Array(selection), op: { try await $0.stopCrons(Array(selection)) }, apply: { $0.status = 1 }) }
                        } label: { Image(systemName: "stop.fill").font(.system(size: 22)).padding(.bottom, 8) }
                        .disabled(selection.isEmpty)
                        Spacer()
                        Button {
                            Task { await act(ids: Array(selection), op: { try await $0.enableCrons(Array(selection)) }, apply: { $0.status = 1; $0.isDisabled = 0 }) }
                        } label: { Image(systemName: "checkmark.circle").font(.system(size: 22)).padding(.bottom, 8) }
                        .disabled(selection.isEmpty)
                        Spacer()
                        Button {
                            Task { await act(ids: Array(selection), op: { try await $0.disableCrons(Array(selection)) }, apply: { $0.status = 2; $0.isDisabled = 1 }) }
                        } label: { Image(systemName: "pause.circle").font(.system(size: 22)).padding(.bottom, 8) }
                        .disabled(selection.isEmpty)
                        Spacer()
                        Button(role: .destructive) {
                            deleteCronTarget = Array(selection)
                        } label: { Image(systemName: "trash").font(.system(size: 22)).padding(.bottom, 8) }
                        .disabled(selection.isEmpty)
                    }
                }
            }
            .task {
                await load(animated: false)
                filteredItems = makeFilteredItems()
                adhocAllLabels = Array(Set((await loadCountsCrons()).flatMap(\.labels))).sorted()
            }
            .onAppear {
                if let statuses = appState.cronFilterStatuses {
                    adhocStatuses = statuses
                    appState.cronFilterStatuses = nil
                }
            }
            .sheet(item: $pageSheet) { sheet in
                switch sheet {
                case .editCron(let cron):
                    CronEditView(cron: cron) { await load() }
                case .manageViews:
                    ManageCronViewsSheet(
                        views: cronViews,
                        onToggle: { view, enabled in await toggleView(view, enabled: enabled) },
                        onMove: { from, to in await moveView(from: from, to: to) },
                        onEdit: { view in pageSheet = .editView(view) },
                        onDelete: { view in await deleteView(view) },
                        onClose: { pageSheet = nil }
                    )
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                case .editView(let view):
                    CronViewEditorSheet(
                        editingView: view,
                        loadCounts: { await loadCountsCrons() },
                        loadSubscriptions: { await loadSubscriptionsForEditor() },
                        onSave: { payload in await saveView(payload) },
                        onClose: { pageSheet = nil }
                    )
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                }
            }
            .alert("确认删除", isPresented: Binding(
                get: { deleteViewTarget != nil },
                set: { if !$0 { deleteViewTarget = nil } }
            )) {
                Button("取消", role: .cancel) { deleteViewTarget = nil }
                Button("删除", role: .destructive) {
                    if let v = deleteViewTarget {
                        deleteViewTarget = nil
                        Task { await deleteView(v) }
                    }
                }
            } message: {
                Text("确认删除视图 \(deleteViewTarget?.name ?? "") 吗")
            }
            .alert("确认删除任务", isPresented: Binding(
                get: { deleteCronTarget != nil },
                set: { if !$0 { deleteCronTarget = nil } }
            )) {
                Button("取消", role: .cancel) { deleteCronTarget = nil }
                Button("删除", role: .destructive) {
                    if let ids = deleteCronTarget {
                        deleteCronTarget = nil
                        Task { await deleteCronsLocally(ids) }
                    }
                }
            } message: {
                Text("确认删除 \(deleteCronTarget?.count ?? 0) 个任务吗？此操作不可撤销")
            }
            .overlay {
                if isLoading && crons.isEmpty { ProgressView().transition(.opacity) }
            }
            .animation(.easeInOut(duration: 0.2), value: isLoading)
        }
    }

    private func cronRow(_ cron: CronItem) -> some View {
        NavigationLink {
            CronDetailView(cron: cron) { await load() }
        } label: {
            CronRow(cron: cron)
        }
        .disabled(editMode == .active)
        .tag(cron.id)
        .cardRow(disabled: !cron.isEnabled)
        .swipeActions(edge: .leading) {
            if cron.isRunning {
                Button {
                    Task { await act(ids: [cron.id], op: { try await $0.stopCrons([cron.id]) }, apply: { $0.status = 1 }) }
                } label: { Label("停止", systemImage: "stop.circle") }
                .tint(.orange)
            } else {
                Button {
                    Task { await act(ids: [cron.id], op: { try await $0.runCrons([cron.id]) }, apply: { $0.status = 0 }) }
                } label: { Label("运行", systemImage: "play.circle") }
                .tint(.green)
            }
            NavigationLink(value: cron) {
                Image(systemName: "doc.text")
            }
            .tint(.blue)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                deleteCronTarget = [cron.id]
            } label: { Label("删除", systemImage: "trash") }
            .tint(.red)
            Button {
                pageSheet = .editCron(cron)
            } label: { Label("编辑", systemImage: "pencil") }
            .tint(.gray)
            if cron.isEnabled {
                Button {
                    Task { await act(ids: [cron.id], op: { try await $0.disableCrons([cron.id]) }, apply: { $0.status = 2; $0.isDisabled = 1 }) }
                } label: { Label("禁用", systemImage: "pause.circle") }
                .tint(.orange)
            } else {
                Button {
                    Task { await act(ids: [cron.id], op: { try await $0.enableCrons([cron.id]) }, apply: { $0.status = 1; $0.isDisabled = 0 }) }
                } label: { Label("启用", systemImage: "checkmark.circle") }
                .tint(.green)
            }
        }
    }

    private var sortMenu: some View {
        Menu {
            Button { sortMode = "default" } label: { Label("默认", systemImage: sortMode == "default" ? "checkmark" : "") }
            Button { sortMode = "enabledFirst" } label: { Label("启用优先", systemImage: sortMode == "enabledFirst" ? "checkmark" : "") }
            Button { sortMode = "lastRun" } label: { Label("按上次运行", systemImage: sortMode == "lastRun" ? "checkmark" : "") }
            Button { sortMode = "name" } label: { Label("按名称", systemImage: sortMode == "name" ? "checkmark" : "") }
        } label: {
            Image(systemName: "arrow.up.arrow.down")
        }
    }

    @ViewBuilder
    private var adhocFilterButton: some View {
        if #available(iOS 17.0, *) {
            adhocFilterMenu.menuActionDismissBehavior(.disabled)
        } else {
            adhocFilterMenu
        }
    }

    private var adhocFilterMenu: some View {
        Menu {
            Toggle("运行中", isOn: statusBinding(0))
            Toggle("空闲中", isOn: statusBinding(1))
            Toggle("已禁用", isOn: statusBinding(2))
            Toggle("排队中", isOn: statusBinding(3))
            if !adhocAllLabels.isEmpty {
                Divider()
                ForEach(adhocAllLabels, id: \.self) { label in
                    Toggle(label, isOn: labelBinding(label))
                }
            }
            if !adhocStatuses.isEmpty || !adhocLabels.isEmpty {
                Divider()
                Button("清除筛选", role: .destructive) {
                    adhocStatuses = []
                    adhocLabels = []
                    Task { await load() }
                }
            }
        } label: {
            Image(systemName: "line.3.horizontal.decrease.circle.fill")
        }
        .accessibilityLabel("筛选")
    }

    private func statusBinding(_ status: Int) -> Binding<Bool> {
        Binding(
            get: { adhocStatuses.contains(status) },
            set: { isOn in
                if isOn { adhocStatuses.insert(status) } else { adhocStatuses.remove(status) }
                Task { await load() }
            }
        )
    }

    private func labelBinding(_ label: String) -> Binding<Bool> {
        Binding(
            get: { adhocLabels.contains(label) },
            set: { isOn in
                if isOn { adhocLabels.insert(label) } else { adhocLabels.remove(label) }
                Task { await load() }
            }
        )
    }

    private func searchOK(_ c: CronItem) -> Bool {
        search.isEmpty || c.name.localizedCaseInsensitiveContains(search)
            || c.command.localizedCaseInsensitiveContains(search)
            || c.schedule.localizedCaseInsensitiveContains(search)
            || c.labels.contains { $0.localizedCaseInsensitiveContains(search) }
    }

    private var searchResults: [CronItem] {
        search.isEmpty ? [] : filteredItems.filter { searchOK($0) }
    }

    private func makeFilteredItems() -> [CronItem] {
        let base: [CronItem]
        if viewsAvailable {
            base = crons
        } else {
            base = crons.filter { c in
                let statusOK = adhocStatuses.isEmpty || adhocStatuses.contains { s in
                    s == 2 ? (c.status == 2 || !c.isEnabled) : (c.status == s && c.isEnabled)
                }
                let labelOK = adhocLabels.isEmpty || adhocLabels.allSatisfy { c.labels.contains($0) }
                return statusOK && labelOK
            }
        }

        if let v = activeView, !v.sorts.isEmpty { return base }

        switch sortMode {
        case "enabledFirst":

            return base.enumerated().sorted { x, y in
                let a = x.element, b = y.element
                if a.isEnabled != b.isEnabled { return a.isEnabled }
                if a.isPinned != b.isPinned { return a.isPinned > b.isPinned }
                return x.offset < y.offset
            }.map(\.element)
        case "lastRun":

            return base.enumerated().sorted { x, y in
                let a = x.element.lastStartTime ?? 0, b = y.element.lastStartTime ?? 0
                if a != b { return a > b }
                return x.offset < y.offset
            }.map(\.element)
        case "name":
            return base.sorted { $0.name < $1.name }
        default:

            let orderIndex = Dictionary(uniqueKeysWithValues: manualOrder.enumerated().map { ($1, $0) })
            return base.enumerated().sorted { x, y in
                let a = x.element, b = y.element
                if a.isPinned != b.isPinned { return a.isPinned > b.isPinned }
                let ia = orderIndex[a.id] ?? Int.max, ib = orderIndex[b.id] ?? Int.max
                if ia != ib { return ia < ib }
                return x.offset < y.offset
            }.map(\.element)
        }
    }

    private func scheduleFilterUpdate() {
        filteredItems = makeFilteredItems()
    }

    private var orderKey: String? {

        appState.currentProfileID.map { "crons.manualOrder.v2.\($0)" }
    }

    private func loadManualOrder() {
        if let k = orderKey {
            manualOrder = UserDefaults.standard.array(forKey: k) as? [Int] ?? []
        }
    }

    private func saveManualOrder() {
        if let k = orderKey {
            UserDefaults.standard.set(manualOrder, forKey: k)
        }
    }

    private func moveCrons(from: IndexSet, to: Int) {

        if sortMode != "default" { sortMode = "default" }
        var displayed = filteredItems
        displayed.move(fromOffsets: from, toOffset: to)
        let displayedIDs = displayed.map(\.id)
        let rest = manualOrder.filter { !displayedIDs.contains($0) }
        manualOrder = displayedIDs + rest
        saveManualOrder()
    }

    private var activeView: CronView? {
        cronViews.first { $0.id == activeViewID }
    }

    @ViewBuilder
    private var viewBar: some View {
        if viewsAvailable {
            CronTelegramTopBar(
                views: cronViews,
                selectedViewID: $activeViewID,
                onSelectView: { _ in
                    closePopups()
                    selection.removeAll()
                    Task { await load() }
                },
                onCreateView: {
                    pageSheet = .editView(nil)
                },
                onEditView: { view in
                    pageSheet = .editView(view)
                },
                onDeleteView: { view in
                    deleteViewTarget = view
                },
                onManageViews: {
                    pageSheet = .manageViews
                }
            )
        }
    }

    private func closePopups() {
        pageSheet = nil
    }

    private var activeFilterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(adhocStatuses).sorted(), id: \.self) { s in
                    chip(statusTitle(s)) {
                        adhocStatuses.remove(s)
                        Task { await load() }
                    }
                }
                ForEach(Array(adhocLabels).sorted(), id: \.self) { label in
                    chip(label) {
                        adhocLabels.remove(label)
                        Task { await load() }
                    }
                }
                Button("清除") {
                    adhocStatuses = []
                    adhocLabels = []
                    Task { await load() }
                }
                .font(.caption)
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
        }
    }

    private func chip(_ text: String, onRemove: @escaping () -> Void) -> some View {
        Button(action: onRemove) {
            HStack(spacing: 3) {
                Text(text).font(.caption)
                Image(systemName: "xmark").font(.caption2)
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Color.accentColor.opacity(0.15))
            .foregroundColor(.accentColor)
            .cornerRadius(10)
        }
        .buttonStyle(.plain)
    }

    private func statusTitle(_ s: Int) -> String {
        switch s {
        case 0: return "运行中"
        case 1: return "空闲中"
        case 2: return "已禁用"
        case 3: return "排队中"
        default: return "状态 \(s)"
        }
    }

    private func mergedQueryString() -> String? {
        var filters = activeView?.filters ?? []
        let relation = activeView?.filterRelation ?? "and"
        if !adhocStatuses.isEmpty {
            filters.append(CronViewFilter(property: "status", operation: "In",
                                          value: .array(adhocStatuses.sorted().map { .int($0) })))
        }
        for label in adhocLabels.sorted() {
            filters.append(CronViewFilter(property: "labels", operation: "Reg", value: .string(label)))
        }
        let sorts = activeView?.sorts ?? []
        if filters.isEmpty && sorts.isEmpty { return nil }
        let payload = CronViewQuery(filters: filters, sorts: sorts, filterRelation: relation)
        guard let data = try? JSONEncoder().encode(payload) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func loadCountsCrons() async -> [CronItem] {
        guard let api = appState.api else { return crons }
        return (try? await api.listCrons()) ?? crons
    }

    private func loadSubscriptionsForEditor() async -> [SubscriptionItem] {
        guard let api = appState.api else { return [] }
        return (try? await api.listSubscriptions()) ?? []
    }

    private func saveView(_ payload: CronViewPayload) async -> (Bool, String?) {
        guard let api = appState.api else { return (false, "未连接服务器") }
        do {
            if payload.id != nil { try await api.updateCronView(payload) }
            else { try await api.createCronView(payload) }
            await load(refreshViews: true)
            return (true, nil)
        } catch {
            let message = error.isCancellation ? nil : error.localizedDescription
            if let message { errorText = message }
            return (false, message)
        }
    }

    private func toggleView(_ view: CronView, enabled: Bool) async {
        guard let api = appState.api else {
            if let idx = cronViews.firstIndex(where: { $0.id == view.id }) {
                cronViews[idx].isDisabled = enabled ? 0 : 1
            }
            return
        }

        if let idx = cronViews.firstIndex(where: { $0.id == view.id }) {
            cronViews[idx].isDisabled = enabled ? 0 : 1
        }
        let wasActive = activeViewID == view.id
        do {
            if enabled { try await api.enableCronViews([view.id]) }
            else { try await api.disableCronViews([view.id]) }
            if wasActive && !enabled {
                activeViewID = cronViews.first(where: { $0.isSystem && $0.isEnabled })?.id
                    ?? cronViews.first(where: { $0.isEnabled })?.id
                await load()
            }
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
            if let idx = cronViews.firstIndex(where: { $0.id == view.id }) {
                cronViews[idx].isDisabled = enabled ? 1 : 0
            }
            await load(refreshViews: true)
        }
    }

    private func moveView(from: Int, to: Int) async {
        guard let api = appState.api, cronViews.indices.contains(from) else { return }
        let view = cronViews[from]

        let dest = to > from ? to - 1 : to
        cronViews.move(fromOffsets: IndexSet(integer: from), toOffset: to)
        do {
            try await api.moveCronView(id: view.id, fromIndex: from, toIndex: dest)
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
            await load(refreshViews: true)
        }
    }

    private func deleteView(_ view: CronView) async {
        guard let api = appState.api else { return }
        let wasActive = activeViewID == view.id
        cronViews.removeAll { $0.id == view.id }
        do {
            try await api.deleteCronView(view.id)
            if wasActive {
                activeViewID = cronViews.first(where: { $0.isSystem && $0.isEnabled })?.id
                    ?? cronViews.first(where: { $0.isEnabled })?.id
                await load()
            }
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
            await load(refreshViews: true)
        }
    }

    private func load(refreshViews: Bool = false, animated: Bool = true, resetScroll: Bool = false) async {
        guard let api = appState.api else { return }
        loadGeneration += 1
        let gen = loadGeneration
        loadManualOrder()
        if let pid = appState.currentProfileID, (crons.isEmpty || cronsViewID != activeViewID || cronViews.isEmpty) {
            let pidCopy = pid
            let needCrons = crons.isEmpty || cronsViewID != activeViewID
            let needViews = cronViews.isEmpty
            let vid = activeViewID
            let cronsKey = vid.map { "crons_\($0)" } ?? "crons"
            Task.detached {
                let cachedCrons = needCrons ? await CacheStore.load([CronItem].self, profileID: pidCopy, key: cronsKey) : nil
                let cachedViews = needViews ? await CacheStore.load([CronView].self, profileID: pidCopy, key: "cronViews") : nil
                await MainActor.run {
                    guard gen == loadGeneration else { return }
                    if needCrons, let c = cachedCrons, !c.isEmpty {
                        crons = c
                        cronsViewID = vid
                        filteredItems = makeFilteredItems()
                    }
                    if needViews, cronViews.isEmpty, let v = cachedViews, !v.isEmpty {
                        cronViews = v
                        viewsAvailable = true
                        if activeViewID == nil || !cronViews.contains(where: { $0.id == activeViewID && $0.isEnabled }) {
                            activeViewID = cronViews.first(where: { $0.isSystem && $0.isEnabled })?.id
                                ?? cronViews.first(where: { $0.isEnabled })?.id
                        }
                    }
                }
            }
        }
        isLoading = true
        defer { if gen == loadGeneration { isLoading = false } }
        do {

            if refreshViews || cronViews.isEmpty || viewsProfileID != appState.currentProfileID {
                do {
                    let views = try await api.listCronViews()
                    guard gen == loadGeneration else { return }
                    if viewsProfileID != appState.currentProfileID { activeViewID = nil }
                    viewsProfileID = appState.currentProfileID

                    cronViews = views.sorted { $0.position > $1.position }
                    viewsAvailable = true
                    if let pid = appState.currentProfileID {
                        Task { await CacheStore.save(cronViews, profileID: pid, key: "cronViews") }
                    }
                    if activeViewID == nil || !cronViews.contains(where: { $0.id == activeViewID && $0.isEnabled }) {

                        activeViewID = cronViews.first(where: { $0.isSystem && $0.isEnabled })?.id
                            ?? cronViews.first(where: { $0.isEnabled })?.id
                    }
                } catch {
                    if error.isCancellation { throw error }
                    viewsAvailable = false
                }
            }
            let query = viewsAvailable ? mergedQueryString() : nil
            let result = try await api.listCrons(search: "", queryString: query).dedupedByID
            guard gen == loadGeneration else { return }
            applyCrons(result, animated: animated, query: query, resetScroll: resetScroll)
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
        }
    }

    private func applyCrons(_ result: [CronItem], animated: Bool, query: String?, resetScroll: Bool) {

        if result != crons {
            if animated {
                withAnimation(.easeOut(duration: 0.18)) { crons = result }
            } else {
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) { crons = result }
            }
        }
        filteredItems = makeFilteredItems()
        if resetScroll {

            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) { scrollID = filteredItems.first?.id }
        }
        cronsViewID = activeViewID
        if let pid = appState.currentProfileID, search.isEmpty {
            let vid = activeViewID
            Task { await CacheStore.save(crons, profileID: pid, key: vid.map { "crons_\($0)" } ?? "crons") }
        }
        errorText = nil
    }

    private func deleteCronsLocally(_ ids: [Int]) async {
        guard let api = appState.api else { return }
        let idSet = Set(ids)
        crons.removeAll { idSet.contains($0.id) }
        selection.subtract(idSet)
        if let pid = appState.currentProfileID { Task { await CacheStore.save(crons, profileID: pid, key: "crons") } }
        do {
            try await api.deleteCrons(ids)
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
            await load()
        }
    }

    private func act(ids: [Int], op: (APIClient) async throws -> Void, apply: (inout CronItem) -> Void) async {
        guard let api = appState.api else { return }
        do {
            try await op(api)
            let idSet = Set(ids)
            for i in crons.indices where idSet.contains(crons[i].id) { apply(&crons[i]) }
            if let pid = appState.currentProfileID { Task { await CacheStore.save(crons, profileID: pid, key: "crons") } }
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
        }
    }
}
