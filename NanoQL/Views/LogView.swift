import SwiftUI

private struct LogScrollBottomKey: PreferenceKey {
    static var defaultValue: CGFloat = .infinity
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = min(value, nextValue())
    }
}

struct LogView: View {
    var title: String
    var loader: (() async throws -> String)? = nil
    var chunkLoader: ((Int?, String?, String?) async throws -> LogChunk)? = nil
    var stillRunning: (() async -> Bool)? = nil

    init(title: String, loader: @escaping () async throws -> String) {
        self.title = title
        self.loader = loader
    }

    init(title: String,
         chunkLoader: @escaping (Int?, String?, String?) async throws -> LogChunk,
         stillRunning: (() async -> Bool)? = nil) {
        self.title = title
        self.chunkLoader = chunkLoader
        self.stillRunning = stillRunning
    }

    @State private var text: String = ""
    @State private var errorText: String? = nil
    @State private var isLoading = false
    @State private var search = ""
    @State private var autoRefresh = false

    @State private var nextOffset: Int? = nil
    @State private var cursor: String? = nil
    @State private var logPath: String? = nil
    @State private var following = false
    @State private var followPaused = false
    @State private var isAtBottom = true
    @State private var hasNewLog = false
    @State private var isCompleted = false
    @State private var fullContentMode = false
    @State private var shareURL: ShareURL? = nil

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TextField("搜索日志", text: $search)
                    .textFieldStyle(.roundedBorder)
                if chunkLoader != nil {
                    if following && !followPaused {
                        Label("实时", systemImage: "dot.radiowaves.left.and.right")
                            .font(.caption).foregroundColor(.green)
                    } else if isCompleted {
                        Text("已完成").font(.caption).foregroundColor(.secondary)
                    }
                } else {
                    Toggle("自动刷新", isOn: $autoRefresh)
                        .labelsHidden()
                    Text("自动刷新").font(.caption)
                }
            }
            .padding(8)
            Divider()
            if let errorText {
                Text(errorText).foregroundColor(.red).padding()
            }
            if isLoading && text.isEmpty {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("加载日志中…").font(.caption).foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    GeometryReader { outer in
                        ZStack(alignment: .bottom) {
                            ScrollView {
                                Text(displayText)
                                    .font(.system(.caption, design: .monospaced))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(8)
                                    .textSelection(.enabled)
                                Color.clear
                                    .frame(height: 1)
                                    .id("logBottom")
                                    .background(
                                        GeometryReader { geo in
                                            Color.clear.preference(
                                                key: LogScrollBottomKey.self,
                                                value: geo.frame(in: .global).maxY
                                            )
                                        }
                                    )
                            }
                            .onPreferenceChange(LogScrollBottomKey.self) { bottomY in
                                let viewBottom = outer.frame(in: .global).maxY
                                let atBottom = bottomY <= viewBottom + 10
                                if atBottom != isAtBottom {
                                    isAtBottom = atBottom
                                    if atBottom { hasNewLog = false }
                                }
                            }
                            .onChange(of: text) { _ in
                                guard search.isEmpty else { return }
                                if isAtBottom {
                                    proxy.scrollTo("logBottom", anchor: .bottom)
                                } else {
                                    hasNewLog = true
                                }
                            }

                            if hasNewLog && !isAtBottom {
                                Button {
                                    hasNewLog = false
                                    proxy.scrollTo("logBottom", anchor: .bottom)
                                } label: {
                                    Label("有新日志", systemImage: "arrow.down.circle.fill")
                                        .font(.caption)
                                        .padding(.horizontal, 12).padding(.vertical, 7)
                                        .background(.ultraThinMaterial, in: Capsule())
                                }
                                .padding(.bottom, 12)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                if chunkLoader != nil {
                    Button {
                        followPaused.toggle()
                    } label: {
                        Image(systemName: following ? (followPaused ? "play.circle" : "pause.circle") : "pause.circle")
                    }
                    .disabled(!following)
                }
                Button {
                    let filename = title.isEmpty ? "日志.log" : "\(title).log"
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
                    try? text.write(to: url, atomically: true, encoding: .utf8)
                    shareURL = ShareURL(url: url)
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .disabled(text.isEmpty)
                Button {
                    Task { await loadInitial() }
                } label: { Image(systemName: "arrow.clockwise") }
            }
        }
        .sheet(item: $shareURL) { wrapper in
            ShareSheet(items: [wrapper.url])
        }
        .task { await loadInitial() }
        .task(id: autoRefresh) {

            guard autoRefresh, loader != nil else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                if Task.isCancelled { break }
                await loadStatic()
            }
        }
        .task(id: following) {

            guard following, chunkLoader != nil else { return }
            while !Task.isCancelled {

                try? await Task.sleep(nanoseconds: fullContentMode ? 5_000_000_000 : 2_000_000_000)
                if Task.isCancelled { break }
                if followPaused { continue }
                await pollOnce()
                if isCompleted { break }
            }
        }
    }

    private var displayText: String {
        if search.isEmpty {
            if text.isEmpty { return "（暂无日志）" }

            let cap = 400_000
            if text.count > cap {
                return "（日志较长，仅显示最后部分）\n" + String(text.suffix(cap))
            }
            return text
        }
        let lines = text.components(separatedBy: .newlines).filter { $0.localizedCaseInsensitiveContains(search) }
        return lines.isEmpty ? "（无匹配行）" : lines.joined(separator: "\n")
    }

    private func loadInitial() async {
        isLoading = true
        defer { isLoading = false }
        following = false
        isCompleted = false
        nextOffset = nil
        cursor = nil
        logPath = nil
        do {
            if let chunkLoader {
                let chunk = try await chunkLoader(nil, nil, nil)
                text = chunk.content
                applyMeta(chunk)
                if chunk.status == "running" {
                    following = true
                } else if chunk.status == nil {

                    if let stillRunning, await stillRunning() {
                        following = true
                    } else {
                        isCompleted = true
                    }
                } else {
                    isCompleted = true
                }
            } else if let loader {
                text = try await loader()
            }
            errorText = nil
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
        }
    }

    private func loadStatic() async {
        guard let loader else { return }
        do {
            let t = try await loader()
            if t != text { text = t }
            errorText = nil
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
        }
    }

    private func pollOnce() async {
        guard let chunkLoader else { return }
        do {
            let chunk = try await chunkLoader(nextOffset, cursor, logPath)
            if chunk.fullContent {
                if chunk.content != text { text = chunk.content }
            } else if chunk.reset {
                text = chunk.content
            } else if !chunk.content.isEmpty {
                text += chunk.content

                if text.count > 600_000 { text = String(text.suffix(400_000)) }
            }
            applyMeta(chunk)
            errorText = nil
            if chunk.status == "completed" || chunk.status == "notFound" || chunk.status == "ignored" {
                isCompleted = true
            } else if chunk.status == nil, let stillRunning {
                if await !stillRunning() { isCompleted = true }
            }
        } catch {
            if !error.isCancellation { errorText = error.localizedDescription }
        }
    }

    private func applyMeta(_ chunk: LogChunk) {
        if chunk.fullContent { fullContentMode = true }
        if let c = chunk.cursor { cursor = c }
        if !chunk.fullContent { nextOffset = chunk.nextOffset }
        if let p = chunk.logPath { logPath = p }
    }
}
