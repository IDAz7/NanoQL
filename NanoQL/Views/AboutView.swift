import SwiftUI

struct AboutView: View {
    var body: some View {
        List {
            Section {
                HStack {
                    Spacer()
                    VStack(spacing: 10) {
                        Image(uiImage: appIcon)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 80, height: 80)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        Text("QL").font(.title2.bold())
                        Text("版本 \(version)").font(.caption).foregroundColor(.secondary)
                    }
                    .padding(.vertical, 20)
                    Spacer()
                }
                .listRowBackground(Color.clear)
            }
            Section {
                Text("基于 NanoQL（MIT 开源协议）")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle("关于")
    }

    private var appIcon: UIImage {
        if let icon = UIImage(named: "AppLogo") { return icon }
        if let icon = UIImage(named: "AppIcon") { return icon }
        return UIImage(systemName: "app.badge") ?? UIImage()
    }

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1.0"
    }
}
