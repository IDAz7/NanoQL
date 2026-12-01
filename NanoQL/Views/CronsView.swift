import SwiftUI
import UIKit

struct CronsView: View {
    @EnvironmentObject var appState: AppState
    @State private var crons: [CronItem] = []
    @State private var search = ""
    @State private var errorText: String? = nil
    @State private var isLoading = false
    @State private var showNew = false
    @State private var editing: CronItem? = nil
    @State private var cronViews: [CronView] = []
    @State private var activeViewID: Int? = nil
    @State private var viewsAvailable = false
    @State private var adhocStatuses: Set<Int> = []
    @State private var adhocLabels: Set<String> = []
    @State private var showAdhocSheet = false
    @State private var showViewEditor = false
    @State private var editingView: CronView? = nil
    @State private var showManageViews = false
    @State private var deleteViewTarget: CronView? = nil
    @State private var deleteCronTarget: [Int]? = nil
    @State private var searchTask: Task<Void, Never>? = nil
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
                SearchHeader(text: $search, prompt: "搜索任务名 / 命令 / 标签")

                viewBar
                    .fixedSize(horizontal: false, vertical: true)

                if !adhocStatuses.isEmpty || !adhocLabels.isEmpty {
                    activeFilterChips
                }

                List(selection: $selection) {
                    ForEach(filtered) { cron in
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
                                editing = cron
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
                    .onMove { from, to in moveCrons(from: from, to: to) }
                    .moveDisabled(sortMode != "default")
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .modifier(TopAnchoredScrollPositionModifier(scrollID: $scrollID))
                .refreshable { await load(animated: false, resetScroll: true) }
                .environment(\.editMode, $editMode)
                .animation(.spring(response: 0.3, dampingFraction: 0.85), value: editMode)
            }

            .overlay(alignment: .top) {
                if let errorText {
                    Text(errorText)
                        .font(.footnote)
                        .foregroundColor(.red)
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.top, 54)
                }
            }
            .groupedPage()
            .overlay { popupOverlay }
            .animation(.nanoSpring, value: popupKey)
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
            .onChange(of: search) { _ in
                guard viewsAvailable else { return }
                searchTask?.cancel()
                searchTask = Task {
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    if !Task.isCancelled { await load() }
                }
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(editMode == .active ? "完成" : "编辑") {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            editMode = editMode == .active ? .inactive : .active
                            if editMode == .inactive { selection.removeAll() }
                        }
                    }
                }
                if editMode == .active {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button(selection.count >= filtered.count && !filtered.isEmpty ? "取消全选" : "全选") {
                            if selection.count >= filtered.count && !filtered.isEmpty {
                                selection.removeAll()
                            } else {
                                selection = Set(filtered.map { $0.id })
                            }
                        }
                    }
                } else {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Menu {
                            Picker("排序", selection: $sortMode) {
                                Text("默认").tag("default")
                                Text("启用优先").tag("enabledFirst")
                                Text("按上次运行").tag("lastRun")
                                Text("按名称").tag("name")
                            }
                        } label: {
                            Image(systemName: "arrow.up.arrow.down")
                        }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button {
                            showNew = true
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
            .task { await load(animated: false) }
            .onAppear {
                if let statuses = appState.cronFilterStatuses {
                    adhocStatuses = statuses
                    appState.cronFilterStatuses = nil
                }
            }
            .sheet(item: $editing) { item in
                CronEditView(cron: item) { await load() }
            }
            .sheet(isPresented: $showNew) {
                CronEditView(cron: nil) { await load() }
            }
            .sheet(isPresented: $showViewEditor) {
                CronViewEditorSheet(
                    editingView: editingView,
                    loadCounts: { await loadCountsCrons() },
                    loadSubscriptions: { await loadSubscriptionsForEditor() },
                    onSave: { payload in await saveView(payload) },
                    onClose: { showViewEditor = false }
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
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

    private var filtered: [CronItem] {
        let base: [CronItem]
        if viewsAvailable {

            base = crons
        } else {

            base = crons.filter { c in
                let statusOK = adhocStatuses.isEmpty || adhocStatuses.contains { s in
                    s == 2 ? (c.status == 2 || !c.isEnabled) : (c.status == s && c.isEnabled)
                }
                let labelOK = adhocLabels.isEmpty || adhocLabels.allSatisfy { c.labels.contains($0) }
                let searchOK = search.isEmpty || c.name.localizedCaseInsensitiveContains(search)
                    || c.command.localizedCaseInsensitiveContains(search)
                    || c.schedule.localizedCaseInsensitiveContains(search)
                    || c.labels.contains { $0.localizedCaseInsensitiveContains(search) }
                return statusOK && labelOK && searchOK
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
        var displayed = filtered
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
                hasActiveAdhocFilter: !adhocStatuses.isEmpty || !adhocLabels.isEmpty,
                adhocFilterCount: adhocStatuses.count + adhocLabels.count,
                isPopupOpen: popupKey != 0,
                onSelectView: { _ in
                    closePopups()
                    selection.removeAll()
                    Task { await load() }
                },
                onOpenAdhocFilter: {
                    if showAdhocSheet { closePopups() } else { showAdhocSheet = true }
                },
                onCreateView: {
                    editingView = nil
                    showViewEditor = true
                },
                onEditView: { view in
                    editingView = view
                    showViewEditor = true
                },
                onDeleteView: { view in
                    deleteViewTarget = view
                },
                onManageViews: {
                    showManageViews = true
                }
            )
        } else {

            HStack(spacing: 8) {
                Button {
                    if showAdhocSheet { closePopups() } else { showAdhocSheet = true }
                } label: {
                    Label("筛选", systemImage: "line.3.horizontal.decrease")
                        .font(.subheadline)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                }
                .buttonStyle(.plain)
                .glassCapsule(selected: !adhocStatuses.isEmpty || !adhocLabels.isEmpty)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private var popupKey: Int {
        showAdhocSheet ? 1 : showManageViews ? 2 : 0
    }

    private func closePopups() {
        showAdhocSheet = false
        showManageViews = false
        showViewEditor = false
    }

    @ViewBuilder
    private var popupOverlay: some View {
        if popupKey != 0 {
            ZStack(alignment: .topTrailing) {
                Color.black.opacity(0.25)
                    .ignoresSafeArea()
                    .onTapGesture { closePopups() }
                popupCard
                    .padding(.top, 54)
                    .padding(.horizontal, 12)
                    .transition(.scale(scale: 0.85, anchor: .topTrailing)
                        .combined(with: .opacity))
            }
        }
    }

    @ViewBuilder
    private var popupCard: some View {
        Group {
            if showAdhocSheet {
                CronAdhocFilterSheet(
                    initialStatuses: adhocStatuses,
                    initialLabels: adhocLabels,
                    loadCounts: { await loadCountsCrons() },
                    onApply: { s, l in
                        adhocStatuses = s
                        adhocLabels = l
                        Task { await load() }
                    },
                    onClose: closePopups
                )
            } else if showManageViews {
                ManageCronViewsSheet(
                    views: cronViews,
                    onToggle: { view, enabled in await toggleView(view, enabled: enabled) },
                    onMove: { from, to in await moveView(from: from, to: to) },
                    onEdit: { view in
                        editingView = view
                        showManageViews = false
                        showViewEditor = true
                    },
                    onDelete: { view in await deleteView(view) },
                    onClose: closePopups
                )
            }
        }
        .scrollContentBackground(.hidden)
        .glassCard()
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

    private func saveView(_ payload: CronViewPayload) async {
        guard let api = appState.api else { return }
        do {
            if payload.id != nil { try await api.updateCronView(payload) }
            else { try await api.createCronView(payload) }
            await load(refreshViews: true)
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
        }
    }

    private func toggleView(_ view: CronView, enabled: Bool) async {
        guard let api = appState.api else { return }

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
        if (crons.isEmpty || cronViews.isEmpty), let pid = appState.currentProfileID {
            let pidCopy = pid
            let needCrons = crons.isEmpty
            let needViews = cronViews.isEmpty
            Task.detached {
                let cachedCrons = needCrons ? CacheStore.load([CronItem].self, profileID: pidCopy, key: "crons") : nil
                let cachedViews = needViews ? CacheStore.load([CronView].self, profileID: pidCopy, key: "cronViews") : nil
                await MainActor.run {
                    guard gen == loadGeneration else { return }
                    if needCrons, crons.isEmpty, let c = cachedCrons { crons = c }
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
                        CacheStore.save(cronViews, profileID: pid, key: "cronViews")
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
            let result = try await api.listCrons(search: viewsAvailable ? search : "", queryString: query).dedupedByID
            guard gen == loadGeneration else { return }
            applyCrons(result, animated: animated, query: query, resetScroll: resetScroll)
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
        }
    }

    private func applyCrons(_ result: [CronItem], animated: Bool, query: String?, resetScroll: Bool) {

        if result != crons {
            if animated {
                withAnimation(.nanoSpring) { crons = result }
            } else {
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) { crons = result }
            }
        }
        if resetScroll {

            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) { scrollID = filtered.first?.id }
        }
        if let pid = appState.currentProfileID, query == nil, search.isEmpty {
            CacheStore.save(crons, profileID: pid, key: "crons")
        }
        errorText = nil
    }

    private func deleteCronsLocally(_ ids: [Int]) async {
        guard let api = appState.api else { return }
        let idSet = Set(ids)
        crons.removeAll { idSet.contains($0.id) }
        selection.subtract(idSet)
        if let pid = appState.currentProfileID { CacheStore.save(crons, profileID: pid, key: "crons") }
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
            if let pid = appState.currentProfileID { CacheStore.save(crons, profileID: pid, key: "crons") }
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
        }
    }
}

struct CronTelegramTopBar: View {
    let views: [CronView]
    @Binding var selectedViewID: Int?
    let hasActiveAdhocFilter: Bool
    let adhocFilterCount: Int
    let isPopupOpen: Bool

    var onSelectView: (CronView) -> Void
    var onOpenAdhocFilter: () -> Void
    var onCreateView: () -> Void
    var onEditView: (CronView) -> Void
    var onDeleteView: (CronView) -> Void
    var onManageViews: () -> Void

    @EnvironmentObject var theme: ThemeSettings
    @Namespace private var barNamespace

    private var enabledViews: [CronView] {
        views.filter(\.isEnabled).sorted { $0.position > $1.position }
    }

    var body: some View {
        HStack(spacing: 8) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(enabledViews) { view in
                            viewTabButton(view)
                                .id(view.id)
                        }
                        Button(action: onCreateView) {
                            Image(systemName: "plus")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.primary)
                                .frame(width: 30, height: 30)
                                .background(Capsule().fill(.ultraThinMaterial))
                                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("新建视图")
                    }
                    .padding(4)
                }
                .onChange(of: selectedViewID) { newID in
                    if let newID, !isPopupOpen {
                        withAnimation(.nanoSpring) {
                            proxy.scrollTo(newID, anchor: .center)
                        }
                    }
                }
                .onAppear {
                    if let id = selectedViewID { proxy.scrollTo(id, anchor: .center) }
                }
            }
            .modifier(NanoAdaptiveBarGlassModifier())

            Button(action: onOpenAdhocFilter) {
                HStack(spacing: 5) {
                    Image(systemName: hasActiveAdhocFilter
                          ? "line.3.horizontal.decrease.circle.fill"
                          : "line.3.horizontal.decrease")
                        .font(.system(size: 14, weight: .semibold))
                    if adhocFilterCount > 0 {
                        Text("\(adhocFilterCount)")
                            .font(.caption2.weight(.bold).monospacedDigit())
                    }
                }
                .foregroundColor(hasActiveAdhocFilter ? .white : .primary)
                .padding(.horizontal, hasActiveAdhocFilter ? 11 : 10)
                .frame(height: 38)
                .background {
                    if hasActiveAdhocFilter {
                        Capsule().fill(Color.accentColor)
                    } else {
                        Capsule().fill(.ultraThinMaterial)
                    }
                }
                .overlay(Capsule().strokeBorder(Color.primary.opacity(hasActiveAdhocFilter ? 0 : 0.08), lineWidth: 0.5))
            }
            .buttonStyle(.plain)
            .animation(.nanoSpring, value: hasActiveAdhocFilter)
            .accessibilityLabel("筛选")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func viewTabButton(_ view: CronView) -> some View {
        let isSelected = (selectedViewID == view.id)
        Button {
            withAnimation(.nanoSpring) {
                selectedViewID = view.id
            }
            onSelectView(view)
        } label: {
            Text(view.name)
                .font(.subheadline.weight(isSelected ? .semibold : .medium))

                .foregroundColor(isSelected ? .white : .primary.opacity(0.8))
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .contentShape(Capsule())
                .modifier(NanoAdaptivePillModifier(
                    isSelected: isSelected,
                    id: "view_\(view.id)",
                    namespace: barNamespace
                ))
        }
        .buttonStyle(.plain)
        .contextMenu {
            if !view.isSystem {
                Button {
                    onEditView(view)
                } label: {
                    Label("编辑视图", systemImage: "slider.horizontal.3")
                }
                Button(role: .destructive) {
                    onDeleteView(view)
                } label: {
                    Label("删除视图", systemImage: "trash")
                }
            }
            Button {
                onManageViews()
            } label: {
                Label("管理全部视图", systemImage: "folder.badge.gearshape")
            }
        }
    }
}

struct CronAdhocFilterSheet: View {
    var initialStatuses: Set<Int>
    var initialLabels: Set<String>
    var loadCounts: () async -> [CronItem]
    var onApply: (Set<Int>, Set<String>) -> Void
    var onClose: () -> Void = {}

    @State private var statuses: Set<Int> = []
    @State private var labels: Set<String> = []
    @State private var all: [CronItem] = []

    private var allLabels: [String] {
        var seen = Set<String>()
        for c in all { for l in c.labels { seen.insert(l) } }
        return seen.sorted()
    }

    private var hasActive: Bool { !statuses.isEmpty || !labels.isEmpty }

    private var cardHeight: CGFloat {
        var h: CGFloat = 6 + 4 * 48 + 6
        if !allLabels.isEmpty { h += 9 + CGFloat(allLabels.count) * 48 }
        if hasActive { h += 9 + 48 }
        return min(h, 520)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach([0, 1, 2, 3], id: \.self) { s in
                    checkRow(title(s), icon: icon(s), checked: statuses.contains(s)) {
                        if statuses.contains(s) { statuses.remove(s) } else { statuses.insert(s) }
                        onApply(statuses, labels)
                    }
                }
                if !allLabels.isEmpty {
                    Divider().padding(.horizontal, 20).padding(.vertical, 4)
                    ForEach(allLabels, id: \.self) { name in
                        checkRow(name, icon: "tag", checked: labels.contains(name)) {
                            if labels.contains(name) { labels.remove(name) } else { labels.insert(name) }
                            onApply(statuses, labels)
                        }
                    }
                }
                if hasActive {
                    Divider().padding(.horizontal, 20).padding(.vertical, 4)
                    Button {
                        statuses = []
                        labels = []
                        onApply(statuses, labels)
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "xmark.circle")
                                .font(.system(size: 20)).frame(width: 26)
                            Text("清除筛选")
                            Spacer()
                        }
                        .foregroundColor(.primary)
                        .padding(.horizontal, 20)
                        .frame(height: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 6)
        }
        .frame(width: 280, height: cardHeight)
        .animation(.nanoSpring, value: allLabels.count)
        .animation(.nanoSpring, value: hasActive)
        .onAppear {
            statuses = initialStatuses
            labels = initialLabels
        }
        .task { all = await loadCounts() }
    }

    private func checkRow(_ title: String, icon: String, checked: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 20)).frame(width: 26)
                Text(title).foregroundColor(.primary)
                Spacer()
                if checked {
                    Image(systemName: "checkmark").foregroundColor(.accentColor)
                }
            }
            .padding(.horizontal, 20)
            .frame(height: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func title(_ s: Int) -> String {
        switch s {
        case 0: return "运行中"
        case 1: return "空闲中"
        case 2: return "已禁用"
        case 3: return "排队中"
        default: return "状态 \(s)"
        }
    }

    private func icon(_ s: Int) -> String {
        switch s {
        case 0: return "play.circle"
        case 1: return "pause.circle"
        case 2: return "slash.circle"
        case 3: return "clock"
        default: return "circle"
        }
    }
}

struct ViewRuleDraft: Identifiable, Hashable {
    var id = UUID()
    var property: String = "command"
    var operation: String = "Reg"
    var text: String = ""
    var selected: [String] = []
}

struct ViewSortDraft: Identifiable, Hashable {
    var id = UUID()
    var property: String = "command"
    var type: String = "ASC"
}

struct CronViewEditorSheet: View {
    var editingView: CronView?
    var loadCounts: () async -> [CronItem]
    var loadSubscriptions: () async -> [SubscriptionItem]
    var onSave: (CronViewPayload) async -> Void
    var onClose: () -> Void = {}

    @State private var name = ""
    @State private var rules: [ViewRuleDraft] = [ViewRuleDraft()]
    @State private var sorts: [ViewSortDraft] = []
    @State private var relation = "and"
    @State private var allLabels: [String] = []
    @State private var subscriptions: [SubscriptionItem] = []
    @State private var saving = false
    @State private var pickingRuleID: UUID? = nil

    private let properties: [(value: String, title: String)] = [
        ("command", "命令"), ("name", "名称"), ("schedule", "定时规则"),
        ("status", "状态"), ("labels", "标签"), ("sub_id", "订阅"),
    ]
    private let operations: [(value: String, title: String)] = [
        ("Reg", "包含"), ("NotReg", "不包含"), ("In", "属于"), ("Nin", "不属于"),
    ]
    private let statusOptions: [(value: String, title: String)] = [
        ("0", "运行中"), ("1", "空闲中"), ("2", "已禁用"), ("3", "排队中"),
    ]

    init(editingView: CronView?,
         loadCounts: @escaping () async -> [CronItem],
         loadSubscriptions: @escaping () async -> [SubscriptionItem],
         onSave: @escaping (CronViewPayload) async -> Void,
         onClose: @escaping () -> Void = {}) {
        self.editingView = editingView
        self.loadCounts = loadCounts
        self.loadSubscriptions = loadSubscriptions
        self.onSave = onSave
        self.onClose = onClose
        if let v = editingView {
            _name = State(initialValue: v.name)
            _relation = State(initialValue: v.filterRelation)
            var drafts = v.filters.map { f in
                var d = ViewRuleDraft()
                d.property = f.property
                d.operation = f.operation
                if ["In", "Nin"].contains(f.operation) {
                    d.selected = f.value.stringArray
                } else {
                    d.text = f.value.stringValue
                }
                return d
            }
            if drafts.isEmpty { drafts = [ViewRuleDraft()] }
            _rules = State(initialValue: drafts)
            _sorts = State(initialValue: v.sorts.map { ViewSortDraft(property: $0.property, type: $0.type) })
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    sectionLabel("视图名称")
                    TextField("请输入视图名称", text: $name)
                        .padding(.horizontal, 12)
                        .frame(height: 44)
                        .background(Color.nanoInset, in: RoundedRectangle(cornerRadius: 10))
                        .padding(.horizontal, 16)
                    sectionLabel("筛选条件")
                    ForEach($rules) { $rule in
                        if $rule.wrappedValue.id != rules.first?.id {
                            Divider().padding(.horizontal, 16).padding(.vertical, 4)
                        }
                        ruleEditor($rule)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 6)
                    }
                    addRow("新增筛选条件") { rules.append(ViewRuleDraft()) }
                    if rules.count > 1 {
                        Picker("条件关系", selection: $relation) {
                            Text("且").tag("and")
                            Text("或").tag("or")
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }
                    sectionLabel("排序方式")
                    ForEach($sorts) { $sort in
                        HStack {
                            Picker("字段", selection: $sort.property) {
                                ForEach(properties, id: \.value) { p in
                                    Text(p.title).tag(p.value)
                                }
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 40)
                            .background(Color.nanoInset, in: RoundedRectangle(cornerRadius: 10))
                            Picker("方向", selection: $sort.type) {
                                Text("顺序").tag("ASC")
                                Text("倒序").tag("DESC")
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 40)
                            .background(Color.nanoInset, in: RoundedRectangle(cornerRadius: 10))
                            Button(role: .destructive) {
                                sorts.removeAll { $0.id == sort.id }
                            } label: {
                                Image(systemName: "trash").font(.system(size: 16))
                            }
                            .frame(width: 40, height: 40)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                    }
                    addRow("新增排序方式") { sorts.append(ViewSortDraft()) }
                }
                .padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.interactively)
                if let rid = pickingRuleID, let idx = rules.firstIndex(where: { $0.id == rid }) {
                    Color.black.opacity(0.25)
                        .onTapGesture { pickingRuleID = nil }
                    checklistCard(rule: $rules[idx])
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
            .animation(.nanoSpring, value: pickingRuleID)
            .navigationTitle(editingView == nil ? "创建视图" : "编辑视图")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { onClose() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") { Task { await save() } }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || saving)
                }
            }
            .task {
            let crons = await loadCounts()
            var seen = Set<String>()
            for c in crons { for l in c.labels { seen.insert(l) } }
            allLabels = seen.sorted()
            subscriptions = await loadSubscriptions()
            }
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.footnote.weight(.medium)).foregroundColor(Color.primary.opacity(0.55))
            .padding(.horizontal, 16)
            .padding(.top, 14).padding(.bottom, 6)
    }

    private func addRow(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: "plus").font(.system(size: 20)).frame(width: 26)
                Text(title)
                Spacer()
            }
            .foregroundColor(.accentColor)
            .padding(.horizontal, 20)
            .frame(height: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func ruleEditor(_ rule: Binding<ViewRuleDraft>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("属性", selection: rule.property) {
                    ForEach(properties, id: \.value) { p in
                        Text(p.title).tag(p.value)
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 40)
                .background(Color.nanoInset, in: RoundedRectangle(cornerRadius: 10))
                .onChange(of: rule.wrappedValue.property) { _ in

                    if ["status", "sub_id"].contains(rule.wrappedValue.property),
                       !["In", "Nin"].contains(rule.wrappedValue.operation) {
                        rule.wrappedValue.operation = "In"
                    }
                    rule.wrappedValue.selected = []
                    rule.wrappedValue.text = ""
                }
                Picker("操作符", selection: rule.operation) {
                    ForEach(operations.filter { op in
                        ["status", "sub_id"].contains(rule.wrappedValue.property)
                            ? ["In", "Nin"].contains(op.value) : true
                    }, id: \.value) { op in
                        Text(op.title).tag(op.value)
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 40)
                .background(Color.nanoInset, in: RoundedRectangle(cornerRadius: 10))
                Button(role: .destructive) {
                    rules.removeAll { $0.id == rule.wrappedValue.id }
                } label: {
                    Image(systemName: "trash").font(.system(size: 16))
                }
                .frame(width: 40, height: 40)
            }
            valueControl(rule)
        }
        .padding(.vertical, 4)
    }

    private func options(for property: String) -> [(value: String, title: String)] {
        switch property {
        case "status": return statusOptions
        case "sub_id": return subscriptions.map { (value: String($0.id), title: $0.name.isEmpty ? "订阅 \($0.id)" : $0.name) }
        case "labels": return allLabels.map { (value: $0, title: $0) }
        default: return []
        }
    }

    private func selectedSummary(_ rule: Binding<ViewRuleDraft>) -> String {
        let opts = options(for: rule.wrappedValue.property)
        let titles = rule.wrappedValue.selected.map { v in opts.first { $0.value == v }?.title ?? v }
        return titles.isEmpty ? "请选择" : titles.joined(separator: "、")
    }

    @ViewBuilder
    private func valueControl(_ rule: Binding<ViewRuleDraft>) -> some View {
        if ["In", "Nin"].contains(rule.wrappedValue.operation) {
            if options(for: rule.wrappedValue.property).isEmpty && !["status", "sub_id", "labels"].contains(rule.wrappedValue.property) {
                TextField("逗号分隔输入", text: Binding(
                    get: { rule.wrappedValue.selected.joined(separator: ",") },
                    set: { rule.wrappedValue.selected = $0.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
                ))
                .padding(.horizontal, 10)
                .frame(height: 40)
                .background(Color.nanoInset, in: RoundedRectangle(cornerRadius: 10))
            } else {
                Button { pickingRuleID = rule.wrappedValue.id } label: {
                    HStack {
                        Text(selectedSummary(rule))
                            .foregroundColor(rule.wrappedValue.selected.isEmpty ? .secondary : .primary)
                            .lineLimit(1)
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 40)
                    .background(Color.nanoInset, in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }
        } else {
            TextField("请输入内容", text: rule.text)
                .padding(.horizontal, 10)
                .frame(height: 40)
                .background(Color.nanoInset, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func checklistCard(rule: Binding<ViewRuleDraft>) -> some View {
        let opts = options(for: rule.wrappedValue.property)
        return VStack(spacing: 0) {
            ZStack {
                Text("选择").font(.headline)
                HStack {
                    Spacer()
                    Button("完成") { pickingRuleID = nil }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Divider()
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(opts, id: \.value) { opt in
                        Button {
                            if rule.wrappedValue.selected.contains(opt.value) {
                                rule.wrappedValue.selected.removeAll { $0 == opt.value }
                            } else {
                                rule.wrappedValue.selected.append(opt.value)
                            }
                        } label: {
                            HStack {
                                Text(opt.title).foregroundColor(.primary)
                                Spacer()
                                if rule.wrappedValue.selected.contains(opt.value) {
                                    Image(systemName: "checkmark").foregroundColor(.accentColor)
                                }
                            }
                            .padding(.horizontal, 20)
                            .frame(height: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 6)
            }
        }
        .frame(width: 280, height: min(CGFloat(opts.count) * 48 + 58, 400))
        .glassCard(radius: 20)
    }

    private func save() async {
        saving = true
        defer { saving = false }
        let filters: [CronViewFilter] = rules.compactMap { d in
            if ["In", "Nin"].contains(d.operation) {
                if d.selected.isEmpty { return nil }
                let value: JSONValue
                if ["status", "sub_id"].contains(d.property) {
                    value = .array(d.selected.compactMap { Int($0).map { .int($0) } })
                } else {
                    value = .array(d.selected.map { .string($0) })
                }
                return CronViewFilter(property: d.property, operation: d.operation, value: value)
            }
            let text = d.text.trimmingCharacters(in: .whitespaces)
            if text.isEmpty { return nil }
            return CronViewFilter(property: d.property, operation: d.operation, value: .string(text))
        }
        let payload = CronViewPayload(
            name: name.trimmingCharacters(in: .whitespaces),
            filters: filters,
            sorts: sorts.map { CronViewSort(property: $0.property, type: $0.type) },
            filterRelation: relation,
            id: editingView?.id
        )
        await onSave(payload)
        onClose()
    }
}

struct ManageCronViewsSheet: View {
    var views: [CronView]
    var onToggle: (CronView, Bool) async -> Void
    var onMove: (Int, Int) async -> Void
    var onEdit: (CronView) -> Void
    var onDelete: (CronView) async -> Void
    var onClose: () -> Void = {}

    @State private var deleteTarget: CronView? = nil
    @State private var localViews: [CronView] = []
    @State private var editMode: EditMode = .inactive

    private var enabledCount: Int { localViews.filter { $0.isEnabled }.count }

    private var cardHeight: CGFloat {
        min(CGFloat(max(localViews.count, 1)) * 52 + 57, 520)
    }

    var body: some View {
        VStack(spacing: 0) {
            List {
                ForEach($localViews) { $view in
                    HStack(spacing: 14) {
                        Image(systemName: view.isSystem ? "square.grid.2x2" : "folder")
                            .font(.system(size: 20)).frame(width: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(view.name)
                            Text(view.isSystem ? "系统" : "个人")
                                .font(.caption).foregroundColor(Color.primary.opacity(0.55))
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { view.isEnabled },
                            set: { newValue in

                                view.isDisabled = newValue ? 0 : 1
                                let snapshot = view
                                Task { await onToggle(snapshot, newValue) }
                            }
                        ))
                        .labelsHidden()
                        .disabled(view.isEnabled && enabledCount <= 1)
                    }
                    .contentShape(Rectangle())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 9, leading: 20, bottom: 9, trailing: 20))
                    .onTapGesture {
                        if !view.isSystem { onEdit(view) }
                    }
                    .contextMenu {
                        if !view.isSystem {
                            Button { onEdit(view) } label: {
                                Label("编辑", systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                if !(view.isEnabled && enabledCount <= 1) { deleteTarget = view }
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }
                .onMove { from, to in
                    localViews.move(fromOffsets: from, toOffset: to)
                    if let f = from.first {
                        Task { await onMove(f, to) }
                    }
                }
                .onDelete { offsets in
                    for i in offsets {
                        let v = localViews[i]
                        if !v.isSystem && !(v.isEnabled && enabledCount <= 1) {
                            deleteTarget = v
                        }
                    }
                }
            }
            .environment(\.editMode, $editMode)
            Divider().padding(.horizontal, 20)
            Button {
                withAnimation {
                    editMode = editMode == .active ? .inactive : .active
                }
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 20)).frame(width: 26)
                    Text(editMode == .active ? "完成排序" : "重新排序")
                    Spacer()
                }
                .foregroundColor(.primary)
                .padding(.horizontal, 20)
                .frame(height: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .frame(width: 300, height: cardHeight)
        .onAppear { localViews = views }
        .onChange(of: views) { new in
            if new.map(\.id) != localViews.map(\.id) { localViews = new }
        }
        .alert("确认删除", isPresented: Binding(
            get: { deleteTarget != nil },
            set: { if !$0 { deleteTarget = nil } }
        )) {
            Button("取消", role: .cancel) { deleteTarget = nil }
            Button("删除", role: .destructive) {
                if let v = deleteTarget {
                    deleteTarget = nil
                    localViews.removeAll { $0.id == v.id }
                    Task { await onDelete(v) }
                }
            }
        } message: {
            Text("确认删除视图 \(deleteTarget?.name ?? "") 吗")
        }
    }
}

struct CronRow: View {
    var cron: CronItem
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                if cron.isPinned == 1 {
                    Image(systemName: "pin.fill").font(.caption).foregroundColor(.orange)
                }
                Text(cron.name.isEmpty ? cron.command : cron.name)
                    .font(.callout.weight(.semibold))
                    .foregroundColor(cron.isEnabled ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Text(cron.statusText)
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(statusColor.opacity(0.15))
                    .foregroundColor(statusColor)
                    .clipShape(Capsule())
                    .fixedSize()
                    .layoutPriority(1)
            }
            Text(cron.command)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            timingInfo
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var timingInfo: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                Label(cron.schedule, systemImage: "clock")
                    .font(.caption).foregroundColor(.secondary).lineLimit(1)
                if let t = cron.lastStartTime {
                    Text("上次：\(formatDateTime(t))")
                        .font(.caption).foregroundColor(.secondary).lineLimit(1)
                }
                if let d = cron.lastDuration {
                    Text("耗时：\(formatDuration(d))")
                        .font(.caption).foregroundColor(.secondary).lineLimit(1)
                }
            }
            VStack(alignment: .leading, spacing: 5) {
                Label(cron.schedule, systemImage: "clock")
                    .font(.caption).foregroundColor(.secondary).lineLimit(1)
                HStack(spacing: 8) {
                    if let t = cron.lastStartTime {
                        Text("上次：\(formatDateTime(t))")
                            .font(.caption).foregroundColor(.secondary).lineLimit(1)
                    }
                    if let d = cron.lastDuration {
                        Text("耗时：\(formatDuration(d))")
                            .font(.caption).foregroundColor(.secondary).lineLimit(1)
                    }
                }
            }
        }
    }
    private var statusColor: Color {
        switch cron.status {
        case 0: return .green
        case 2: return .red
        case 3: return .orange
        default: return cron.isDisabled == 1 ? .red : .gray
        }
    }
}

struct CronDetailView: View {
    @EnvironmentObject var appState: AppState
    @State var cron: CronItem
    var onChanged: () async -> Void = {}
    @State private var errorText: String? = nil
    @State private var isWorking = false
    @State private var showNoScript = false
    @State private var shareURL: ShareURL? = nil

    private var scriptNode: ScriptNode? {
        Self.scriptNode(fromCommand: cron.command)
    }

    static func scriptNode(fromCommand command: String) -> ScriptNode? {
        let extensions = ["js", "mjs", "cjs", "ts", "py", "sh", "pl", "rb", "php", "lua"]
        let runners: Set<String> = ["task", "node", "nodejs", "python", "python3", "bash", "sh", "zsh",
                                    "ts-node", "deno", "bun", "perl", "ruby", "php", "lua", "cd", "&&", ";", "||"]
        let tokens = command.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" })
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"'")) }
        for token in tokens {
            let lower = token.lowercased()
            if runners.contains(lower) || lower.hasPrefix("-") || lower.contains("=") && !lower.contains("/") { continue }
            guard let ext = lower.split(separator: ".").last.map(String.init), extensions.contains(ext) else { continue }
            var path = token
            for prefix in ["/ql/data/scripts/", "/ql/scripts/", "data/scripts/", "scripts/", "./"] {
                if path.hasPrefix(prefix) { path = String(path.dropFirst(prefix.count)); break }
            }
            if path.hasPrefix("/") { path = String(path.dropFirst()) }
            let parts = path.split(separator: "/").map(String.init)
            guard let filename = parts.last, !filename.isEmpty else { continue }
            let parent = parts.dropLast().joined(separator: "/")
            return ScriptNode(title: filename, key: filename, type: "file", parent: parent, children: nil)
        }
        return nil
    }

    init(cron: CronItem, onChanged: @escaping () async -> Void = {}) {
        _cron = State(initialValue: cron)
        self.onChanged = onChanged
    }

    var body: some View {
        List {
            Section("任务") {
                LabeledContent("名称", value: cron.name)
                LabeledContent("命令", value: cron.command)
                LabeledContent("定时规则", value: cron.schedule)
                if !cron.extraSchedules.isEmpty {
                    LabeledContent("附加规则", value: cron.extraSchedules.map(\.schedule).joined(separator: ", "))
                }
                LabeledContent("状态", value: cron.statusText)
                if !cron.labels.isEmpty {
                    LabeledContent("标签", value: cron.labels.joined(separator: ", "))
                }
                if !cron.taskBefore.isEmpty { LabeledContent("前置任务", value: cron.taskBefore) }
                if !cron.taskAfter.isEmpty { LabeledContent("后置任务", value: cron.taskAfter) }
                if let t = cron.lastStartTime { LabeledContent("上次运行", value: formatDateTime(t)) }
                if let d = cron.lastDuration { LabeledContent("上次耗时", value: formatDuration(d)) }
                if let node = scriptNode {
                    NavigationLink {
                        ScriptEditorView(node: node)
                    } label: {
                        Text(node.title)
                    }
                    .swipeActions(edge: .trailing) {
                        Button {
                            Task {
                                guard let api = appState.api else { return }
                                if let text = try? await api.scriptContent(filename: node.filename, path: node.path) {
                                    let url = FileManager.default.temporaryDirectory.appendingPathComponent(node.filename.isEmpty ? "脚本" : node.filename)
                                    try? text.write(to: url, atomically: true, encoding: .utf8)
                                    shareURL = ShareURL(url: url)
                                }
                            }
                        } label: {
                            Label("分享", systemImage: "square.and.arrow.up")
                        }
                        .tint(.blue)
                    }
                } else {
                    Button {
                        showNoScript = true
                    } label: {
                        Text("编辑脚本")
                    }
                }
                NavigationLink {
                    LogView(title: "最新日志", chunkLoader: { offset, cursor, prev in
                        guard let api = appState.api else { throw APIError.notLoggedIn }
                        return try await api.cronLogChunk(cron.id, offset: offset, cursor: cursor, previousPath: prev)
                    }, stillRunning: {
                        guard let api = appState.api else { return false }
                        let detail = try? await api.cronDetail(cron.id)
                        return detail?.isRunning ?? cron.isRunning
                    })
                } label: {
                    Text("最新日志")
                }
                .swipeActions(edge: .trailing) {
                    Button {
                        Task {
                            guard let api = appState.api else { return }
                            if let text = try? await api.cronLog(cron.id) {
                                let url = FileManager.default.temporaryDirectory.appendingPathComponent("日志.log")
                                try? text.write(to: url, atomically: true, encoding: .utf8)
                                shareURL = ShareURL(url: url)
                            }
                        }
                    } label: {
                        Label("分享", systemImage: "square.and.arrow.up")
                    }
                    .tint(.blue)
                }
                NavigationLink {
                    CronLogFilesView(cronID: cron.id)
                } label: {
                    Text("历史日志")
                }
            }
            Section("操作") {
                if cron.isRunning {
                    Button("停止", role: .destructive) { Task { await act({ try await $0.stopCrons([cron.id]) }, apply: { cron.status = 1 }) } }
                } else {
                    Button("立即运行") { Task { await act({ try await $0.runCrons([cron.id]) }, apply: { cron.status = 0 }) } }
                }
                if cron.isEnabled {
                    Button("禁用") { Task { await act({ try await $0.disableCrons([cron.id]) }, apply: { cron.status = 2; cron.isDisabled = 1 }) } }
                } else {
                    Button("启用") { Task { await act({ try await $0.enableCrons([cron.id]) }, apply: { cron.status = 1; cron.isDisabled = 0 }) } }
                }
                if cron.isPinned == 1 {
                    Button("取消置顶") { Task { await act({ try await $0.unpinCrons([cron.id]) }, apply: { cron.isPinned = 0 }) } }
                } else {
                    Button("置顶") { Task { await act({ try await $0.pinCrons([cron.id]) }, apply: { cron.isPinned = 1 }) } }
                }
            }
            if let errorText {
                Section { Text(errorText).foregroundColor(.red) }
            }
        }
        .navigationTitle(cron.name.isEmpty ? "任务详情" : cron.name)
        .disabled(isWorking)
        .alert("未识别到脚本", isPresented: $showNoScript) {
            Button("好", role: .cancel) {}
        } message: {
            Text("命令里没有识别到脚本文件（.js / .py / .sh 等），请到脚本管理里打开编辑。")
        }
        .sheet(item: $shareURL) { wrapper in
            ShareSheet(items: [wrapper.url])
        }
    }

    private func act(_ op: (APIClient) async throws -> Void, apply: () -> Void) async {
        guard let api = appState.api else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await op(api)
            apply()
            errorText = nil
            await onChanged()
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
        }
    }
}

struct CronEditView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) var dismiss
    var cron: CronItem?
    var initialCommand: String = ""
    var onSaved: () async -> Void

    @State private var name = ""
    @State private var command = ""
    @State private var schedule = ""
    @State private var labelsText = ""
    @State private var taskBefore = ""
    @State private var taskAfter = ""
    @State private var extraSchedulesText = ""
    @State private var errorText: String? = nil
    @State private var isSaving = false
    @State private var showScriptPicker = false

    var body: some View {
        NavigationStack {
            Form {
                Section("基本") {
                    TextField("名称", text: $name)
                    HStack {
                        TextField("命令，如 task sign.js", text: $command)
                            .autocapitalization(.none).disableAutocorrection(true)
                        Button {
                            showScriptPicker = true
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .foregroundColor(.accentColor)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("选择脚本")
                    }
                    TextField("定时规则，如 0 8 * * *", text: $schedule)
                        .autocapitalization(.none).disableAutocorrection(true)
                }
                Section("高级") {
                    TextField("标签（逗号分隔）", text: $labelsText)
                    TextField("附加定时规则（每行一条）", text: $extraSchedulesText, axis: .vertical)
                        .autocapitalization(.none).disableAutocorrection(true)
                    TextField("前置任务命令", text: $taskBefore)
                        .autocapitalization(.none).disableAutocorrection(true)
                    TextField("后置任务命令", text: $taskAfter)
                        .autocapitalization(.none).disableAutocorrection(true)
                }
                if let errorText {
                    Section { Text(errorText).foregroundColor(.red) }
                }
            }
            .navigationTitle(cron == nil ? "新建任务" : "编辑任务")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") { Task { await save() } }.disabled(isSaving)
                }
            }
            .sheet(isPresented: $showScriptPicker) {
                ScriptPickerView { path in
                    command = "task \(path)"
                }
            }
            .onAppear {
                if let c = cron {
                    name = c.name
                    command = c.command
                    schedule = c.schedule
                    labelsText = c.labels.joined(separator: ",")
                    taskBefore = c.taskBefore
                    taskAfter = c.taskAfter
                    extraSchedulesText = c.extraSchedules.map(\.schedule).joined(separator: "\n")
                } else if !initialCommand.isEmpty && command.isEmpty {
                    command = initialCommand
                }
            }
        }
    }

    private func save() async {
        guard let api = appState.api else { return }
        isSaving = true
        defer { isSaving = false }
        let labels = labelsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let extras = extraSchedulesText.split(separator: "\n").map { ExtraSchedule(schedule: $0.trimmingCharacters(in: .whitespaces)) }.filter { !$0.schedule.isEmpty }
        let payload = CronPayload(id: cron?.id, name: name, command: command, schedule: schedule,
                                  labels: labels, extraSchedules: extras,
                                  taskBefore: taskBefore, taskAfter: taskAfter)
        do {
            if cron == nil { _ = try await api.createCron(payload) }
            else { _ = try await api.updateCron(payload) }
            await onSaved()
            dismiss()
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
        }
    }
}

struct CronLogFilesView: View {
    @EnvironmentObject var appState: AppState
    let cronID: Int
    @State private var files: [CronLogFile] = []
    @State private var isLoading = false
    @State private var shareURL: ShareURL? = nil

    var body: some View {
        List {
            if files.isEmpty && !isLoading {
                Text("暂无历史日志").foregroundColor(.secondary)
            }
            ForEach(files) { f in
                NavigationLink {
                    LogView(title: f.filename, chunkLoader: { offset, cursor, prev in
                        guard let api = appState.api else { throw APIError.notLoggedIn }
                        return try await api.cronLogChunk(cronID, offset: offset, cursor: cursor, previousPath: f.id)
                    })
                } label: {
                    Text(f.filename)
                        .font(.system(.caption, design: .monospaced))
                }
                .swipeActions(edge: .trailing) {
                    Button {
                        Task {
                            guard let api = appState.api else { return }
                            if let chunk = try? await api.cronLogChunk(cronID, offset: nil, cursor: nil, previousPath: f.id) {
                                let url = FileManager.default.temporaryDirectory.appendingPathComponent(f.filename)
                                try? chunk.content.write(to: url, atomically: true, encoding: .utf8)
                                shareURL = ShareURL(url: url)
                            }
                        }
                    } label: {
                        Label("分享", systemImage: "square.and.arrow.up")
                    }
                    .tint(.blue)
                }
            }
        }
        .navigationTitle("历史日志")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .overlay { if isLoading && files.isEmpty { ProgressView() } }
        .sheet(item: $shareURL) { wrapper in
            ShareSheet(items: [wrapper.url])
        }
    }

    private func load() async {
        guard let api = appState.api else { return }
        isLoading = true
        defer { isLoading = false }
        if let v = try? await api.cronLogFiles(cronID) {
            files = v.sorted { $0.filename > $1.filename }
        }
    }
}

struct ShareURL: Identifiable {
    let id = UUID()
    let url: URL
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct ScriptPickerView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) var dismiss
    var onSelect: (String) -> Void
    @State private var files: [ScriptNode] = []
    @State private var filter = ""
    @State private var isLoading = false

    var body: some View {
        NavigationStack {
            List {
                if filter.isEmpty {
                    ForEach(files) { node in
                        ScriptPickerRow(node: node, onSelect: { key in
                            onSelect(key)
                            dismiss()
                        })
                    }
                } else {
                    ForEach(searchResults) { node in
                        ScriptPickerRow(node: node, onSelect: { key in
                            onSelect(key)
                            dismiss()
                        })
                    }
                }
            }
            .navigationTitle("选择脚本")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $filter, prompt: "搜索脚本")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("取消") { dismiss() } }
            }
            .task { await load() }
            .overlay { if isLoading && files.isEmpty { ProgressView() } }
        }
    }

    private func load() async {
        guard let api = appState.api else { return }
        isLoading = true
        defer { isLoading = false }
        if let nodes = try? await api.listScripts() {
            files = nodes
        }
    }

    private func isScriptFile(_ node: ScriptNode) -> Bool {
        let lower = node.key.lowercased()
        let isScript = [".js", ".py", ".sh", ".ts", ".mjs", ".cjs"].contains { lower.hasSuffix($0) }
        let isBackup = lower.contains(".bak")
        let isHidden = node.key.hasPrefix(".")
        return isScript && !isBackup && !isHidden
    }

    private var searchResults: [ScriptNode] {
        var result: [ScriptNode] = []
        func walk(_ nodes: [ScriptNode]) {
            for node in nodes {
                if node.isDirectory {
                    walk(node.children ?? [])
                } else if isScriptFile(node),
                          node.title.localizedCaseInsensitiveContains(filter) || node.key.localizedCaseInsensitiveContains(filter) {
                    result.append(node)
                }
            }
        }
        walk(files)
        return result
    }

}

struct ScriptPickerRow: View {
    let node: ScriptNode
    var onSelect: (String) -> Void

    var body: some View {
        if node.isDirectory {
            let children = node.children?.filter { $0.isDirectory || Self.isScriptFile($0) } ?? []
            if !children.isEmpty {
                DisclosureGroup {
                    ForEach(children) { child in
                        ScriptPickerRow(node: child, onSelect: onSelect)
                    }
                } label: {
                    Label(node.title, systemImage: "folder")
                }
            }
        } else if Self.isScriptFile(node) {
            Button {
                onSelect(node.key)
            } label: {
                Label(node.title, systemImage: "doc.text")
            }
        }
    }

    static func isScriptFile(_ node: ScriptNode) -> Bool {
        let lower = node.key.lowercased()
        let isScript = [".js", ".py", ".sh", ".ts", ".mjs", ".cjs"].contains { lower.hasSuffix($0) }
        let isBackup = lower.contains(".bak")
        let isHidden = node.key.hasPrefix(".")
        return isScript && !isBackup && !isHidden
    }
}
