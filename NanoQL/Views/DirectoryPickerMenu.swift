import SwiftUI

struct DirectoryPickerMenu: View {
    @EnvironmentObject var appState: AppState
    @Binding var path: String
    @State private var topDirs: [ScriptNode] = []

    var body: some View {
        Menu {
            Button { path = "" } label: { Label("根目录", systemImage: "folder") }
            ForEach(topDirs, id: \.id) { node in
                Button { path = node.id } label: { Label(node.title, systemImage: "folder") }
            }
        } label: {
            HStack {
                Text("目录").foregroundColor(.primary)
                Spacer()
                Text(path.isEmpty ? "根目录" : path)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
        }
        .task { await loadTopDirs() }
    }

    private func loadTopDirs() async {
        guard let api = appState.api else { return }
        if let result = try? await api.listScripts() {
            topDirs = result.filter { $0.type == "directory" }
        }
    }
}
