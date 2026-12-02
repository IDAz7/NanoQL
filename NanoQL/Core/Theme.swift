import SwiftUI

final class ThemeSettings: ObservableObject {

    @Published var accentName: String {
        didSet { UserDefaults.standard.set(accentName, forKey: "theme.accent") }
    }
    @Published var schemeName: String {
        didSet { UserDefaults.standard.set(schemeName, forKey: "theme.scheme") }
    }

    init() {
        accentName = UserDefaults.standard.string(forKey: "theme.accent") ?? "nano"
        schemeName = UserDefaults.standard.string(forKey: "theme.scheme") ?? "system"
    }

    var accent: Color { Self.color(for: accentName) }

    static func color(for name: String) -> Color {
        switch name {
        case "nano": return Color(red: 0.10, green: 0.45, blue: 0.95)
        case "sky": return Color(red: 0.20, green: 0.65, blue: 0.95)
        case "teal": return Color(red: 0.0, green: 0.62, blue: 0.58)
        case "mint": return Color(red: 0.10, green: 0.75, blue: 0.62)
        case "green": return Color(red: 0.15, green: 0.68, blue: 0.32)
        case "orange": return Color(red: 0.95, green: 0.50, blue: 0.10)
        case "yellow": return Color(red: 0.85, green: 0.62, blue: 0.05)
        case "pink": return Color(red: 0.92, green: 0.30, blue: 0.55)
        case "red": return Color(red: 0.90, green: 0.25, blue: 0.25)
        case "purple": return Color(red: 0.55, green: 0.35, blue: 0.95)
        case "indigo": return Color(red: 0.35, green: 0.34, blue: 0.84)
        case "brown": return Color(red: 0.62, green: 0.43, blue: 0.28)
        case "gray": return Color(red: 0.52, green: 0.52, blue: 0.56)
        default: return .accentColor
        }
    }

    var colorScheme: ColorScheme? {
        switch schemeName {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }
}

extension Animation {
    static let nanoSpring = Animation.spring(response: 0.35, dampingFraction: 0.85)
}

let accentOptions: [(key: String, label: String)] = [
    ("nano", "蓝"),
    ("teal", "青绿"),
    ("green", "翠绿"),
    ("orange", "橙"),
    ("red", "红"),
    ("pink", "粉"),
    ("purple", "紫"),
    ("brown", "棕"),
    ("gray", "灰"),
]

struct CardRowModifier: ViewModifier {
    let disabled: Bool

    func body(content: Content) -> some View {
        return content
            .opacity(disabled ? 0.5 : 1)
            .saturation(disabled ? 0.3 : 1)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 17, leading: 24, bottom: 17, trailing: 24))
            .listRowBackground(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
                    .padding(.vertical, 2)
                    .padding(.horizontal, 12)
            )
    }
}

struct ErrorToast: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundColor(.red)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.ultraThinMaterial, in: Capsule())
            .padding(.top, 8)
    }
}

struct SearchHeader: View {
    @Binding var text: String
    var prompt: String
    @State private var focused = false

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                    .font(.system(size: 14))
                UIKitTextField(text: $text, isFocused: $focused, placeholder: prompt)
                    .frame(height: 28)
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
                .opacity(text.isEmpty ? 0 : 1)
                .allowsHitTesting(!text.isEmpty)
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            Button("取消") {
                text = ""
                focused = false
            }
            .opacity(focused ? 1 : 0)
            .allowsHitTesting(focused)
            .frame(width: focused ? nil : 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }
}

extension Color {

    static var nanoInset: Color { Color.primary.opacity(0.08) }
}

extension View {

    func cardStyle() -> some View {
        if #available(iOS 26.0, *) {
            return AnyView(
                self.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            )
        }
        return AnyView(
            self
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
                )
                .shadow(color: Color.black.opacity(0.04), radius: 8, y: 2)
        )
    }

    func groupedPage() -> some View {
        self.background(Color(.systemGroupedBackground))
    }

    func cardRow(disabled: Bool = false) -> some View {
        self.modifier(CardRowModifier(disabled: disabled))
    }

    func errorToast(_ text: String?) -> some View {
        overlay(alignment: .top) {
            if let text { ErrorToast(text: text) }
        }
    }

    func glassCapsule(selected: Bool) -> some View {
        if #available(iOS 26.0, *) {
            if selected {
                return AnyView(
                    self
                        .foregroundColor(.white)
                        .background(Color.accentColor, in: Capsule())
                        .animation(.nanoSpring, value: selected)
                )
            }
            return AnyView(
                self
                    .foregroundColor(.primary)
                    .glassEffect(.regular, in: Capsule())
                    .animation(.nanoSpring, value: selected)
            )
        }
        return AnyView(
            self
                .foregroundColor(selected ? .white : .primary)
                .background(
                    Capsule().fill(selected ? AnyShapeStyle(Color.accentColor)
                                            : AnyShapeStyle(.regularMaterial))
                )
                .overlay(
                    Capsule().strokeBorder(Color.primary.opacity(selected ? 0 : 0.08), lineWidth: 0.5)
                )
                .animation(.nanoSpring, value: selected)
        )
    }

    func glassBar() -> some View {
        if #available(iOS 26.0, *) {
            return AnyView(self.glassEffect(.regular, in: Capsule()))
        }
        return AnyView(
            self
                .background(Capsule().fill(.regularMaterial))
                .overlay(
                    Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                )
        )
    }

    func glassCard(radius: CGFloat = 22) -> some View {        if #available(iOS 26.0, *) {
            return AnyView(
                self.glassEffect(.regular, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            )
        }
        return AnyView(
            self
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                )
                .shadow(color: Color.black.opacity(0.18), radius: 12, y: 6)
        )
    }

    func compactPopover() -> some View {
        if #available(iOS 16.4, *) {
            return AnyView(self.presentationCompactAdaptation(.popover))
        }
        return AnyView(self)
    }
}

struct NanoAdaptiveBarGlassModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: Capsule())
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                )
                .shadow(color: .black.opacity(0.06), radius: 8, y: 3)
        }
    }
}

struct NanoAdaptivePillModifier: ViewModifier {
    let isSelected: Bool
    let id: String
    let namespace: Namespace.ID

    func body(content: Content) -> some View {
        content
            .background {
                if isSelected {
                    Capsule()
                        .fill(.white.opacity(0.65))
                        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                        .matchedGeometryEffect(id: id, in: namespace)
                }
            }
    }
}

struct TopAnchoredScrollPositionModifier: ViewModifier {
    @Binding var scrollID: Int?
    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content.scrollPosition(id: $scrollID, anchor: .top)
        } else {
            content
        }
    }
}

func formatBytes(_ bytes: Double?) -> String {
    guard let b = bytes else { return "-" }
    let units = ["B", "KB", "MB", "GB", "TB"]
    var v = b
    var i = 0
    while v >= 1024 && i < units.count - 1 { v /= 1024; i += 1 }
    return String(format: "%.1f %@", v, units[i])
}

private let dateTimeFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "MM-dd HH:mm"
    return f
}()

func formatDateTime(_ ts: Double?) -> String {
    guard let ts, ts > 0 else { return "-" }
    let d = Date(timeIntervalSince1970: ts > 1e12 ? ts / 1000 : ts)
    return dateTimeFormatter.string(from: d)
}

func formatDuration(_ seconds: Double?) -> String {
    guard let s = seconds else { return "-" }
    if s < 60 { return String(format: "%.0f 秒", s) }
    if s < 3600 { return String(format: "%.1f 分钟", s / 60) }
    return String(format: "%.1f 小时", s / 3600)
}
