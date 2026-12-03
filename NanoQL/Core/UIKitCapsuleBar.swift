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
    private let spacing: CGFloat = 6
    private let edge: CGFloat = 4
    private let textPadding: CGFloat = 12

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.delaysContentTouches = false
        scrollView.canCancelContentTouches = true
        addSubview(scrollView)

        highlight.backgroundColor = UIColor.white.withAlphaComponent(0.65)
        highlight.layer.cornerRadius = pillHeight / 2
        highlight.layer.shadowColor = UIColor.black.cgColor
        highlight.layer.shadowOpacity = 0.18
        highlight.layer.shadowRadius = 6
        highlight.layer.shadowOffset = CGSize(width: 0, height: 2)
        highlight.isUserInteractionEnabled = false
        scrollView.addSubview(highlight)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        scrollView.frame = bounds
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
            b.addTarget(self, action: #selector(down(_:)), for: .touchDown)
            b.addTarget(self, action: #selector(up(_:)), for: .touchUpInside)
            b.addTarget(self, action: #selector(cancelTap), for: [.touchUpOutside, .touchCancel])
            scrollView.addSubview(b)
            buttons.append(b)
        }
    }

    private func relayout() {
        var x = edge
        var contentW = edge
        for (i, v) in currentViews.enumerated() {
            let w = width(for: v)
            let f = CGRect(x: x, y: (bounds.height - pillHeight) / 2, width: w, height: pillHeight)
            if i < buttons.count { buttons[i].frame = f }
            frames[v.id] = f
            x += w + spacing
            contentW = x - spacing + edge
        }
        scrollView.contentSize = CGSize(width: max(contentW, bounds.width), height: bounds.height)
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
            let color = sel ? UIColor.black.withAlphaComponent(0.82) : UIColor.label.withAlphaComponent(0.7)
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
        if animated {
            UIView.animate(withDuration: 0.18, delay: 0, options: [.curveEaseOut]) {
                self.highlight.frame = f
            }
        } else {
            highlight.frame = f
        }
    }

    @objc private func down(_ sender: UIButton) {
        if let f = frames[sender.tag] {
            UIView.animate(withDuration: 0.12, delay: 0, options: [.curveEaseOut]) {
                self.highlight.frame = f
                self.highlight.alpha = 1
            }
        }
    }

    @objc private func up(_ sender: UIButton) {
        if let v = currentViews.first(where: { $0.id == sender.tag }) {
            onSelect?(v)
        }
    }

    @objc private func cancelTap() {
        moveHighlight(animated: true)
    }
}
