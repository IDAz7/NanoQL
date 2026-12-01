import SwiftUI

struct DirectoryPickerView: View {
    @EnvironmentObject var appState: AppState
    let onPick: (String) -> Void
    @Environment(\.dismiss) var dismiss

    @State private var topDirs: [ScriptNode] = []
    @State private var selectedPath = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("选择目录") {
                    Menu {
                        Button { selectedPath = "" } label: { Label("根目录", systemImage: "folder") }
                        ForEach(topDirs, id: \.id) { node in
                            Button { selectedPath = node.id } label: { Label(node.title, systemImage: "folder") }
                        }
                    } label: {
                        HStack {
                            Text("目录").foregroundColor(.primary)
                            Spacer()
                            Text(selectedPath.isEmpty ? "根目录" : selectedPath)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .navigationTitle("选择目录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("确定") {
                        onPick(selectedPath)
                        dismiss()
                    }
                }
            }
            .task { await loadTopDirs() }
        }
    }

    private func loadTopDirs() async {
        guard let api = appState.api else { return }
        if let result = try? await api.listScripts() {
            topDirs = result.filter { $0.type == "directory" }
        }
    }
}
