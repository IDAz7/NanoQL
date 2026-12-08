import SwiftUI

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
                    CronLogFilesView {
                        guard let api = appState.api else { throw APIError.notLoggedIn }
                        return try await api.cronLogFiles(cron.id)
                    }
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
                Section { Text(errorText).foregroundColor(.red).font(.footnote) }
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
    @State private var nameFocused = false
    @State private var command = ""
    @State private var schedule = ""
    @State private var labelsText = ""
    @State private var labelsTextFocused = false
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
                    UIKitTextField(text: $name, isFocused: $nameFocused, placeholder: "名称")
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
                    UIKitTextField(text: $labelsText, isFocused: $labelsTextFocused, placeholder: "标签（逗号分隔）")
                    TextField("附加定时规则（每行一条）", text: $extraSchedulesText, axis: .vertical)
                        .autocapitalization(.none).disableAutocorrection(true)
                    TextField("前置任务命令", text: $taskBefore)
                        .autocapitalization(.none).disableAutocorrection(true)
                    TextField("后置任务命令", text: $taskAfter)
                        .autocapitalization(.none).disableAutocorrection(true)
                }
                if let errorText {
                    Section { Text(errorText).foregroundColor(.red).font(.footnote) }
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
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        let trimmedSchedule = schedule.trimmingCharacters(in: .whitespaces)
        if trimmedName.isEmpty {
            errorText = "请填写任务名称"
            return
        }
        if trimmedSchedule.isEmpty {
            errorText = "请填写定时规则"
            return
        }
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
    let loadFiles: () async throws -> [CronLogFile]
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
                        return try await api.logFileChunk(directory: f.directory, file: f.filename, offset: offset)
                    })
                } label: {
                    Text(f.filename)
                        .font(.system(.caption, design: .monospaced))
                }
                .swipeActions(edge: .trailing) {
                    Button {
                        Task {
                            guard let api = appState.api else { return }
                            if let chunk = try? await api.logFileChunk(directory: f.directory, file: f.filename) {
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
        isLoading = true
        defer { isLoading = false }
        if let v = try? await loadFiles() {
            files = v.sorted { $0.filename > $1.filename }
        }
    }
}
