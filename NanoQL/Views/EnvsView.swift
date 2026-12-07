import SwiftUI

struct EnvsView: View {
    @EnvironmentObject var appState: AppState
    @State private var envs: [EnvItem] = []
    @State private var search = ""
    @State private var filteredItems: [EnvItem] = []
    @State private var errorText: String? = nil
    @State private var isLoading = false
    @State private var showNew = false
    @State private var editing: EnvItem? = nil
    @State private var selection = Set<Int>()
    @State private var editMode: EditMode = .inactive
    @State private var showImport = false
    @State private var importText = ""
    @State private var loadGeneration = 0
    @State private var scrollID: Int? = nil
    @State private var pendingDelete: [Int]? = nil

    var body: some View {
        NavigationStack {

            VStack(spacing: 0) {
            List(selection: $selection) {
                    ForEach(filteredItems) { env in

                        Button {
                            if editMode == .active {
                                if selection.contains(env.id) { selection.remove(env.id) }
                                else { selection.insert(env.id) }
                            } else {
                                editing = env
                            }
                        } label: {
                            EnvRow(env: env)
                        }
                        .buttonStyle(.plain)
                        .tag(env.id)
                        .cardRow(disabled: !env.isEnabled)
                        .swipeActions(edge: .leading) {
                                if env.isEnabled {
                                    Button {
                                        Task { await act(ids: [env.id], op: { try await $0.disableEnvs([env.id]) }, apply: { $0.status = 1 }) }
                                    } label: { Label("禁用", systemImage: "pause.circle") }.tint(.orange)
                                } else {
                                    Button {
                                        Task { await act(ids: [env.id], op: { try await $0.enableEnvs([env.id]) }, apply: { $0.status = 0 }) }
                                    } label: { Label("启用", systemImage: "checkmark.circle") }.tint(.green)
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    pendingDelete = [env.id]
                                } label: { Label("删除", systemImage: "trash") }.tint(.red)
                                Button {
                                    editing = env
                                } label: { Label("编辑", systemImage: "pencil") }.tint(.gray)
                            }
                    }
                    .onMove { from, to in
                        Task { await move(from: from, to: to) }
                    }
                    .moveDisabled(!search.isEmpty)
                }
                .searchable(text: $search, prompt: "")
                .ignoresSafeArea(.keyboard)
                .onChange(of: search) { _ in scheduleFilterUpdate() }
                .onChange(of: envs) { _ in scheduleFilterUpdate() }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .modifier(TopAnchoredScrollPositionModifier(scrollID: $scrollID))
                .refreshable { await load(animated: false, resetScroll: true) }
                .scrollDismissesKeyboard(.interactively)
                .environment(\.editMode, $editMode)
                .animation(.nanoSpring, value: editMode)
                .errorToast(errorText)
            }
            .groupedPage()
            .navigationTitle(editMode == .active ? "已选 \(selection.count) 项" : "环境变量")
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
                        Menu {
                            Button {
                                showNew = true
                            } label: { Label("新建", systemImage: "plus") }
                            Button {
                                showImport = true
                            } label: { Label("批量导入", systemImage: "square.and.arrow.down") }
                        } label: { Image(systemName: "plus") }
                    }
                }
                if editMode == .active {
                    ToolbarItemGroup(placement: .bottomBar) {
                        Button {
                            Task { await act(ids: Array(selection), op: { try await $0.enableEnvs(Array(selection)) }, apply: { $0.status = 0 }) }
                        } label: { Image(systemName: "checkmark.circle").font(.system(size: 22)).padding(.bottom, 8) }
                        .disabled(selection.isEmpty)
                        Spacer()
                        Button {
                            Task { await act(ids: Array(selection), op: { try await $0.disableEnvs(Array(selection)) }, apply: { $0.status = 1 }) }
                        } label: { Image(systemName: "pause.circle").font(.system(size: 22)).padding(.bottom, 8) }
                        .disabled(selection.isEmpty)
                        Spacer()
                        Button(role: .destructive) {
                            pendingDelete = Array(selection)
                        } label: { Image(systemName: "trash").font(.system(size: 22)).padding(.bottom, 8) }
                        .disabled(selection.isEmpty)
                    }
                }
            }
            .task { await load(animated: false) }
            .sheet(item: $editing) { item in
                EnvEditView(env: item) { await load() }
            }
            .sheet(isPresented: $showNew) {
                EnvEditView(env: nil) { await load() }
            }
            .sheet(isPresented: $showImport) {
                EnvImportView(text: $importText) { await load() }
            }
            .overlay {
                if isLoading && envs.isEmpty { ProgressView().transition(.opacity) }
            }
            .animation(.easeInOut(duration: 0.2), value: isLoading)
            .alert("确认删除变量", isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            )) {
                Button("取消", role: .cancel) { pendingDelete = nil }
                Button("删除", role: .destructive) {
                    if let ids = pendingDelete {
                        pendingDelete = nil
                        Task { await deleteEnvsLocally(ids) }
                    }
                }
            } message: {
                Text("确认删除 \(pendingDelete?.count ?? 0) 个变量吗？此操作不可撤销")
            }
        }
    }

    private func makeFilteredItems() -> [EnvItem] {
        envs.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || $0.remarks.localizedCaseInsensitiveContains(search) }
    }

    private func scheduleFilterUpdate() {
        filteredItems = makeFilteredItems()
    }

    private func move(from: IndexSet, to: Int) async {
        guard let api = appState.api, let first = from.first else { return }
        let item = filteredItems[first]
        let dest = to > first ? to - 1 : to

        if let fromIdx = envs.firstIndex(where: { $0.id == item.id }) {
            let moved = envs.remove(at: fromIdx)
            envs.insert(moved, at: min(max(dest, 0), envs.count))
        }
        do {
            try await api.moveEnv(id: item.id, fromIndex: first, toIndex: dest)
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
            await load()
        }
    }

    private func load(animated: Bool = true, resetScroll: Bool = false) async {
        guard let api = appState.api else { return }
        loadGeneration += 1
        let generation = loadGeneration
        if envs.isEmpty, let pid = appState.currentProfileID,
           let cached = await CacheStore.load([EnvItem].self, profileID: pid, key: "envs"),
           generation == loadGeneration, envs.isEmpty {
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) { envs = cached }
            filteredItems = makeFilteredItems()
        }
        isLoading = true
        defer { if generation == loadGeneration { isLoading = false } }
        do {
            let result = try await api.listEnvs().dedupedByID

            guard generation == loadGeneration else { return }
            applyEnvs(result, animated: animated, resetScroll: resetScroll)
        } catch {
            guard generation == loadGeneration else { return }
            if !error.isCancellation { errorText = error.localizedDescription }
        }
    }

    private func applyEnvs(_ result: [EnvItem], animated: Bool, resetScroll: Bool) {

        if result != envs {
            if animated {
                withAnimation(.nanoSpring) { envs = result }
            } else {
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) { envs = result }
            }
        }
        filteredItems = makeFilteredItems()
        if resetScroll {

            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) { scrollID = filteredItems.first?.id }
        }
        if let pid = appState.currentProfileID { Task { await CacheStore.save(envs, profileID: pid, key: "envs") } }
        errorText = nil
    }

    private func deleteEnvsLocally(_ ids: [Int]) async {
        guard let api = appState.api else { return }
        let idSet = Set(ids)
        envs.removeAll { idSet.contains($0.id) }
        selection.subtract(idSet)
        if let pid = appState.currentProfileID { Task { await CacheStore.save(envs, profileID: pid, key: "envs") } }
        do {
            try await api.deleteEnvs(ids)
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
            await load()
        }
    }

    private func act(ids: [Int], op: (APIClient) async throws -> Void, apply: (inout EnvItem) -> Void) async {
        guard let api = appState.api else { return }
        do {
            try await op(api)
            let idSet = Set(ids)
            for i in envs.indices where idSet.contains(envs[i].id) { apply(&envs[i]) }
            if let pid = appState.currentProfileID { Task { await CacheStore.save(envs, profileID: pid, key: "envs") } }
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
        }
    }
}

struct EnvRow: View {
    var env: EnvItem
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(env.name)
                    .font(.callout.weight(.semibold))
                    .foregroundColor(env.isEnabled ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Text(env.isEnabled ? "已启用" : "已禁用")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background((env.isEnabled ? Color.green : Color.red).opacity(0.15))
                    .foregroundColor(env.isEnabled ? .green : .red)
                    .clipShape(Capsule())
                    .fixedSize()
                    .layoutPriority(1)
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(env.value)
                    .font(.caption).foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                if let updatedAt = env.updatedAt, !updatedAt.isEmpty {
                    Text("更新于 \(formatISODate(updatedAt))")
                        .font(.caption2)
                        .foregroundColor(.secondary.opacity(0.55))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            if !env.remarks.isEmpty {
                Text(env.remarks)
                    .font(.caption)
                    .foregroundColor(.secondary.opacity(0.7))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct EnvEditView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) var dismiss
    var env: EnvItem?
    var onSaved: () async -> Void

    @State private var name = ""
    @State private var value = ""
    @State private var remarks = ""
    @State private var remarksFocused = false
    @State private var errorText: String? = nil
    @State private var isSaving = false
    @State private var showExpandEditor = false

    var body: some View {
        NavigationStack {
            Form {
                Section("变量") {
                    TextField("名称", text: $name)
                        .autocapitalization(.none).disableAutocorrection(true)
                        .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                    ZStack(alignment: .bottomTrailing) {
                        TextField("值", text: $value, axis: .vertical)
                            .autocapitalization(.none).disableAutocorrection(true)
                            .lineLimit(3...8)
                            .padding(2)
                            .padding(.trailing, 22)
                        Button {
                            showExpandEditor = true
                        } label: {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                                .padding(6)
                        }
                    }
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.2), lineWidth: 0.6))
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                    UIKitTextField(text: $remarks, isFocused: $remarksFocused, placeholder: "备注")
                        .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                }
                if let errorText {
                    Section { Text(errorText).foregroundColor(.red).font(.footnote) }
                }
            }
            .navigationTitle(env == nil ? "新建变量" : "编辑变量")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") { Task { await save() } }.disabled(isSaving)
                }
            }
            .onAppear {
                if let e = env {
                    name = e.name
                    value = e.value
                    remarks = e.remarks
                }
            }
            .sheet(isPresented: $showExpandEditor) {
                NavigationStack {
                    TextEditor(text: $value)
                        .font(.system(.body, design: .monospaced))
                        .padding(14)
                        .navigationTitle("编辑值")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .navigationBarTrailing) {
                                Button("完成") { showExpandEditor = false }
                            }
                        }
                }
            }
        }
    }

    private func save() async {
        guard let api = appState.api else { return }
        isSaving = true
        defer { isSaving = false }
        let payload = EnvPayload(id: env?.id, name: name, value: value, remarks: remarks)
        do {
            if env == nil { try await api.createEnvs([payload]) }
            else { try await api.updateEnv(payload) }
            await onSaved()
            dismiss()
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
        }
    }
}

struct EnvImportView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) var dismiss
    @Binding var text: String
    var onSaved: () async -> Void
    @State private var errorText: String? = nil
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 8) {
                Text("每行一条，格式：名称=值（备注）或 名称=值")
                    .font(.caption).foregroundColor(.secondary)
                TextEditor(text: $text)
                    .font(.system(.caption, design: .monospaced))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.3)))
                if let errorText {
                    Text(errorText).foregroundColor(.red).font(.subheadline)
                }
            }
            .padding()
            .navigationTitle("批量导入")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("导入") { Task { await doImport() } }.disabled(isSaving)
                }
            }
        }
    }

    private func doImport() async {
        guard let api = appState.api else { return }
        isSaving = true
        defer { isSaving = false }
        var payloads: [EnvPayload] = []
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            guard let eq = trimmed.firstIndex(of: "=") else { continue }
            let name = String(trimmed[..<eq]).trimmingCharacters(in: .whitespaces)
            var rest = String(trimmed[trimmed.index(after: eq)...])
            var remarks = ""
            if let open = rest.lastIndex(of: "（"), rest.hasSuffix("）") {
                remarks = String(rest[rest.index(after: open)..<rest.index(before: rest.endIndex)])
                rest = String(rest[..<open])
            } else if let open = rest.lastIndex(of: "("), rest.hasSuffix(")") {
                remarks = String(rest[rest.index(after: open)..<rest.index(before: rest.endIndex)])
                rest = String(rest[..<open])
            }
            if !name.isEmpty {
                payloads.append(EnvPayload(id: nil, name: name, value: rest, remarks: remarks))
            }
        }
        if payloads.isEmpty {
            errorText = "没有可导入的变量"
            return
        }
        do {
            try await api.createEnvs(payloads)
            await onSaved()
            dismiss()
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
        }
    }
}
