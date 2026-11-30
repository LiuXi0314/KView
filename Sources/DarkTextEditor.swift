import AppKit
import SwiftUI

final class EditorScrollView: NSScrollView {
    override func layout() {
        super.layout()
        if let textView = documentView as? NSTextView {
            let targetSize = contentSize
            if targetSize.width > 0 && targetSize.height > 0 {
                textView.minSize = targetSize
                if textView.frame.height < targetSize.height || textView.frame.width < targetSize.width {
                    var f = textView.frame
                    f.size.width = max(f.size.width, targetSize.width)
                    f.size.height = max(f.size.height, targetSize.height)
                    textView.frame = f
                }
            }
        }
    }

    override func mouseDown(with event: NSEvent) {
        if let textView = documentView as? NSTextView {
            window?.makeFirstResponder(textView)
        }
        super.mouseDown(with: event)
    }
}

final class DroppableTextView: NSTextView {
    var onFileDrop: (([URL]) -> Void)?

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if hasFileURLs(in: sender) {
            return .copy
        }
        return super.draggingEntered(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = extractFileURLs(from: sender)
        if !urls.isEmpty {
            onFileDrop?(urls)
            return true
        }
        return super.performDragOperation(sender)
    }

    private func hasFileURLs(in sender: NSDraggingInfo) -> Bool {
        !extractFileURLs(from: sender).isEmpty
    }

    private func extractFileURLs(from sender: NSDraggingInfo) -> [URL] {
        guard let items = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] else {
            return []
        }
        return items
    }

    override func insertTab(_ sender: Any?) {
        insertText("    ", replacementRange: selectedRange())
    }
}

struct DarkTextEditor: NSViewRepresentable {
    @Binding var text: String
    var tabID: UUID
    var fileKind: FileKind
    var theme: AppTheme
    var formatAction: EditorFormatAction?
    var formatRequestID: UUID
    var onScroll: (Double) -> Void
    var onFileDrop: ([URL]) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let p = theme.palette
        let scrollView = EditorScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = p.nsEditorBg

        let textStorage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        textStorage.addLayoutManager(layoutManager)

        let textContainer = NSTextContainer(containerSize: NSSize(width: 600, height: CGFloat.greatestFiniteMagnitude))
        textContainer.widthTracksTextView = true
        layoutManager.addTextContainer(textContainer)

        let textView = DroppableTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 600), textContainer: textContainer)
        textView.delegate = context.coordinator
        textView.onFileDrop = onFileDrop
        textView.isEditable = true
        textView.isSelectable = true
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false

        textView.drawsBackground = true
        textView.backgroundColor = p.nsEditorBg
        textView.insertionPointColor = p.nsEditorCursor
        textView.selectedTextAttributes = [.backgroundColor: p.nsEditorSelection]

        textView.textContainerInset = NSSize(width: 28, height: 24)
        textView.minSize = NSSize(width: 300, height: 300)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width, .height]

        textView.typingAttributes = SyntaxHighlighter.defaultTypingAttributes(theme: theme)
        textView.string = text
        if let ts = textView.textStorage {
            SyntaxHighlighter.apply(to: ts, fileKind: fileKind, theme: theme)
        }

        scrollView.documentView = textView
        scrollView.contentView.postsBoundsChangedNotifications = true
        context.coordinator.textView = textView
        context.coordinator.scrollView = scrollView
        context.coordinator.lastTabID = tabID
        context.coordinator.lastFileKind = fileKind
        context.coordinator.lastTheme = theme

        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.boundsDidChange(_:)),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )

        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }

        let tabChanged = context.coordinator.lastTabID != tabID
        let kindChanged = context.coordinator.lastFileKind != fileKind
        let themeChanged = context.coordinator.lastTheme != theme
        let textChanged = textView.string != text

        if tabChanged {
            context.coordinator.cancelPendingHighlight()
        }

        if themeChanged {
            let p = theme.palette
            scrollView.backgroundColor = p.nsEditorBg
            textView.backgroundColor = p.nsEditorBg
            textView.insertionPointColor = p.nsEditorCursor
            textView.selectedTextAttributes = [.backgroundColor: p.nsEditorSelection]
            textView.typingAttributes = SyntaxHighlighter.defaultTypingAttributes(theme: theme)
        }

        if tabChanged {
            context.coordinator.isProgrammaticUpdate = true
            textView.string = text
            textView.undoManager?.removeAllActions()
            textView.typingAttributes = SyntaxHighlighter.defaultTypingAttributes(theme: theme)
            if let ts = textView.textStorage {
                SyntaxHighlighter.apply(to: ts, fileKind: fileKind, theme: theme)
            }
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            scrollView.contentView.scroll(to: .zero)
            scrollView.reflectScrolledClipView(scrollView.contentView)
            context.coordinator.isProgrammaticUpdate = false
            if text.isEmpty {
                DispatchQueue.main.async {
                    textView.window?.makeFirstResponder(textView)
                }
            }
        } else if textChanged {
            // Same-tab programmatic edit (e.g., CodeFormatter) — route through shouldChangeText to preserve ⌘Z Undo!
            let selected = textView.selectedRange()
            let fullRange = NSRange(location: 0, length: (textView.string as NSString).length)
            context.coordinator.isProgrammaticUpdate = true
            if textView.shouldChangeText(in: fullRange, replacementString: text) {
                textView.replaceCharacters(in: fullRange, with: text)
                textView.didChangeText()
            } else {
                textView.string = text
            }
            textView.typingAttributes = SyntaxHighlighter.defaultTypingAttributes(theme: theme)
            if let ts = textView.textStorage {
                SyntaxHighlighter.apply(to: ts, fileKind: fileKind, theme: theme)
            }
            let safeLoc = min(selected.location, (text as NSString).length)
            textView.setSelectedRange(NSRange(location: safeLoc, length: 0))
            context.coordinator.isProgrammaticUpdate = false
        } else if kindChanged || themeChanged {
            let selected = textView.selectedRange()
            if let ts = textView.textStorage {
                SyntaxHighlighter.apply(to: ts, fileKind: fileKind, theme: theme)
            }
            let maxLoc = (textView.string as NSString).length
            textView.setSelectedRange(NSRange(location: min(selected.location, maxLoc), length: min(selected.length, max(0, maxLoc - selected.location))))
        }

        context.coordinator.lastTabID = tabID
        context.coordinator.lastFileKind = fileKind
        context.coordinator.lastTheme = theme

        if let action = formatAction, context.coordinator.lastFormatID != formatRequestID {
            context.coordinator.lastFormatID = formatRequestID
            context.coordinator.applyFormat(action)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: DarkTextEditor
        weak var textView: DroppableTextView?
        weak var scrollView: NSScrollView?
        var lastFormatID: UUID?
        var lastTabID: UUID?
        var lastFileKind: FileKind?
        var lastTheme: AppTheme?
        var isProgrammaticUpdate = false
        private var highlightWorkItem: DispatchWorkItem?

        init(_ parent: DarkTextEditor) {
            self.parent = parent
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
        }

        func cancelPendingHighlight() {
            highlightWorkItem?.cancel()
            highlightWorkItem = nil
        }

        func textDidChange(_ notification: Notification) {
            guard !isProgrammaticUpdate, let textView = textView else { return }
            parent.text = textView.string
            scheduleHighlight()
        }

        private func scheduleHighlight() {
            guard parent.fileKind.isCode else { return }
            highlightWorkItem?.cancel()
            let capturedTabID = parent.tabID
            let kind = parent.fileKind
            let theme = parent.theme
            let item = DispatchWorkItem { [weak self] in
                guard let self = self,
                      self.lastTabID == capturedTabID,
                      let textView = self.textView,
                      let ts = textView.textStorage else { return }
                let selected = textView.selectedRange()
                SyntaxHighlighter.apply(to: ts, fileKind: kind, theme: theme)
                let maxLoc = (textView.string as NSString).length
                textView.setSelectedRange(NSRange(location: min(selected.location, maxLoc), length: min(selected.length, max(0, maxLoc - selected.location))))
                textView.typingAttributes = SyntaxHighlighter.defaultTypingAttributes(theme: theme)
            }
            highlightWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: item)
        }

        @objc func boundsDidChange(_ notification: Notification) {
            guard !isProgrammaticUpdate,
                  let scrollView = scrollView,
                  let docView = scrollView.documentView else { return }
            let visibleHeight = scrollView.contentView.bounds.height
            let totalHeight = docView.bounds.height
            let maxOffset = max(totalHeight - visibleHeight, 1)
            let currentOffset = scrollView.contentView.bounds.origin.y
            let fraction = min(max(currentOffset / maxOffset, 0.0), 1.0)
            parent.onScroll(fraction)
        }

        func applyFormat(_ action: EditorFormatAction) {
            guard let textView = textView else { return }
            let range = textView.selectedRange()
            let nsText = textView.string as NSString
            let selected = nsText.substring(with: range)

            let replacement: String
            let cursorOffset: Int

            switch action {
            case .bold:
                replacement = "**\(selected.isEmpty ? "粗体" : selected)**"
                cursorOffset = selected.isEmpty ? 2 : replacement.count
            case .italic:
                replacement = "*\(selected.isEmpty ? "斜体" : selected)*"
                cursorOffset = selected.isEmpty ? 1 : replacement.count
            case .inlineCode:
                replacement = "`\(selected.isEmpty ? "code" : selected)`"
                cursorOffset = selected.isEmpty ? 1 : replacement.count
            case .link:
                replacement = "[\(selected.isEmpty ? "链接文本" : selected)](https://)"
                cursorOffset = replacement.count - 1
            case .heading:
                replacement = "## \(selected)"
                cursorOffset = replacement.count
            }

            if textView.shouldChangeText(in: range, replacementString: replacement) {
                textView.replaceCharacters(in: range, with: replacement)
                textView.didChangeText()
                textView.setSelectedRange(NSRange(location: range.location + cursorOffset, length: 0))
                parent.text = textView.string
            }
        }
    }
}
