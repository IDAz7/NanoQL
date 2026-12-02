import SwiftUI
import UIKit

struct UIKitTextView: UIViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    var placeholder: String
    var lineLimit: ClosedRange<Int> = 2...5

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        let textView = UITextView()
        let placeholderLabel = UILabel()
        textView.font = .preferredFont(forTextStyle: .subheadline)
        textView.adjustsFontForContentSizeCategory = true
        textView.backgroundColor = .clear
        textView.isScrollEnabled = true
        textView.textContainerInset = .zero
        textView.delegate = context.coordinator
        placeholderLabel.text = placeholder
        placeholderLabel.font = textView.font
        placeholderLabel.adjustsFontForContentSizeCategory = true
        placeholderLabel.textColor = .placeholderText
        placeholderLabel.isUserInteractionEnabled = false
        placeholderLabel.translatesAutoresizingMaskIntoConstraints = false
        textView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(textView)
        container.addSubview(placeholderLabel)
        NSLayoutConstraint.activate([
            textView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            textView.topAnchor.constraint(equalTo: container.topAnchor),
            textView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            placeholderLabel.leadingAnchor.constraint(equalTo: textView.leadingAnchor, constant: 5),
            placeholderLabel.topAnchor.constraint(equalTo: textView.topAnchor, constant: 8)
        ])
        context.coordinator.placeholderLabel = placeholderLabel
        return container
    }

    func updateUIView(_ container: UIView, context: Context) {
        guard let textView = container.subviews.compactMap({ $0 as? UITextView }).first else { return }
        context.coordinator.parent = self
        if textView.markedTextRange == nil, textView.text != text {
            textView.text = text
        }
        context.coordinator.placeholderLabel?.text = placeholder
        context.coordinator.placeholderLabel?.font = textView.font
        context.coordinator.placeholderLabel?.isHidden = !textView.text.isEmpty
        if isFocused && !textView.isFirstResponder {
            textView.becomeFirstResponder()
        } else if !isFocused && textView.isFirstResponder {
            textView.resignFirstResponder()
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIView, context: Context) -> CGSize? {
        guard let width = proposal.width,
              let textView = uiView.subviews.compactMap({ $0 as? UITextView }).first else { return nil }
        let contentHeight = textView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        let lineHeight = textView.font?.lineHeight ?? 20
        let minHeight = lineHeight * CGFloat(lineLimit.lowerBound)
        let maxHeight = lineHeight * CGFloat(lineLimit.upperBound)
        return CGSize(width: width, height: min(max(minHeight, contentHeight), maxHeight))
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: UIKitTextView
        weak var placeholderLabel: UILabel?

        init(_ parent: UIKitTextView) { self.parent = parent }

        func textViewDidChange(_ textView: UITextView) {
            if textView.markedTextRange == nil { parent.text = textView.text }
            placeholderLabel?.isHidden = !textView.text.isEmpty
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            parent.isFocused = true
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            parent.isFocused = false
        }
    }
}
