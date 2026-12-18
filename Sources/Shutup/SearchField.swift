import AppKit
import SwiftUI

/// A text field that takes the keyboard the moment it appears, before the list below is drawn, so the first letter is not lost.
struct SearchField: NSViewRepresentable {
    @Binding var text: String
    let move: (Int) -> Void
    let submit: () -> Void
    let cancel: () -> Void

    func makeNSView(context: Context) -> NSTextField {
        let field = Field()
        field.placeholderString = "Search apps"
        field.setAccessibilityLabel("Search apps")
        field.bezelStyle = .roundedBezel
        field.font = .systemFont(ofSize: NSFont.systemFontSize)
        field.cell?.isScrollable = true
        field.delegate = context.coordinator
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: SearchField
        init(_ parent: SearchField) { self.parent = parent }

        func controlTextDidChange(_ note: Notification) {
            if let field = note.object as? NSTextField { parent.text = field.stringValue }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            switch command {
            case #selector(NSResponder.moveDown): parent.move(1)
            case #selector(NSResponder.moveUp): parent.move(-1)
            case #selector(NSResponder.insertNewline): parent.submit()
            case #selector(NSResponder.cancelOperation): parent.cancel()
            default: return false
            }
            return true
        }
    }

    private final class Field: NSTextField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            takeKeyboard()
            // Once more, in case the button that opened the list took it back.
            DispatchQueue.main.async { [weak self] in self?.takeKeyboard() }
        }

        private func takeKeyboard() {
            guard let window, currentEditor() == nil else { return }
            window.makeKey()
            window.makeFirstResponder(self)
        }
    }
}
