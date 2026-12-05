import SwiftUI

struct ScriptsView: View {
    @EnvironmentObject var appState: AppState
    @State private var roots: [ScriptNode] = []
    @State private var errorText: String? = nil
    @State private var isLoading = false
    @State private var search = ""
    @State private var filteredItems: [ScriptNode] = []
    @State private var showNew = false
    @State private var newFilename = ""
    @State private var newFilenameFocused = false
    @State private var newPath = ""
    @State private var showUpload = false
    @State private var showBatchUpload = false
    @State private var showUploadForm = false
    @State private var uploadURL: URL? = nil
    @State private var uploadFilename = ""
    @State private var uploadFilenameFocused = false
    @State private var uploadPath = ""
    @State private var pickedURL: URL? = nil
    @State private var showAddCron = false
    @State private var lastImportedPath = ""
    @State private var showNewFolder = false
    @State private var newFolderName = ""
    @State private var newFolderNameFocused = false
    @State private var newFolderPath = ""
    @State private var showFromURL = false
    @State private var urlString = ""
    @State private var urlFilename = ""
    @State private var urlFilenameFocused = false
    @State private var urlPath = ""
    @State private var showDirPicker = false
    @State private var dirPickAction: ((String) -> Void)? = nil
    @State private var runTarget: ScriptNode? = nil
    @State private var importMessage: String? = nil
    @State private var usedPaths: Set<String> = []

    var body: some View {
        NavigationStack {

            VStack(spacing: 0) {
            List {
                ForEach(filteredItems) { node in
                    ScriptNodeRow(node: node, onChanged: { Task { await load() } }, onRemove: { removeNodeLocally($0) }, onRun: { runTarget = $0 }, usedPaths: usedPaths)
                }
            }
            .searchable(text: $search, prompt: "")
            .ignoresSafeArea(.keyboard)
            .onChange(of: search) { _ in scheduleFilterUpdate() }
            .onChange(of: roots) { _ in scheduleFilterUpdate() }
            .listStyle(.plain)
            .refreshable { await load() }
            .scrollDismissesKeyboard(.interactively)
            .errorToast(errorText)
            }
            .navigationTitle("脚本管理")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button { showNew = true } label: { Label("添加空白文件", systemImage: "doc.badge.plus") }
                        Button { showUpload = true } label: { Label("上传文件", systemImage: "square.and.arrow.up") }
                        Button { showBatchUpload = true } label: { Label("批量上传文件", systemImage: "square.and.arrow.up.on.square") }
                        Button { showNewFolder = true } label: { Label("添加文件夹", systemImage: "folder.badge.plus") }
                        Button { showFromURL = true } label: { Label("从链接获取文件", systemImage: "link") }
                    } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $showUpload) {
                DocumentPicker(allowsMultipleSelection: false, onPick: { urls in
                    pickedURL = urls.first
                    showUpload = false
                }, onCancel: {
                    showUpload = false
                })
            }
            .onChange(of: showUpload) { showing in
                // DocumentPicker 关闭后（showing=false）再设文件名 + 弹表单，避免 @State 被 dismiss 过渡吞掉
                if !showing, let url = pickedURL {
                    uploadURL = url
                    uploadFilename = url.lastPathComponent
                    uploadPath = ""
                    pickedURL = nil
                    showUploadForm = true
                }
            }
            .sheet(isPresented: $showBatchUpload) {
                DocumentPicker(onPick: { urls in
                    showBatchUpload = false
                    dirPickAction = { path in
                        Task { await batchImport(urls, path: path) }
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { showDirPicker = true }
                }, onCancel: {
                    showBatchUpload = false
                })
            }
            .sheet(isPresented: $showUploadForm) {
                NavigationStack {
                    Form {
                        Section("上传文件") {
                            UIKitTextField(text: $uploadFilename, isFocused: $uploadFilenameFocused, placeholder: "文件名")
                            DirectoryPickerMenu(path: $uploadPath)
                        }
                    }
                    .navigationTitle("上传文件")
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) { Button("取消") { showUploadForm = false } }
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("上传") {
                                showUploadForm = false
                                Task { await importUpload() }
                            }
                        }
                    }
                }
            }
            .sheet(isPresented: $showDirPicker) {
                DirectoryPickerView { path in
                    showDirPicker = false
                    dirPickAction?(path)
                    dirPickAction = nil
                }
            }
            .alert("导入结果", isPresented: Binding(get: { importMessage != nil }, set: { if !$0 { importMessage = nil } })) {
                if !lastImportedPath.isEmpty {
                    Button("添加到定时任务") {
                        importMessage = nil
                        // 等 alert 收起后再弹 sheet，否则 sheet 不出来
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { showAddCron = true }
                    }
                }
                Button("好") { importMessage = nil }
            } message: {
                Text(importMessage ?? "")
            }
            .sheet(isPresented: $showAddCron) {
                CronEditView(initialCommand: "task \(lastImportedPath)") {}
            }
            .task { await load() }
            .sheet(isPresented: $showNew) {
                NavigationStack {
                    Form {
                        Section("新脚本") {
                            UIKitTextField(text: $newFilename, isFocused: $newFilenameFocused, placeholder: "文件名，如 test.js")
                            DirectoryPickerMenu(path: $newPath)
                        }
                    }
                    .navigationTitle("新建脚本")
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) { Button("取消") { showNew = false } }
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("创建") { Task { await createScript() } }
                        }
                    }
                }
            }
            .sheet(isPresented: $showNewFolder) {
                NavigationStack {
                    Form {
                        Section("新文件夹") {
                            UIKitTextField(text: $newFolderName, isFocused: $newFolderNameFocused, placeholder: "文件夹名")
                            DirectoryPickerMenu(path: $newFolderPath)
                        }
                    }
                    .navigationTitle("新建文件夹")
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) { Button("取消") { showNewFolder = false } }
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("创建") {
                                showNewFolder = false
                                Task { await createFolder(name: newFolderName, path: newFolderPath) }
                            }
                            .disabled(newFolderName.isEmpty)
                        }
                    }
                }
            }
            .sheet(isPresented: $showFromURL) {
                NavigationStack {
                    Form {
                        Section("从链接获取") {
                            TextField("文件链接 URL", text: $urlString)
                                .autocapitalization(.none).disableAutocorrection(true)
                            UIKitTextField(text: $urlFilename, isFocused: $urlFilenameFocused, placeholder: "文件名（留空取链接末尾）")
                            DirectoryPickerMenu(path: $urlPath)
                        }
                    }
                    .navigationTitle("从链接获取")
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) { Button("取消") { showFromURL = false } }
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("下载") {
                                showFromURL = false
                                Task { await downloadFromURL(urlString, filename: urlFilename, path: urlPath) }
                            }
                            .disabled(urlString.isEmpty)
                        }
                    }
                }
            }
            .sheet(item: $runTarget) { node in
                ScriptRunView(node: node) {
                    guard let api = appState.api else { throw APIError.notLoggedIn }
                    return try await api.scriptContent(filename: node.filename, path: node.path)
                }
            }
            .overlay {
                if isLoading && roots.isEmpty { ProgressView() }
            }
        }
    }

    private func makeFilteredItems() -> [ScriptNode] {
        search.isEmpty ? roots : filterNodes(roots)
    }

    private func scheduleFilterUpdate() {
        filteredItems = makeFilteredItems()
    }

    private func filterNodes(_ nodes: [ScriptNode]) -> [ScriptNode] {
        nodes.compactMap { n in
            if n.isDirectory {
                let kids = filterNodes(n.children ?? [])
                if kids.isEmpty && !n.title.localizedCaseInsensitiveContains(search) { return nil }
                var copy = n
                copy.children = kids
                return copy
            }
            return n.title.localizedCaseInsensitiveContains(search) ? n : nil
        }
    }

    private func removeNodeLocally(_ target: ScriptNode) {
        func strip(_ nodes: [ScriptNode]) -> [ScriptNode] {
            nodes.compactMap { n in
                if n.id == target.id { return nil }
                var copy = n
                if let kids = n.children { copy.children = strip(kids) }
                return copy
            }
        }
        roots = strip(roots)
    }

    private func batchImport(_ urls: [URL], path: String = "") async {
        lastImportedPath = ""
        guard let api = appState.api else {
            importMessage = "未登录，无法导入"
            return
        }
        var ok = 0
        var failed: [String] = []
        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                guard let text = String(data: data, encoding: .utf8) else {
                    failed.append("\(url.lastPathComponent)（非文本）")
                    continue
                }
                try await api.saveScript(ScriptSavePayload(filename: url.lastPathComponent, content: text, path: path))
                ok += 1
            } catch {
                failed.append("\(url.lastPathComponent)（\(error.localizedDescription)）")
            }
        }
        importMessage = failed.isEmpty ? "成功导入 \(ok) 个脚本" : "成功 \(ok) 个，失败：\(failed.joined(separator: ", "))"
        await load()
    }

    private func importUpload() async {
        guard let api = appState.api else {
            importMessage = "未登录，无法上传"
            return
        }
        guard let url = uploadURL else {
            importMessage = "未选择文件"
            return
        }
        guard !uploadFilename.trimmingCharacters(in: .whitespaces).isEmpty else {
            importMessage = "文件名不能为空"
            return
        }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            guard let text = String(data: data, encoding: .utf8) else {
                importMessage = "文件不是 UTF-8 文本，无法导入"
                return
            }
            let name = uploadFilename.trimmingCharacters(in: .whitespaces)
            try await api.saveScript(ScriptSavePayload(filename: name, content: text, path: uploadPath))
            lastImportedPath = uploadPath.isEmpty ? name : "\(uploadPath)/\(name)"
            importMessage = "已上传 \(lastImportedPath)"
            uploadURL = nil
            await load()
        } catch {
            importMessage = "上传失败：\(error.localizedDescription)"
        }
    }

    private func createFolder(name: String, path: String) async {
        guard let api = appState.api else {
            importMessage = "未登录，无法创建"
            return
        }
        do {
            try await api.createDirectory(name, path: path)
            lastImportedPath = ""
            importMessage = "已创建文件夹 \(name)"
            newFolderName = ""
            await load()
        } catch {
            importMessage = "创建失败：\(error.localizedDescription)"
        }
    }

    private func downloadFromURL(_ urlText: String, filename: String, path: String) async {
        guard let api = appState.api else {
            importMessage = "未登录，无法下载"
            return
        }
        guard let url = URL(string: urlText) else {
            importMessage = "链接格式无效"
            return
        }
        do {
            var request = URLRequest(url: url)
            request.setValue("NanoQL-iOS/1.0", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                importMessage = "下载失败：HTTP \(http.statusCode)"
                return
            }
            guard let text = String(data: data, encoding: .utf8) else {
                importMessage = "下载内容不是文本"
                return
            }
            let name = filename.isEmpty ? (url.lastPathComponent.isEmpty ? "script.txt" : url.lastPathComponent) : filename
            try await api.saveScript(ScriptSavePayload(filename: name, content: text, path: path))
            lastImportedPath = path.isEmpty ? name : "\(path)/\(name)"
            importMessage = "已从链接导入 \(name)"
            urlString = ""
            urlFilename = ""
            await load()
        } catch {
            importMessage = "下载失败：\(error.localizedDescription)"
        }
    }

    private func createScript() async {
        guard let api = appState.api, !newFilename.isEmpty else { return }
        do {
            try await api.saveScript(ScriptSavePayload(filename: newFilename, content: "", path: newPath))
            newFilename = ""
            newPath = ""
            showNew = false
            await load()
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
        }
    }

    private func load() async {
        guard let api = appState.api else { return }
        isLoading = true
        defer { isLoading = false }
        if roots.isEmpty, let pid = appState.currentProfileID {
            let pidCopy = pid
            Task.detached {
                if let cached = await CacheStore.load([ScriptNode].self, profileID: pidCopy, key: "scripts") {
                    await MainActor.run {
                        if roots.isEmpty {
                            roots = cached
                            filteredItems = makeFilteredItems()
                        }
                    }
                }
            }
        }
        do {
            async let scripts = api.listScripts()
            async let crons = api.listCrons()
            let (result, cronList) = try await (scripts, crons)

            if result != roots { roots = result }
            filteredItems = makeFilteredItems()
            usedPaths = extractUsedPaths(cronList)
            errorText = nil
            if let pid = appState.currentProfileID {
                Task { await CacheStore.save(result, profileID: pid, key: "scripts") }
            }
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
        }
    }

    private func extractUsedPaths(_ crons: [CronItem]) -> Set<String> {
        Set(crons.compactMap { cron -> String? in
            let cmd = cron.command.trimmingCharacters(in: .whitespaces)
            guard cmd.hasPrefix("task") else { return nil }
            let rest = String(cmd.dropFirst(4)).trimmingCharacters(in: .whitespaces)
            let path = rest.split(separator: " ").first.map(String.init) ?? rest
            return path.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        })
    }
}

struct ScriptNodeRow: View {
    @EnvironmentObject var appState: AppState
    var node: ScriptNode
    var onChanged: () -> Void
    var onRemove: (ScriptNode) -> Void = { _ in }
    var onRun: (ScriptNode) -> Void = { _ in }
    var usedPaths: Set<String> = []
    @State private var showRename = false
    @State private var newName = ""
    @State private var errorText: String? = nil
    @State private var showDeleteConfirm = false

    var body: some View {
        Group {
        if node.isDirectory {
            DisclosureGroup {
                ForEach(node.children ?? []) { child in
                    ScriptNodeRow(node: child, onChanged: onChanged, onRemove: onRemove, onRun: onRun, usedPaths: usedPaths)
                }
            } label: {
                Label(node.title, systemImage: "folder")
                    .contextMenu {
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: { Label("删除", systemImage: "trash") }
                    }
            }
        } else {
            NavigationLink {
                ScriptEditorView(node: node)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "doc.text")
                    Text(node.title)
                    Spacer()
                    if !usedPaths.contains(node.key) {
                        Text("未使用").font(.caption2).foregroundColor(.secondary)
                    }
                }
                .foregroundColor(usedPaths.contains(node.key) ? .primary : .secondary)
            }
            .swipeActions(edge: .leading) {
                Button {
                    onRun(node)
                } label: { Label("运行", systemImage: "play.circle") }.tint(.green)
            }
            .swipeActions(edge: .trailing) {
                Button(role: .destructive) {
                    Task { await delete() }
                } label: { Label("删除", systemImage: "trash") }.tint(.red)
                Button {
                    newName = node.title
                    showRename = true
                } label: { Label("重命名", systemImage: "pencil") }
            }
            .alert("重命名", isPresented: $showRename) {
                TextField("新文件名", text: $newName)
                Button("取消", role: .cancel) {}
                Button("确定") { Task { await rename() } }
            }
        }
        }
        .confirmationDialog("确认删除文件夹", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("删除", role: .destructive) { Task { await delete() } }
            Button("取消", role: .cancel) {}
        } message: {
            Text("确定删除文件夹 \(node.title)？会删除其中所有内容")
        }
        .alert("错误", isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
            Button("好") { errorText = nil }
        } message: {
            Text(errorText ?? "")
        }
    }

    private func delete() async {
        guard let api = appState.api else { return }

        onRemove(node)
        do {
            try await api.deleteScript(ScriptRefPayload(filename: node.filename, path: node.path))
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
            onChanged()
        }
    }

    private func rename() async {
        guard let api = appState.api, !newName.isEmpty else { return }
        do {
            try await api.renameScript(ScriptRenamePayload(filename: node.filename, path: node.path, newFilename: newName))
            onChanged()
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
        }
    }
}

struct ScriptEditorView: View {
    @EnvironmentObject var appState: AppState
    var node: ScriptNode

    @State private var content = ""
    @State private var original = ""
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var errorText: String? = nil
    @State private var showHistory = false
    @State private var showRun = false
    @State private var findToken = 0
    @State private var showDraftRestore = false
    @State private var draftContent: String? = nil
    @State private var chunkedPreview = false
    @State private var previewChunks: [String] = []
    @State private var chunkIndex = 0
    @State private var shareURL: ShareURL? = nil
    @State private var showAddToCron = false
    @State private var draftTask: Task<Void, Never>? = nil

    private let chunkSize = 20000

    var body: some View {
        VStack(spacing: 0) {
            if let errorText {
                Text(errorText).foregroundColor(.red).font(.subheadline).padding(.horizontal)
            }
            if isLoading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if chunkedPreview {
                chunkPreview
            } else {
                CodeEditor(text: $content, language: languageForFile(node.filename), findToken: findToken)
                    .onChange(of: content) { newValue in
                        draftTask?.cancel()
                        draftTask = Task {
                            try? await Task.sleep(nanoseconds: 800_000_000)
                            if !Task.isCancelled, let pid = appState.currentProfileID {
                                ScriptHistory.saveDraft(profileID: pid, filename: node.filename, path: node.path, content: newValue)
                            }
                        }
                    }
            }
        }
        .navigationTitle(node.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button {
                    Task { await save() }
                } label: {
                    if isSaving { ProgressView() } else { Text("保存") }
                }
                .disabled(isSaving || content == original)
            }
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        showHistory = true
                    } label: { Label("历史版本", systemImage: "clock.arrow.circlepath") }
                    Button {
                        chunkedPreview = false
                        findToken += 1
                    } label: { Label("查找", systemImage: "magnifyingglass") }
                    Button {
                        showRun = true
                    } label: { Label("运行", systemImage: "play.fill") }
                    Button {
                        showAddToCron = true
                    } label: { Label("添加到定时任务", systemImage: "clock") }
                    Button {
                        let filename = node.filename.isEmpty ? "脚本" : node.filename
                        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
                        try? content.write(to: url, atomically: true, encoding: .utf8)
                        shareURL = ShareURL(url: url)
                    } label: { Label("分享", systemImage: "square.and.arrow.up") }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .task { await load() }
        .sheet(isPresented: $showRun) {
            ScriptRunView(node: node) { content }
        }
        .sheet(isPresented: $showHistory) {
            ScriptHistoryView(node: node, current: content) { restored in
                content = restored
            }
        }
        .sheet(item: $shareURL) { wrapper in
            ShareSheet(items: [wrapper.url])
        }
        .sheet(isPresented: $showAddToCron) {
            CronEditView(initialCommand: "task \(node.id)") {}
        }
        .alert("发现未保存草稿", isPresented: $showDraftRestore) {
            Button("恢复草稿") {
                if let d = draftContent { content = d }
            }
            Button("丢弃", role: .destructive) {
                if let pid = appState.currentProfileID {
                    ScriptHistory.clearDraft(profileID: pid, filename: node.filename, path: node.path)
                }
            }
        } message: {
            Text("上次编辑未保存，是否恢复草稿？")
        }
    }

    private var chunkPreview: some View {
        VStack(spacing: 0) {
            HStack {
                Text("大文件分段预览：第 \(chunkIndex + 1) / \(previewChunks.count) 段")
                    .font(.caption).foregroundColor(.secondary)
                Spacer()
                Button("上一段") { if chunkIndex > 0 { chunkIndex -= 1 } }.disabled(chunkIndex == 0)
                Button("下一段") { if chunkIndex < previewChunks.count - 1 { chunkIndex += 1 } }
                    .disabled(chunkIndex >= previewChunks.count - 1)
                Button("编辑") { chunkedPreview = false }
            }
            .padding(8)
            Divider()
            ScrollView {
                Text(previewChunks.indices.contains(chunkIndex) ? previewChunks[chunkIndex] : "")
                    .font(.system(.caption, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .textSelection(.enabled)
            }
        }
    }

    private func load() async {
        guard let api = appState.api else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let text = try await api.scriptContent(filename: node.filename, path: node.path)
            original = text
            content = text
            if text.count > chunkSize * 2 {
                previewChunks = stride(from: 0, to: text.count, by: chunkSize).map { start in
                    let s = text.index(text.startIndex, offsetBy: start)
                    let e = text.index(s, offsetBy: min(chunkSize, text.count - start))
                    return String(text[s..<e])
                }
                chunkedPreview = true
            }
            if let pid = appState.currentProfileID,
               let draft = ScriptHistory.draft(profileID: pid, filename: node.filename, path: node.path),
               draft != text {
                draftContent = draft
                showDraftRestore = true
            }
            errorText = nil
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
        }
    }

    private func save() async {
        guard let api = appState.api else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await api.saveScript(ScriptSavePayload(filename: node.filename, content: content, path: node.path))
            original = content

            if let pid = appState.currentProfileID {
                ScriptHistory.clearDraft(profileID: pid, filename: node.filename, path: node.path)
            }
            errorText = nil
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
        }
    }

}

struct ScriptHistoryView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) var dismiss
    var node: ScriptNode
    var current: String
    var onRestore: (String) -> Void

    @State private var versions: [ScriptHistoryVersion] = []
    @State private var currentHash: String? = nil
    @State private var isLoading = true
    @State private var errorText: String? = nil
    @State private var selected: ScriptHistoryVersion? = nil
    @State private var detail: ScriptHistoryDetail? = nil

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorText {
                    Text(errorText).foregroundColor(.red).padding()
                } else {
                    List {
                        if versions.isEmpty {
                            Text("暂无历史版本（保存后自动记录）").foregroundColor(.secondary)
                        }
                        ForEach(versions) { v in
                            Button {
                                selected = v
                                detail = nil
                                Task { await loadDetail(v) }
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Text(formatHistoryDate(v.createdAt)).font(.subheadline)
                                        if v.identical == true {
                                            Text("当前").font(.caption2).foregroundColor(.green)
                                        }
                                    }
                                    Text("\(sourceLabel(v.source)) · \(formatBytes(Double(v.size ?? 0)))")
                                        .font(.caption).foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("历史版本")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("关闭") { dismiss() } }
            }
            .task { await load() }
            .sheet(item: $selected) { v in
                if let detail, let content = detail.version?.content {
                    DiffView(old: content, new: detail.current ?? current) {
                        await restore(v, expectedHash: detail.currentHash ?? currentHash)
                    }
                } else if let errorText {
                    Text(errorText).foregroundColor(.red).padding()
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    private func load() async {
        guard let api = appState.api else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let list = try await api.scriptHistoryList(filename: node.filename, path: node.path)
            versions = list.versions
            currentHash = list.currentHash
            errorText = nil
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
        }
    }

    private func loadDetail(_ v: ScriptHistoryVersion) async {
        guard let api = appState.api else { return }
        do {
            detail = try await api.scriptHistoryDetail(filename: node.filename, path: node.path, id: v.id)
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
        }
    }

    private func restore(_ v: ScriptHistoryVersion, expectedHash: String?) async {
        guard let api = appState.api, let expectedHash else { return }
        do {
            let r = try await api.scriptHistoryRestore(
                filename: node.filename, path: node.path, id: v.id, expectedHash: expectedHash)
            if let c = r.content { onRestore(c) }
            dismiss()
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
        }
    }

    private func sourceLabel(_ s: String?) -> String {
        switch s {
        case "save": return "保存"
        case "restore": return "恢复"
        case "baseline": return "基线"
        case "external": return "外部修改"
        default: return s ?? "-"
        }
    }

    private static let fracISOFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let plainISOFormatter = ISO8601DateFormatter()

    private func formatHistoryDate(_ iso: String?) -> String {
        guard let iso else { return "-" }
        let d = Self.fracISOFormatter.date(from: iso) ?? Self.plainISOFormatter.date(from: iso)
        guard let d else { return iso }
        return d.formatted(date: .abbreviated, time: .shortened)
    }
}

struct DiffView: View {
    @Environment(\.dismiss) var dismiss
    var old: String
    var new: String
    var onRestore: () async -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(diffLines(old: old, new: new).enumerated()), id: \.offset) { _, line in
                        Text((line.kind == 1 ? "- " : line.kind == 2 ? "+ " : "  ") + line.text)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundColor(line.kind == 1 ? .red : line.kind == 2 ? .green : .primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(line.kind == 1 ? Color.red.opacity(0.08) : line.kind == 2 ? Color.green.opacity(0.08) : Color.clear)
                    }
                }
                .padding(8)
            }
            .navigationTitle("版本对比")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("恢复此版本") {
                        Task { await onRestore() }
                    }
                }
            }
        }
    }
}
