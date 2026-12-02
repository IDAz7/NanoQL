import SwiftUI

struct ServerSwitcher: View {
    @EnvironmentObject var appState: AppState
    @State private var showServers = false

    var body: some View {
        Button {
            showServers = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "server.rack")
                    .foregroundColor(.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(currentProfile?.displayName ?? "未选择服务器")
                        .font(.headline)
                        .lineLimit(1)
                    Text(currentProfile?.baseURL ?? "")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 14)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showServers) {
            ServerSetupView(isFirstRun: false)
        }
    }

    private var currentProfile: ServerProfile? {
        appState.currentProfile
    }
}
