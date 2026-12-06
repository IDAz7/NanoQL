import SwiftUI

struct CronTelegramTopBar: View {
    let views: [CronView]
    @Binding var selectedViewID: Int?
    var onSelectView: (CronView) -> Void
    private var enabledViews: [CronView] {
        views.filter(\.isEnabled).sorted { $0.position > $1.position }
    }

    var body: some View {
        UIKitCapsuleBar(
            views: enabledViews,
            selectedViewID: $selectedViewID,
            onSelect: onSelectView
        )
        .frame(maxWidth: .infinity)
        .frame(height: 43)
        .modifier(NanoAdaptiveBarGlassModifier())
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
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
    var onSave: (CronViewPayload) async -> (Bool, String?)
    var onClose: () -> Void = {}

    @State private var name = ""
    @State private var nameFocused = false
    @State private var rules: [ViewRuleDraft] = [ViewRuleDraft()]
    @State private var sorts: [ViewSortDraft] = []
    @State private var relation = "and"
    @State private var allLabels: [String] = []
    @State private var subscriptions: [SubscriptionItem] = []
    @State private var saving = false
    @State private var saveError: String? = nil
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
         onSave: @escaping (CronViewPayload) async -> (Bool, String?),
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
                    UIKitTextField(text: $name, isFocused: $nameFocused, placeholder: "请输入视图名称")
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
            .errorToast(saveError)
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
        saveError = nil
        let (saved, error) = await onSave(payload)
        if saved { onClose() }
        else { saveError = error }
    }
}


struct ManageCronViewsSheet: View {
    var views: [CronView]
    var onToggle: (CronView, Bool) async -> Void
    var onMove: (Int, Int) async -> Void
    var onEdit: (CronView) -> Void
    var onDelete: (CronView) async -> Void
    @Binding var editMode: EditMode
    var onClose: () -> Void = {}

    @State private var deleteTarget: CronView? = nil
    @State private var localViews: [CronView] = []

    private var enabledCount: Int { localViews.filter { $0.isEnabled }.count }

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
                    }
                    .contentShape(Rectangle())
                    .cardRowCompact(disabled: !view.isEnabled)
                    .moveDisabled(view.isSystem)
                    .deleteDisabled(view.isSystem || (view.isEnabled && enabledCount <= 1))
                    .swipeActions(edge: .trailing) {
                        if !view.isSystem {
                            Button(role: .destructive) {
                                if !(view.isEnabled && enabledCount <= 1) { deleteTarget = view }
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                            .tint(.red)
                        }
                        Button {
                            guard !view.isEnabled || enabledCount > 1 else { return }
                            let enabled = !view.isEnabled
                            view.isDisabled = enabled ? 0 : 1
                            let snapshot = view
                            Task { await onToggle(snapshot, enabled) }
                        } label: {
                            Label(view.isEnabled ? "停用" : "启用", systemImage: view.isEnabled ? "pause.circle" : "checkmark.circle")
                        }
                        .tint(view.isEnabled ? .orange : .green)
                        if !view.isSystem {
                            Button { onEdit(view) } label: {
                                Label("编辑", systemImage: "pencil")
                            }
                            .tint(.blue)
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
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { localViews = views }
        .onChange(of: views) { new in
            if new != localViews { localViews = new }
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

private enum CronViewsManageSheet: Identifiable {
    case editView(CronView?)

    var id: String {
        switch self {
        case .editView(let view): return "editView-\(view?.id ?? -1)"
        }
    }
}

struct CronViewsManageView: View {
    @EnvironmentObject private var appState: AppState
    @State private var views: [CronView] = []
    @State private var editMode: EditMode = .inactive
    @State private var sheet: CronViewsManageSheet?
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            ManageCronViewsSheet(
                views: views,
                onToggle: toggleView,
                onMove: moveView,
                onEdit: { sheet = .editView($0) },
                onDelete: deleteView,
                editMode: $editMode
            )
            .navigationTitle("视图管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if #available(iOS 17.5, *) {
                    ToolbarItem(placement: .topBarTrailing) { EditButton() }
                    ToolbarItem(placement: .topBarTrailing) { createButton }
                } else {
                    ToolbarItem(placement: .navigationBarTrailing) { EditButton() }
                    ToolbarItem(placement: .navigationBarTrailing) { createButton }
                }
            }
            .task { await loadViews() }
            .sheet(item: $sheet) { item in
                switch item {
                case .editView(let view):
                    CronViewEditorSheet(
                        editingView: view,
                        loadCounts: { await loadCounts() },
                        loadSubscriptions: { await loadSubscriptions() },
                        onSave: saveView,
                        onClose: { sheet = nil }
                    )
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                }
            }
            .errorToast(errorText)
        }
        .environment(\.editMode, $editMode)
    }

    private var createButton: some View {
        Button { sheet = .editView(nil) } label: {
            Image(systemName: "plus")
        }
        .accessibilityLabel("新建视图")
    }

    private func loadViews() async {
        guard let api = appState.api else { return }
        do {
            views = try await api.listCronViews().sorted { $0.position > $1.position }
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
        }
    }

    private func loadCounts() async -> [CronItem] {
        guard let api = appState.api else { return [] }
        return (try? await api.listCrons()) ?? []
    }

    private func loadSubscriptions() async -> [SubscriptionItem] {
        guard let api = appState.api else { return [] }
        return (try? await api.listSubscriptions()) ?? []
    }

    private func saveView(_ payload: CronViewPayload) async -> (Bool, String?) {
        guard let api = appState.api else { return (false, "未连接服务器") }
        do {
            if payload.id != nil { try await api.updateCronView(payload) }
            else { try await api.createCronView(payload) }
            await loadViews()
            return (true, nil)
        } catch {
            let message = error.isCancellation ? nil : error.localizedDescription
            if let message { errorText = message }
            return (false, message)
        }
    }

    private func toggleView(_ view: CronView, enabled: Bool) async {
        guard let api = appState.api else { return }
        do {
            if enabled { try await api.enableCronViews([view.id]) }
            else { try await api.disableCronViews([view.id]) }
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
        }
        await loadViews()
    }

    private func moveView(from: Int, to: Int) async {
        guard let api = appState.api, views.indices.contains(from) else { return }
        let view = views[from]
        let destination = to > from ? to - 1 : to
        views.move(fromOffsets: IndexSet(integer: from), toOffset: to)
        do {
            try await api.moveCronView(id: view.id, fromIndex: from, toIndex: destination)
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
        }
        await loadViews()
    }

    private func deleteView(_ view: CronView) async {
        guard let api = appState.api else { return }
        do {
            try await api.deleteCronView(view.id)
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
        }
        await loadViews()
    }
}
