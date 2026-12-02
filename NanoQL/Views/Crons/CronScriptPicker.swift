import SwiftUI

struct ScriptPickerView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) var dismiss
    var onSelect: (String) -> Void
    @State private var files: [ScriptNode] = []
    @State private var filter = ""
    @State private var isLoading = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                SearchHeader(text: $filter, prompt: "搜索脚本")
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
            }
            .navigationTitle("选择脚本")
            .navigationBarTitleDisplayMode(.inline)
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
