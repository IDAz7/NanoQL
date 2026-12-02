import SwiftUI

private struct CronCapsuleFramesKey: PreferenceKey {
    static var defaultValue: [Int: CGRect] = [:]

    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct CronTelegramTopBar: View {
    let views: [CronView]
    @Binding var selectedViewID: Int?
    var onSelectView: (CronView) -> Void
    var onCreateView: () -> Void
    var onEditView: (CronView) -> Void
    var onDeleteView: (CronView) -> Void
    var onManageViews: () -> Void

    @Namespace private var capsuleNamespace
    @State private var capsuleFrames: [Int: CGRect] = [:]
    private struct DragState {
        var center: CGFloat
        var fingerOffset: CGFloat
        var startIndex: Int
    }
    @State private var dragState: DragState? = nil

    private var enabledViews: [CronView] {
        views.filter(\.isEnabled).sorted { $0.position > $1.position }
    }

    var body: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                capsuleRow
            }
            .frame(maxWidth: .infinity)
            .frame(height: 43)
            .modifier(NanoAdaptiveBarGlassModifier())
            .coordinateSpace(name: "cronCapsuleBar")
            .onPreferenceChange(CronCapsuleFramesKey.self) { capsuleFrames = $0 }
            .overlayPreferenceValue(CronCapsuleFramesKey.self) { frames in
                GeometryReader { _ in
                    if let dragState,
                       let frame = highlightFrame(center: dragState.center, frames: frames) {
                        glassHighlight
                            .frame(width: frame.width, height: frame.height)
                            .position(x: frame.midX, y: frame.midY)
                            .allowsHitTesting(false)
                    }
                }
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 6, coordinateSpace: .named("cronCapsuleBar"))
                    .onChanged { drag in
                        guard abs(drag.translation.width) > abs(drag.translation.height),
                              let selectedIndex = enabledViews.firstIndex(where: { $0.id == selectedViewID }),
                              let frame = capsuleFrames[enabledViews[selectedIndex].id] else { return }
                        if dragState == nil {
                            guard frame.contains(drag.startLocation) else { return }
                            dragState = DragState(
                                center: frame.midX,
                                fingerOffset: frame.midX - drag.startLocation.x,
                                startIndex: selectedIndex
                            )
                        }
                        guard var state = dragState else { return }
                        state.center = drag.location.x + state.fingerOffset
                        dragState = state
                    }
                    .onEnded { drag in
                        defer { dragState = nil }
                        guard let dragState, enabledViews.indices.contains(dragState.startIndex) else { return }

                        let flick = drag.predictedEndTranslation.width - drag.translation.width
                        let targetIndex: Int
                        if abs(flick) > 90 {
                            targetIndex = min(max(dragState.startIndex + (flick > 0 ? 1 : -1), 0), enabledViews.count - 1)
                        } else {
                            targetIndex = enabledViews.indices.compactMap { index -> (Int, CGFloat)? in
                                guard let frame = capsuleFrames[enabledViews[index].id] else { return nil }
                                return (index, abs(frame.midX - dragState.center))
                            }.min { $0.1 < $1.1 }?.0 ?? dragState.startIndex
                        }
                        select(enabledViews[targetIndex])
                    }
            )

            Menu {
                Button(action: onCreateView) {
                    Label("新建视图", systemImage: "plus")
                }
                Button(action: onManageViews) {
                    Label("管理视图", systemImage: "slider.horizontal.3")
                }
            } label: {
                Image(systemName: "plus.circle")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.primary)
                    .frame(width: 30, height: 30)
                    .modifier(NanoThinGlassCapsuleModifier())
                    .contentShape(Capsule())
            }
            .menuStyle(.automatic)
            .accessibilityLabel("视图操作")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private var capsuleRow: some View { capsuleRowContent }

    private var capsuleRowContent: some View {
        HStack(spacing: 6) {
            ForEach(enabledViews) { view in
                capsuleButton(view)
                    .background {
                        GeometryReader { geometry in
                            Color.clear.preference(
                                key: CronCapsuleFramesKey.self,
                                value: [view.id: geometry.frame(in: .named("cronCapsuleBar"))]
                            )
                        }
                    }
            }
        }
        .padding(4)
    }

    private func capsuleButton(_ view: CronView) -> some View {
        let selected = selectedViewID == view.id
        return Button { select(view) } label: {
            Text(view.name)
                .font(.system(size: 17, weight: selected ? .bold : .semibold))
                .foregroundStyle(selected ? Color.black.opacity(0.82) : Color.primary.opacity(0.7))
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(height: 35)
                .modifier(NanoAdaptivePillModifier(
                    isSelected: selected && dragState == nil,
                    id: "view_\(view.id)",
                    namespace: capsuleNamespace
                ))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var glassHighlight: some View {
        Capsule()
            .fill(.white.opacity(0.65))
            .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
            .matchedGeometryEffect(id: "view_\(selectedViewID ?? -1)", in: capsuleNamespace)
    }

    private func highlightFrame(center: CGFloat, frames: [Int: CGRect]) -> CGRect? {
        let ordered = enabledViews.compactMap { frames[$0.id] }.sorted { $0.midX < $1.midX }
        guard let first = ordered.first, let last = ordered.last else { return nil }
        if center <= first.midX { return first.offsetBy(dx: center - first.midX, dy: 0) }
        if center >= last.midX { return last.offsetBy(dx: center - last.midX, dy: 0) }
        guard let nextIndex = ordered.firstIndex(where: { $0.midX >= center }), nextIndex > 0 else { return nil }
        let left = ordered[nextIndex - 1]
        let right = ordered[nextIndex]
        let progress = (center - left.midX) / (right.midX - left.midX)
        let width = left.width + (right.width - left.width) * progress
        let height = left.height + (right.height - left.height) * progress
        let y = left.midY + (right.midY - left.midY) * progress
        return CGRect(x: center - width / 2, y: y - height / 2, width: width, height: height)
    }

    private func select(_ view: CronView) {
        selectedViewID = view.id
        onSelectView(view)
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
    var onClose: () -> Void = {}

    @State private var deleteTarget: CronView? = nil
    @State private var localViews: [CronView] = []
    @State private var editMode: EditMode = .inactive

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
                        if !view.isSystem {
                            Button { onEdit(view) } label: {
                                Image(systemName: "pencil")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("编辑\(view.name)")
                            Button {
                                if !(view.isEnabled && enabledCount <= 1) { deleteTarget = view }
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(.red)
                            }
                            .buttonStyle(.borderless)
                            .disabled(view.isEnabled && enabledCount <= 1)
                            .accessibilityLabel("删除\(view.name)")
                        }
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
