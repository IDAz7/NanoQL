import SwiftUI
import UIKit

/// 横向滚动视图胶囊栏的 UIKit 实现，替代 SwiftUI ScrollView 消除触摸识别延迟。
/// 玻璃底仍由 SwiftUI 的 NanoAdaptiveBarGlassModifier 包在外层提供。
struct UIKitCapsuleBar: UIViewRepresentable {
    let views: [CronView]
    @Binding var selectedViewID: Int?
    var onSelect: (CronView) -> Void

    func makeUIView(context: Context) -> CapsuleBarUIView {
        let bar = CapsuleBarUIView()
        bar.onSelect = { view in
            selectedViewID = view.id
            onSelect(view)
        }
        bar.update(views: views, selectedID: selectedViewID, animated: false)
        return bar
    }

    func updateUIView(_ uiView: CapsuleBarUIView, context: Context) {
        uiView.update(views: views, selectedID: selectedViewID, animated: true)
    }
}

final class CapsuleBarUIView: UIView {
    private let scrollView = UIScrollView()
    private let highlight = UIView()
    private var buttons: [UIButton] = []
    private var frames: [Int: CGRect] = [:]
    private var currentViews: [CronView] = []
    private var selectedID: Int?
    var onSelect: ((CronView) -> Void)?

    private let pillHeight: CGFloat = 32
    private let spacing: CGFloat = 16
    private let edge: CGFloat = 14
    private let textPadding: CGFloat = 12
    private let highlightHeight: CGFloat = 34
    private let highlightPadding: CGFloat = 10

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.clipsToBounds = true
        scrollView.bounces = false

        // 实心灰底（浅色 Telegram itemHighlightedBackgroundColor 0xe5e5ea；深色保持 secondarySystemFill 不动）
        highlight.backgroundColor = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor.secondarySystemFill
                : UIColor(red: 229.0/255.0, green: 229.0/255.0, blue: 234.0/255.0, alpha: 1.0)
        }
        highlight.layer.cornerRadius = highlightHeight / 2
        highlight.clipsToBounds = true
        highlight.isUserInteractionEnabled = false

        // 高亮在 scrollView 里、按钮之前加：按钮文字在上、高亮在下，跟随滚动
        scrollView.addSubview(highlight)
        addSubview(scrollView)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        scrollView.frame = bounds
        scrollView.layer.cornerRadius = bounds.height / 2
        relayout()
        moveHighlight(animated: false)
    }

    func update(views: [CronView], selectedID newID: Int?, animated: Bool) {
        let idsChanged = views.map(\.id) != currentViews.map(\.id)
        let idChanged = newID != selectedID
        currentViews = views
        selectedID = newID

        if idsChanged { rebuild(views) }
        guard bounds.width > 0 else { setNeedsLayout(); return }
        relayout()
        refreshButtonStates()
        if idChanged || idsChanged {
            moveHighlight(animated: animated && idChanged)
        }
    }

    private func rebuild(_ views: [CronView]) {
        buttons.forEach { $0.removeFromSuperview() }
        buttons = []
        frames = [:]
        for v in views {
            let b = UIButton(type: .system)
            b.setTitle(v.name, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
            b.tag = v.id
            b.addTarget(self, action: #selector(up(_:)), for: .touchUpInside)
            scrollView.addSubview(b)
            buttons.append(b)
        }
        refreshButtonStates()
    }

    private func relayout() {
        var x = edge
        var contentW = edge
        let barHeight = scrollView.bounds.height
        for (i, v) in currentViews.enumerated() {
            let w = width(for: v)
            let f = CGRect(x: x, y: (barHeight - pillHeight) / 2, width: w, height: pillHeight)
            if i < buttons.count { buttons[i].frame = f }
            frames[v.id] = f
            x += w + spacing
            contentW = x - spacing + edge
        }
        scrollView.contentSize = CGSize(width: max(contentW, bounds.width), height: barHeight)
    }

    private func width(for v: CronView) -> CGFloat {
        let font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        let w = (v.name as NSString).size(withAttributes: [.font: font]).width
        return ceil(w) + textPadding * 2
    }

    private func refreshButtonStates() {
        for b in buttons {
            let sel = b.tag == selectedID
            b.titleLabel?.font = .systemFont(ofSize: 15, weight: sel ? .bold : .semibold)
            let color = sel ? UIColor.label : UIColor.secondaryLabel
            b.setTitleColor(color, for: .normal)
            b.setTitleColor(color.withAlphaComponent(0.5), for: .highlighted)
        }
    }

    private func moveHighlight(animated: Bool) {
        guard let id = selectedID, let f = frames[id] else {
            highlight.alpha = 0
            return
        }
        highlight.alpha = 1
        let targetFrame = CGRect(
            x: f.minX - highlightPadding,
            y: f.midY - highlightHeight / 2,
            width: f.width + highlightPadding * 2,
            height: highlightHeight
        )

        if animated {
            // 自动滚动（Telegram 分组栏同款）：选中标签变化时滚动定位，首=0、尾=底、中=居中
            let maxOffset = max(0, scrollView.contentSize.width - scrollView.bounds.width)
            let targetOffset: CGFloat
            if id == currentViews.first?.id {
                targetOffset = 0
            } else if id == currentViews.last?.id {
                targetOffset = maxOffset
            } else {
                targetOffset = max(0, min(maxOffset, f.midX - scrollView.bounds.width / 2))
            }
            scrollView.setContentOffset(CGPoint(x: targetOffset, y: 0), animated: true)
        }

        guard animated else {
            highlight.frame = targetFrame
            return
        }
        UIView.animate(
            withDuration: 0.3,
            delay: 0,
            usingSpringWithDamping: 0.85,
            initialSpringVelocity: 0,
            options: [.allowUserInteraction, .beginFromCurrentState],
            animations: {
                self.highlight.frame = targetFrame
            }
        )
    }

    @objc private func up(_ sender: UIButton) {
        if let v = currentViews.first(where: { $0.id == sender.tag }) {
            onSelect?(v)
        }
    }
}
