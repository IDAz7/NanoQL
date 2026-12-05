import SwiftUI

/// 只读日志 UITextView：isEditable=false + isSelectable=true，
/// 原生支持长按拖动选择部分文本 / 复制，替代 Text + .textSelection。
/// 自身负责滚动（外层不再包 ScrollView），避免双滚动与手势冲突。
struct LogTextView: UIViewRepresentable {
    var text: String
    @Binding var isAtBottom: Bool
    @Binding var hasNewLog: Bool
    /// token 变化时跳到底部（替代原 proxy.scrollTo("logBottom")）
    @Binding var scrollToBottomToken: Int

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.isEditable = false
        tv.isSelectable = true
        tv.isScrollEnabled = true
        tv.alwaysBounceVertical = true
        tv.showsVerticalScrollIndicator = true
        tv.backgroundColor = .clear
        tv.textContainerInset = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        tv.textContainer.lineFragmentPadding = 0
        tv.font = UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        tv.adjustsFontForContentSizeCategory = true
        tv.delegate = context.coordinator
        context.coordinator.textView = tv
        return tv
    }

    func updateUIView(_ tv: UITextView, context: Context) {
        let coord = context.coordinator
        coord.parent = self
        if tv.text != text {
            tv.text = text
        }
        if coord.lastToken != scrollToBottomToken {
            coord.lastToken = scrollToBottomToken
            DispatchQueue.main.async { coord.jumpToBottom() }
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: LogTextView
        weak var textView: UITextView?
        var lastToken = 0

        init(_ parent: LogTextView) {
            self.parent = parent
        }

        func jumpToBottom() {
            guard let tv = textView else { return }
            let length = (tv.text as NSString).length
            tv.scrollRangeToVisible(NSRange(location: length, length: 0))
            if tv.contentSize.height > tv.bounds.height {
                tv.setContentOffset(CGPoint(x: 0, y: tv.contentSize.height - tv.bounds.height + tv.contentInset.bottom), animated: false)
            }
            refreshBottomState()
        }

        private func refreshBottomState() {
            guard let tv = textView, tv.contentSize.height > 0 else { return }
            let atBottom = tv.contentOffset.y + tv.bounds.height >= tv.contentSize.height - 10
            if atBottom != parent.isAtBottom {
                parent.isAtBottom = atBottom
            }
            if atBottom && parent.hasNewLog {
                parent.hasNewLog = false
            }
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            refreshBottomState()
        }
    }
}
