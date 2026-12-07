import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?
    init(_ delegate: WKScriptMessageHandler) { self.delegate = delegate }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

private final class ZoomablePreviewWebView: WKWebView {
    var onZoomStep: ((Double) -> Void)?

    override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.contains(.command) && abs(event.scrollingDeltaY) > 0.1 {
            let step: Double = event.scrollingDeltaY > 0 ? 0.08 : -0.08
            onZoomStep?(step)
            return
        }
        super.scrollWheel(with: event)
    }

    override func magnify(with event: NSEvent) {
        if abs(event.magnification) > 0.002 {
            onZoomStep?(Double(event.magnification))
            return
        }
        super.magnify(with: event)
    }
}

struct MarkdownPreviewView: NSViewRepresentable {
    let tabID: UUID
    let markdown: String
    let fileKind: FileKind
    let theme: AppTheme
    let documentBaseURL: URL?
    let scrollFraction: Double
    let maxWidth: Double
    let previewZoom: Double
    let findQuery: String
    let findCurrentIndex: Int
    let findCaseSensitive: Bool
    let findJumpRequestID: UUID
    var outlineJumpHeadingIndex: Int = 0
    var outlineJumpRequestID: UUID = UUID()
    var exportPDFRequestID: UUID? = nil
    var exportHTMLRequestID: UUID? = nil
    var documentTitle: String = "Untitled"
    var onZoomStep: ((Double) -> Void)? = nil
    var onToast: ((String) -> Void)? = nil
    var onConsumeExport: (() -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.preferences.setValue(true, forKey: "developerExtrasEnabled")
        config.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
        let weakHandler = WeakScriptMessageHandler(context.coordinator)
        config.userContentController.add(weakHandler, name: "copyText")
        config.userContentController.add(weakHandler, name: "copyImage")
        config.userContentController.add(weakHandler, name: "saveSVG")

        let webView = ZoomablePreviewWebView(frame: .zero, configuration: config)
        webView.onZoomStep = onZoomStep
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        webView.pageZoom = CGFloat(previewZoom)

        context.coordinator.webView = webView
        context.coordinator.lastTabID = tabID
        context.coordinator.pendingMarkdown = markdown
        context.coordinator.pendingFileKind = fileKind
        context.coordinator.pendingTheme = theme
        context.coordinator.pendingMaxWidth = maxWidth
        context.coordinator.lastAppliedZoom = previewZoom
        context.coordinator.currentBaseURL = documentBaseURL
        context.coordinator.documentTitle = documentTitle
        context.coordinator.onToast = onToast
        context.coordinator.onConsumeExport = onConsumeExport
        context.coordinator.lastOutlineJumpID = outlineJumpRequestID
        if let pdfID = exportPDFRequestID {
            context.coordinator.lastExportPDFID = pdfID
            context.coordinator.pendingExportPDF = true
        }
        if let htmlID = exportHTMLRequestID {
            context.coordinator.lastExportHTMLID = htmlID
            context.coordinator.pendingExportHTML = true
        }
        webView.loadHTMLString(Self.resolvedHTMLTemplate, baseURL: documentBaseURL)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        if let zoomWebView = webView as? ZoomablePreviewWebView {
            zoomWebView.onZoomStep = onZoomStep
        }
        context.coordinator.documentTitle = documentTitle
        context.coordinator.onToast = onToast
        context.coordinator.onConsumeExport = onConsumeExport
        context.coordinator.updateBaseURLIfNeeded(documentBaseURL, template: Self.resolvedHTMLTemplate)
        context.coordinator.updateTheme(theme)
        context.coordinator.updateContent(markdown, kind: fileKind, tabID: tabID)
        context.coordinator.updateScroll(scrollFraction)
        context.coordinator.updateMaxWidth(maxWidth)
        context.coordinator.updateZoom(previewZoom)
        context.coordinator.updateFind(query: findQuery, index: findCurrentIndex, caseSensitive: findCaseSensitive, jumpID: findJumpRequestID)
        context.coordinator.updateOutlineJump(index: outlineJumpHeadingIndex, jumpID: outlineJumpRequestID)
        context.coordinator.updateExports(pdfID: exportPDFRequestID, htmlID: exportHTMLRequestID)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        weak var webView: WKWebView?
        var isLoaded = false
        var currentBaseURL: URL?
        var lastTabID: UUID?
        var documentTitle: String = "Untitled"
        var onToast: ((String) -> Void)?
        var onConsumeExport: (() -> Void)?
        var pendingMarkdown: String = ""
        var pendingFileKind: FileKind = .markdown
        var pendingTheme: AppTheme = .dark
        var pendingMaxWidth: Double = 0
        private var lastRenderedMarkdown: String = ""
        private var lastRenderedKind: FileKind?
        private var lastAppliedTheme: AppTheme?
        private var lastScrollFraction: Double = -1
        private var lastAppliedMaxWidth: Double = -1
        private var debounceWorkItem: DispatchWorkItem?
        var lastOutlineJumpID: UUID?
        var lastExportPDFID: UUID?
        var lastExportHTMLID: UUID?
        var pendingExportPDF: Bool = false
        var pendingExportHTML: Bool = false

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "copyText", let text = message.body as? String {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                onToast?("已复制到剪贴板")
            } else if message.name == "copyImage", let base64 = message.body as? String, let data = Data(base64Encoded: base64) {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setData(data, forType: .png)
                if let img = NSImage(data: data) {
                    pb.writeObjects([img])
                }
                onToast?("已复制高清图表到剪贴板")
            } else if message.name == "saveSVG", let dict = message.body as? [String: Any], let svg = dict["svg"] as? String {
                let defaultName = (dict["name"] as? String) ?? "diagram.svg"
                DispatchQueue.main.async { [weak self] in
                    let panel = NSSavePanel()
                    panel.title = "导出 SVG 图表"
                    panel.allowedContentTypes = [.svg]
                    panel.nameFieldStringValue = defaultName
                    panel.canCreateDirectories = true
                    if panel.runModal() == .OK, let url = panel.url {
                        do {
                            try svg.write(to: url, atomically: true, encoding: .utf8)
                            self?.onToast?("已导出 SVG：\(url.lastPathComponent)")
                        } catch {
                            self?.onToast?("导出 SVG 失败：\(error.localizedDescription)")
                        }
                    }
                }
            }
        }

        func updateBaseURLIfNeeded(_ newBaseURL: URL?, template: String) {
            guard newBaseURL != currentBaseURL, let webView = webView else { return }
            currentBaseURL = newBaseURL
            isLoaded = false
            lastRenderedMarkdown = ""
            lastAppliedTheme = nil
            lastAppliedMaxWidth = -1
            lastScrollFraction = -1
            webView.loadHTMLString(template, baseURL: newBaseURL)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            applyThemeNow(pendingTheme)
            applyMaxWidthNow(pendingMaxWidth)
            renderNow(pendingMarkdown, kind: pendingFileKind)
            if pendingExportPDF || pendingExportHTML {
                let runPDF = pendingExportPDF
                let runHTML = pendingExportHTML
                pendingExportPDF = false
                pendingExportHTML = false
                DispatchQueue.main.async { [weak self] in
                    self?.onConsumeExport?()
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self, weak webView] in
                    guard let self = self, let webView = webView else { return }
                    if runPDF { self.exportPDF(from: webView) }
                    if runHTML { self.exportHTML(from: webView) }
                }
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            if navigationAction.navigationType == .linkActivated,
               let url = navigationAction.request.url {
                NSWorkspace.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func updateContent(_ text: String, kind: FileKind, tabID: UUID) {
            let tabChanged = (lastTabID != tabID)
            lastTabID = tabID
            pendingMarkdown = text
            pendingFileKind = kind
            guard isLoaded else { return }
            if !tabChanged && text == lastRenderedMarkdown && kind == lastRenderedKind { return }

            debounceWorkItem?.cancel()
            if tabChanged {
                lastScrollFraction = -1
                renderNow(text, kind: kind)
                webView?.evaluateJavaScript("window.scrollTo(0, 0);", completionHandler: nil)
                return
            }
            let item = DispatchWorkItem { [weak self] in
                self?.renderNow(text, kind: kind)
            }
            debounceWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: item)
        }

        private func renderNow(_ text: String, kind: FileKind) {
            guard isLoaded, let webView = webView else { return }
            lastRenderedMarkdown = text
            lastRenderedKind = kind
            let base64 = Data(text.utf8).base64EncodedString()
            switch kind {
            case .markdown:
                webView.evaluateJavaScript("window.updateContent('\(base64)', 'markdown', '');", completionHandler: nil)
            case .code(let lang):
                let escapedLang = lang.replacingOccurrences(of: "'", with: "")
                webView.evaluateJavaScript("window.updateContent('\(base64)', 'code', '\(escapedLang)');", completionHandler: nil)
            case .image, .pdf:
                break
            }
        }

        func updateScroll(_ fraction: Double) {
            guard isLoaded, let webView = webView else { return }
            if abs(fraction - lastScrollFraction) < 0.004 { return }
            lastScrollFraction = fraction
            webView.evaluateJavaScript("window.syncScroll(\(fraction));", completionHandler: nil)
        }

        func updateMaxWidth(_ width: Double) {
            pendingMaxWidth = width
            guard isLoaded else { return }
            if abs(width - lastAppliedMaxWidth) < 0.5 { return }
            applyMaxWidthNow(width)
        }

        private func applyMaxWidthNow(_ width: Double) {
            guard isLoaded, let webView = webView else { return }
            lastAppliedMaxWidth = width
            webView.evaluateJavaScript("window.setPreviewWidth(\(width));", completionHandler: nil)
        }

        func updateTheme(_ theme: AppTheme) {
            pendingTheme = theme
            guard isLoaded, theme != lastAppliedTheme else { return }
            applyThemeNow(theme)
        }

        private func applyThemeNow(_ theme: AppTheme) {
            guard isLoaded, let webView = webView else { return }
            lastAppliedTheme = theme
            webView.evaluateJavaScript("window.setTheme('\(theme.rawValue)');", completionHandler: nil)
        }

        var lastAppliedZoom: Double = -1

        func updateZoom(_ zoom: Double) {
            guard let webView = webView else { return }
            if abs(zoom - lastAppliedZoom) < 0.005 { return }
            lastAppliedZoom = zoom
            webView.pageZoom = CGFloat(zoom)
        }

        private var lastFindQuery: String = ""
        private var lastFindIndex: Int = -1
        private var lastFindCase: Bool = false
        private var lastFindJumpID: UUID?

        func updateFind(query: String, index: Int, caseSensitive: Bool, jumpID: UUID) {
            guard isLoaded, let webView = webView else { return }
            if query == lastFindQuery && index == lastFindIndex && caseSensitive == lastFindCase && jumpID == lastFindJumpID { return }
            lastFindQuery = query
            lastFindIndex = index
            lastFindCase = caseSensitive
            lastFindJumpID = jumpID
            let b64 = Data(query.utf8).base64EncodedString()
            webView.evaluateJavaScript("window.findInPreview('\(b64)', \(index), \(caseSensitive ? "true" : "false"));", completionHandler: nil)
        }

        func updateOutlineJump(index: Int, jumpID: UUID) {
            guard isLoaded, let webView = webView else { return }
            guard jumpID != lastOutlineJumpID else { return }
            lastOutlineJumpID = jumpID
            webView.evaluateJavaScript("window.scrollToHeading(\(index));", completionHandler: nil)
        }

        func updateExports(pdfID: UUID?, htmlID: UUID?) {
            var consumed = false
            if let pdfID = pdfID, pdfID != lastExportPDFID {
                lastExportPDFID = pdfID
                if isLoaded, let webView = webView {
                    consumed = true
                    exportPDF(from: webView)
                } else {
                    pendingExportPDF = true
                }
            }
            if let htmlID = htmlID, htmlID != lastExportHTMLID {
                lastExportHTMLID = htmlID
                if isLoaded, let webView = webView {
                    consumed = true
                    exportHTML(from: webView)
                } else {
                    pendingExportHTML = true
                }
            }
            if consumed {
                DispatchQueue.main.async { [weak self] in
                    self?.onConsumeExport?()
                }
            }
        }

        private var exportBaseName: String {
            let raw = (documentTitle as NSString).deletingPathExtension
            return raw.isEmpty ? "KView_Export" : raw
        }

        private func exportPDF(from webView: WKWebView) {
            let config = WKPDFConfiguration()
            webView.createPDF(configuration: config) { [weak self] result in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    switch result {
                    case .success(let data):
                        let panel = NSSavePanel()
                        panel.title = "导出为 PDF"
                        panel.allowedContentTypes = [.pdf]
                        panel.nameFieldStringValue = "\(self.exportBaseName).pdf"
                        panel.canCreateDirectories = true
                        if panel.runModal() == .OK, let url = panel.url {
                            do {
                                try data.write(to: url, options: .atomic)
                                self.onToast?("已导出 PDF：\(url.lastPathComponent)")
                            } catch {
                                self.onToast?("导出 PDF 失败：\(error.localizedDescription)")
                            }
                        }
                    case .failure(let err):
                        self.onToast?("生成 PDF 失败：\(err.localizedDescription)")
                    }
                }
            }
        }

        private func exportHTML(from webView: WKWebView) {
            let escapedTitle = exportBaseName
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "'", with: "\\'")
            webView.evaluateJavaScript("window.getExportableHTML('\(escapedTitle)');") { [weak self] value, error in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    if let error = error {
                        self.onToast?("生成 HTML 失败：\(error.localizedDescription)")
                        return
                    }
                    guard let html = value as? String, !html.isEmpty else { return }
                    let panel = NSSavePanel()
                    panel.title = "导出为独立 HTML"
                    panel.allowedContentTypes = [.html]
                    panel.nameFieldStringValue = "\(self.exportBaseName).html"
                    panel.canCreateDirectories = true
                    if panel.runModal() == .OK, let url = panel.url {
                        do {
                            try html.write(to: url, atomically: true, encoding: .utf8)
                            self.onToast?("已导出 HTML：\(url.lastPathComponent)")
                        } catch {
                            self.onToast?("导出 HTML 失败：\(error.localizedDescription)")
                        }
                    }
                }
            }
        }
    }

    private static let resolvedHTMLTemplate: String = htmlTemplate.replacingOccurrences(
        of: "__DIAGRAM_RENDERERS_SCRIPT__",
        with: DiagramRenderers.script
    )

    private static let htmlTemplate: String = #"""
    <!DOCTYPE html>
    <html lang="zh-CN">
    <head>
    <meta charset="UTF-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0" />
    <style>
      :root, html[data-theme="dark"] {
        color-scheme: dark;
        --bg: #262A32;
        --surface: #2E333D;
        --border: #3B4252;
        --subtle-border: rgba(255,255,255,0.08);
        --text: #DCE1EC;
        --heading: #F1F4FA;
        --strong: #F5F7FC;
        --muted: #939CAE;
        --accent: #6FA6FF;
        --quote-bg: rgba(111, 166, 255, 0.09);
        --quote-text: #C4CCDE;
        --inline-code-bg: rgba(255, 255, 255, 0.09);
        --inline-code-text: #E9C182;
        --code-bg: #1E222A;
        --code-header: #232730;
        --code-text: #DCE1EC;
        --table-stripe: rgba(255, 255, 255, 0.025);
        --uml-bg: #1F232B;
        --tok-kw: #C678DD;
        --tok-str: #98C379;
        --tok-com: #7A8396;
        --tok-num: #D19A66;
        --tok-type: #E5C07B;
        --tok-fn: #61AFEF;
        --tok-prop: #56B6C2;
        --tok-tag: #E06C75;
      }
      html[data-theme="light"] {
        color-scheme: light;
        --bg: #FCFCFE;
        --surface: #F3F5F9;
        --border: #DFE4EE;
        --subtle-border: rgba(15, 23, 42, 0.08);
        --text: #242936;
        --heading: #111622;
        --strong: #0F141F;
        --muted: #6B7280;
        --accent: #2563EB;
        --quote-bg: rgba(37, 99, 235, 0.06);
        --quote-text: #475569;
        --inline-code-bg: rgba(15, 23, 42, 0.065);
        --inline-code-text: #B45309;
        --code-bg: #F4F6FA;
        --code-header: #ECEFF5;
        --code-text: #242936;
        --table-stripe: rgba(15, 23, 42, 0.02);
        --uml-bg: #F6F8FC;
        --tok-kw: #9A34A8;
        --tok-str: #1B7F37;
        --tok-com: #8A94A6;
        --tok-num: #B45309;
        --tok-type: #9A6700;
        --tok-fn: #1D63D2;
        --tok-prop: #0E7490;
        --tok-tag: #CF222E;
      }
      * { box-sizing: border-box; }
      html, body {
        margin: 0;
        padding: 0;
        background: var(--bg);
        color: var(--text);
        font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", "Hiragino Sans GB", sans-serif;
        font-size: 14.5px;
        line-height: 1.75;
        -webkit-font-smoothing: antialiased;
      }
      #content {
        max-width: none;
        margin: 0 auto;
        padding: 28px 36px 72px;
        word-wrap: break-word;
      }
      h1, h2, h3, h4, h5, h6 {
        color: var(--heading);
        font-weight: 600;
        line-height: 1.35;
        margin: 1.4em 0 0.65em;
        border-radius: 6px;
        transition: background-color 0.35s ease;
      }
      .heading-flash {
        background-color: rgba(111, 166, 255, 0.22);
      }
      h1 { font-size: 1.85em; padding-bottom: 0.35em; border-bottom: 1px solid var(--border); margin-top: 0.2em; }
      h2 { font-size: 1.42em; padding-bottom: 0.25em; border-bottom: 1px solid var(--subtle-border); }
      h3 { font-size: 1.18em; }
      p { margin: 0.75em 0; }
      a { color: var(--accent); text-decoration: none; }
      a:hover { text-decoration: underline; }
      strong { color: var(--strong); font-weight: 600; }
      em { color: var(--text); }
      del { color: var(--muted); }
      hr { border: none; border-top: 1px solid var(--border); margin: 1.8em 0; }
      blockquote {
        margin: 1em 0;
        padding: 10px 16px;
        border-left: 3px solid var(--accent);
        background: var(--quote-bg);
        border-radius: 0 8px 8px 0;
        color: var(--quote-text);
      }
      blockquote p { margin: 0.25em 0; }
      ul, ol { padding-left: 1.6em; margin: 0.7em 0; }
      li { margin: 0.32em 0; }
      li.task-item { list-style: none; margin-left: -1.3em; display: flex; align-items: baseline; gap: 8px; }
      li.task-item input[type="checkbox"] { accent-color: var(--accent); transform: translateY(1px); pointer-events: none; }
      code {
        font-family: "SF Mono", Menlo, Monaco, Consolas, monospace;
        font-size: 0.88em;
        background: var(--inline-code-bg);
        color: var(--inline-code-text);
        padding: 2px 6px;
        border-radius: 5px;
      }
      pre {
        position: relative;
        background: var(--code-bg);
        border: 1px solid var(--border);
        border-radius: 10px;
        padding: 14px 16px;
        overflow-x: auto;
        margin: 1.1em 0;
        line-height: 1.6;
      }
      pre .lang-badge {
        position: absolute;
        top: 8px;
        right: 12px;
        font-family: "SF Mono", Menlo, monospace;
        font-size: 11px;
        color: var(--muted);
        text-transform: lowercase;
        user-select: none;
        transition: opacity 0.14s ease;
      }
      pre:hover .lang-badge { opacity: 0; }
      pre .code-copy-btn {
        position: absolute;
        top: 6px;
        right: 8px;
        background: var(--surface);
        color: var(--text);
        border: 1px solid var(--border);
        border-radius: 5px;
        padding: 2px 8px;
        font-size: 11px;
        font-family: -apple-system, BlinkMacSystemFont, sans-serif;
        cursor: pointer;
        opacity: 0;
        transition: opacity 0.14s ease, border-color 0.14s ease, color 0.14s ease;
      }
      pre:hover .code-copy-btn { opacity: 0.95; }
      pre .code-copy-btn:hover { border-color: var(--accent); color: var(--accent); }
      pre code {
        background: transparent;
        color: var(--code-text);
        padding: 0;
        border-radius: 0;
        font-size: 13px;
      }
      .code-file-view {
        background: var(--code-bg);
        border: 1px solid var(--border);
        border-radius: 10px;
        overflow: hidden;
      }
      .code-file-header {
        display: flex;
        align-items: center;
        justify-content: space-between;
        padding: 8px 14px;
        background: var(--code-header);
        border-bottom: 1px solid var(--border);
        font-family: "SF Mono", Menlo, monospace;
        font-size: 11.5px;
        color: var(--muted);
      }
      .code-file-body {
        position: relative;
        overflow-x: auto;
        padding: 12px 0;
        font-family: "SF Mono", Menlo, Monaco, Consolas, monospace;
        font-size: 13px;
        line-height: 1.65;
      }
      .code-line { display: flex; align-items: baseline; padding: 0 16px 0 0; }
      .code-line:hover { background: var(--table-stripe); }
      .code-line.code-has-pair { cursor: pointer; }
      .code-line.code-pair-head, .code-line.code-pair-tail {
        background: rgba(111, 166, 255, 0.16);
        box-shadow: inset 2px 0 0 var(--accent);
      }
      html[data-theme="light"] .code-line.code-pair-head,
      html[data-theme="light"] .code-line.code-pair-tail {
        background: rgba(37, 99, 235, 0.10);
      }
      .code-pair-guide {
        position: absolute;
        width: 0;
        border-left: 1.5px dashed var(--accent);
        pointer-events: none;
        z-index: 2;
      }
      .pair-jump-pill {
        display: inline-flex;
        align-items: center;
        margin-left: 10px;
        padding: 0 7px;
        border-radius: 999px;
        font-size: 10.5px;
        line-height: 1.55;
        font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif;
        background: rgba(111, 166, 255, 0.18);
        color: var(--accent);
        border: 1px solid rgba(111, 166, 255, 0.42);
        cursor: pointer;
        user-select: none;
        white-space: nowrap;
      }
      .pair-jump-pill:hover { background: rgba(111, 166, 255, 0.30); }
      .line-num {
        width: 52px; min-width: 52px; padding-right: 14px;
        text-align: right; color: var(--muted); opacity: 0.65; user-select: none;
      }
      .line-code { white-space: pre; color: var(--code-text); }
      .uml-box {
        background: var(--uml-bg);
        border: 1px solid var(--border);
        border-radius: 12px;
        padding: 12px 16px 18px;
        margin: 1.2em 0;
        text-align: center;
      }
      .uml-box-header {
        display: flex;
        align-items: center;
        justify-content: space-between;
        margin-bottom: 10px;
        min-height: 22px;
      }
      .uml-svg-stage {
        overflow: auto;
        max-width: 100%;
      }
      .uml-box svg {
        max-width: 100%;
        height: auto;
        display: block;
        margin: 0 auto;
      }
      .uml-badge {
        display: inline-block;
        font-family: "SF Mono", Menlo, monospace;
        font-size: 10.5px;
        color: var(--muted);
        letter-spacing: 0.04em;
      }
      .uml-zoom-bar {
        display: inline-flex;
        align-items: center;
        gap: 3px;
        opacity: 0.55;
        transition: opacity 0.14s ease;
      }
      .uml-box:hover .uml-zoom-bar { opacity: 1; }
      .uml-zbtn {
        background: var(--surface);
        color: var(--text);
        border: 1px solid var(--border);
        border-radius: 5px;
        padding: 1px 6px;
        font-size: 11px;
        line-height: 1.5;
        cursor: pointer;
        font-family: -apple-system, BlinkMacSystemFont, sans-serif;
      }
      .uml-zbtn:hover { border-color: var(--accent); color: var(--accent); }
      .uml-zval {
        font-family: "SF Mono", Menlo, monospace;
        font-size: 10.5px;
        color: var(--muted);
        min-width: 34px;
        text-align: center;
        cursor: pointer;
        user-select: none;
      }
      .uml-zval:hover { color: var(--accent); }
      html[data-theme="light"] .uml-box svg rect[fill="#1C1F2B"],
      html[data-theme="light"] .uml-box svg rect[fill="#1B1D26"],
      html[data-theme="light"] .uml-box svg rect[fill="#1E212E"],
      html[data-theme="light"] .uml-box svg polygon[fill="#1E212E"] {
        fill: #FFFFFF;
        stroke: #CBD5E1;
      }
      html[data-theme="light"] .uml-box svg path[fill="#232736"] { fill: #EEF2F8; }
      html[data-theme="light"] .uml-box svg rect[fill="#1B1D27"],
      html[data-theme="light"] .uml-box svg rect[fill="#1C1E28"] {
        fill: #FFFFFF;
        stroke: #CBD5E1;
      }
      html[data-theme="light"] .uml-box svg rect[stroke-dasharray="5 4"] {
        fill: #2563EB;
        fill-opacity: 0.045;
        stroke: #94A3B8;
      }
      html[data-theme="light"] .uml-box svg text[fill="#E6E9F4"],
      html[data-theme="light"] .uml-box svg text[fill="#EEF0F8"] { fill: #1E293B; }
      html[data-theme="light"] .uml-box svg text[fill="#C8CDD9"],
      html[data-theme="light"] .uml-box svg text[fill="#B7C5E8"],
      html[data-theme="light"] .uml-box svg text[fill="#A9B1D6"],
      html[data-theme="light"] .uml-box svg text[fill="#B6C2E8"],
      html[data-theme="light"] .uml-box svg text[fill="#8B96B8"] { fill: #475569; }
      html[data-theme="light"] .uml-box svg line { stroke: #CBD5E1; }
      table {
        width: 100%;
        border-collapse: collapse;
        margin: 1.2em 0;
        font-size: 0.94em;
        border-radius: 8px;
        overflow: hidden;
      }
      th, td { border: 1px solid var(--border); padding: 8px 12px; text-align: left; }
      th { background: var(--surface); color: var(--heading); font-weight: 600; }
      tr:nth-child(even) td { background: var(--table-stripe); }
      img { max-width: 100%; border-radius: 8px; margin: 0.6em 0; }
      .empty-hint { color: var(--muted); font-size: 13.5px; text-align: center; padding: 64px 0; }
      .tok-kw { color: var(--tok-kw); }
      .tok-str { color: var(--tok-str); }
      .tok-com { color: var(--tok-com); font-style: italic; }
      .tok-num { color: var(--tok-num); }
      .tok-type { color: var(--tok-type); }
      .tok-fn { color: var(--tok-fn); }
      .tok-prop { color: var(--tok-prop); }
      .tok-tag { color: var(--tok-tag); }
      /* Interactive JSON & XML Tree Viewer */
      .tree-shell {
        background: var(--code-bg);
        border: 1px solid var(--border);
        border-radius: 10px;
        overflow: hidden;
        font-family: "SF Mono", Menlo, Monaco, Consolas, monospace;
        font-size: 13px;
      }
      .tree-toolbar {
        display: flex;
        align-items: center;
        gap: 8px;
        padding: 8px 12px;
        background: var(--code-header);
        border-bottom: 1px solid var(--border);
        flex-wrap: wrap;
      }
      .tree-title {
        font-size: 11.5px;
        font-weight: 600;
        color: var(--accent);
        margin-right: 4px;
      }
      .tree-btn {
        background: var(--surface);
        color: var(--text);
        border: 1px solid var(--border);
        border-radius: 6px;
        padding: 3px 9px;
        font-size: 11.5px;
        cursor: pointer;
        font-family: -apple-system, BlinkMacSystemFont, sans-serif;
      }
      .tree-btn:hover { border-color: var(--accent); color: var(--accent); }
      .tree-search {
        margin-left: auto;
        background: var(--bg);
        color: var(--text);
        border: 1px solid var(--border);
        border-radius: 6px;
        padding: 3px 9px;
        font-size: 11.5px;
        width: 180px;
        outline: none;
      }
      .tree-search:focus { border-color: var(--accent); }
      .tree-body {
        padding: 12px 14px 18px;
        overflow-x: auto;
        line-height: 1.72;
      }
      .tree-node { position: relative; }
      .tree-children {
        margin-left: 18px;
        padding-left: 12px;
        border-left: 1px dashed var(--border);
        transition: border-color 0.12s ease;
      }
      .tree-node.collapsed > .tree-children { display: none; }
      .tree-node.collapsed > .tree-row .tree-ellipsis { display: inline; }
      .tree-node.collapsed > .tree-row > .tree-count { display: none; }
      .tree-node:not(.collapsed) > .tree-row .tree-ellipsis { display: none; }
      .tree-row {
        display: flex;
        align-items: baseline;
        gap: 4px;
        padding: 1px 4px;
        border-radius: 5px;
        white-space: nowrap;
      }
      .tree-row:hover { background: var(--table-stripe); }
      .tree-row.tree-head, .tree-row.tree-tail { cursor: pointer; }
      .tree-node.pair-active > .tree-row.tree-head,
      .tree-node.pair-active > .tree-children > .tree-row.tree-tail {
        background: rgba(111, 166, 255, 0.17);
        box-shadow: inset 2px 0 0 var(--accent);
      }
      html[data-theme="light"] .tree-node.pair-active > .tree-row.tree-head,
      html[data-theme="light"] .tree-node.pair-active > .tree-children > .tree-row.tree-tail {
        background: rgba(37, 99, 235, 0.10);
      }
      .tree-node.pair-active > .tree-row.tree-head .tree-brace,
      .tree-node.pair-active > .tree-children > .tree-row.tree-tail .tree-brace {
        color: var(--accent);
        font-weight: 700;
      }
      .tree-node.pair-active > .tree-children {
        border-left: 1.5px dashed var(--accent);
      }
      .tree-node:not(.pair-active) > .tree-children > .tree-row.tree-tail .pair-jump-pill {
        display: none;
      }
      .tree-row.match-hit { background: rgba(230, 184, 64, 0.22); }
      .tree-row.match-active { background: rgba(242, 143, 51, 0.45); outline: 1px solid rgba(242, 143, 51, 0.85); }
      mark.preview-hit { background: rgba(230, 184, 64, 0.28); color: inherit; border-radius: 3px; padding: 0 1px; }
      mark.preview-hit.preview-active { background: rgba(242, 143, 51, 0.62); color: #fff; }
      .tree-nav-count { font-size: 11px; color: var(--muted); min-width: 38px; text-align: center; }
      .tree-toggle {
        display: inline-block;
        width: 15px;
        color: var(--muted);
        cursor: pointer;
        user-select: none;
        text-align: center;
        transition: transform 0.12s ease;
      }
      .tree-node.collapsed > .tree-row .tree-toggle { transform: rotate(-90deg); }
      .tree-leaf-spacer { display: inline-block; width: 15px; }
      .tree-count {
        color: var(--muted);
        font-size: 11px;
        margin: 0 4px;
      }
      .tree-path-btn {
        opacity: 0;
        margin-left: 8px;
        font-size: 10.5px;
        color: var(--muted);
        cursor: pointer;
        user-select: none;
      }
      .tree-row:hover .tree-path-btn { opacity: 0.85; }
      .tree-path-btn:hover { color: var(--accent); opacity: 1; }
      .tree-error {
        padding: 12px 14px;
        background: rgba(224, 108, 117, 0.12);
        border-bottom: 1px solid rgba(224, 108, 117, 0.35);
        color: #E06C75;
        font-size: 12px;
      }
    </style>
    </head>
    <body>
    <article id="content"></article>
    <script>
      function escapeHtml(str) {
        return str
          .replace(/&/g, "&amp;")
          .replace(/</g, "&lt;")
          .replace(/>/g, "&gt;")
          .replace(/"/g, "&quot;");
      }

      function measureTextUnits(str) {
        let len = 0;
        for (const ch of str) len += ch.charCodeAt(0) > 255 ? 1.85 : 1;
        return len;
      }

      function highlightCode(rawCode, lang) {
        const l = (lang || "").toLowerCase().trim();
        let code = escapeHtml(rawCode);
        if (!l || l === "text" || l === "txt" || l === "log") return code;

        const tokens = [];
        function stash(html) {
          const id = tokens.length;
          tokens.push(html);
          return `\u0000\u0002kvt_${id}_\u0003\u0000`;
        }

        if (["python", "py", "bash", "sh", "zsh", "shell", "command", "yaml", "yml", "toml", "ini", "conf", "env", "rb", "ruby"].includes(l)) {
          code = code.replace(/(#[^\n]*)/g, m => stash(`<span class="tok-com">${m}</span>`));
        } else if (["html", "htm", "xml", "svg"].includes(l)) {
          code = code.replace(/(&lt;!--[\s\S]*?--&gt;)/g, m => stash(`<span class="tok-com">${m}</span>`));
        } else if (l === "sql") {
          code = code.replace(/(--[^\n]*|\/\*[\s\S]*?\*\/)/g, m => stash(`<span class="tok-com">${m}</span>`));
        } else {
          code = code.replace(/(\/\*[\s\S]*?\*\/|\/\/[^\n]*)/g, m => stash(`<span class="tok-com">${m}</span>`));
        }

        code = code.replace(/(&quot;(?:\\.|[^&]|&(?!quot;))*?&quot;|'(?:\\.|[^'])*?'|`(?:\\.|[^`])*?`)/g, m => {
          return stash(`<span class="tok-str">${m}</span>`);
        });

        if (["html", "htm", "xml", "svg", "vue", "svelte"].includes(l)) {
          code = code.replace(/(&lt;\/?)([A-Za-z][A-Za-z0-9:-]*)/g, '$1<span class="tok-tag">$2</span>');
          code = code.replace(/\b([a-zA-Z-:]+)(?==)/g, '<span class="tok-prop">$1</span>');
          return code.replace(/\u0000\u0002kvt_(\d+)_\u0003\u0000/g, (_, idx) => tokens[Number(idx)]);
        }

        if (["yaml", "yml", "toml", "ini", "conf", "env"].includes(l)) {
          code = code.replace(/^(\s*)([A-Za-z0-9_.-]+)(\s*[:=])/gm, '$1<span class="tok-prop">$2</span>$3');
          code = code.replace(/\b(true|false|null|yes|no)\b/gi, '<span class="tok-kw">$1</span>');
          code = code.replace(/\b(\d+(?:\.\d+)?)\b/g, '<span class="tok-num">$1</span>');
          return code.replace(/\u0000\u0002kvt_(\d+)_\u0003\u0000/g, (_, idx) => tokens[Number(idx)]);
        }

        const kwMap = {
          swift: "import|struct|class|enum|protocol|extension|func|var|let|if|else|guard|return|switch|case|default|for|in|while|do|try|catch|throw|throws|async|await|public|private|internal|fileprivate|final|static|override|init|self|Self|true|false|nil|some|weak|mutating|actor|typealias",
          python: "import|from|as|def|class|return|if|elif|else|for|in|while|try|except|finally|with|lambda|yield|pass|break|continue|True|False|None|and|or|not|is|async|await|global|nonlocal",
          js: "import|export|from|default|const|let|var|function|class|extends|return|if|else|switch|case|for|of|in|while|try|catch|finally|new|this|true|false|null|undefined|async|await|typeof|instanceof",
          ts: "import|export|from|default|const|let|var|function|class|interface|type|enum|extends|implements|return|if|else|switch|case|for|of|in|while|try|catch|finally|new|this|true|false|null|undefined|async|await|readonly|public|private|protected|keyof|as",
          java: "package|import|public|private|protected|class|interface|enum|extends|implements|static|final|void|return|if|else|switch|case|default|for|while|do|try|catch|finally|throw|throws|new|this|super|true|false|null|int|long|double|boolean|char",
          kotlin: "package|import|class|interface|object|data|sealed|enum|fun|val|var|if|else|when|for|in|while|return|try|catch|finally|throw|true|false|null|private|public|internal|override|companion|suspend",
          c: "include|define|ifdef|endif|struct|union|enum|typedef|const|static|extern|void|int|long|short|char|float|double|unsigned|signed|bool|return|if|else|switch|case|default|for|while|do|break|continue|sizeof|NULL|true|false|class|namespace|template|typename|public|private|protected|virtual|override|auto|nullptr",
          rust: "use|mod|pub|fn|struct|enum|impl|trait|let|mut|const|if|else|match|for|in|while|loop|return|async|await|true|false|self|Self|where|crate|super",
          go: "package|import|func|type|struct|interface|var|const|if|else|switch|case|default|for|range|return|go|defer|chan|map|select|true|false|nil",
          ruby: "def|end|class|module|if|elsif|else|unless|case|when|while|until|for|do|return|yield|begin|rescue|ensure|true|false|nil|require|include|attr_accessor",
          php: "function|class|interface|trait|extends|implements|public|private|protected|static|return|if|elseif|else|switch|case|foreach|for|while|try|catch|new|true|false|null|echo|use|namespace",
          bash: "if|then|else|elif|fi|for|do|done|while|case|esac|function|export|local|return|echo|cd|ls|rm|cp|mv|mkdir|grep|awk|sed|set|exit",
          sql: "SELECT|FROM|WHERE|INSERT|INTO|VALUES|UPDATE|SET|DELETE|CREATE|TABLE|ALTER|DROP|JOIN|LEFT|RIGHT|INNER|OUTER|ON|GROUP|BY|ORDER|HAVING|LIMIT|AS|AND|OR|NOT|NULL|DISTINCT|PRIMARY|KEY|INDEX",
          css: "display|position|color|background|margin|padding|border|font-size|font-family|flex|grid|width|height|align-items|justify-content|gap|border-radius|overflow|z-index|opacity|transition|transform"
        };
        const alias = {
          py: "python", javascript: "js", jsx: "js", mjs: "js", cjs: "js",
          typescript: "ts", tsx: "ts", sh: "bash", zsh: "bash", shell: "bash", command: "bash",
          rs: "rust", kt: "kotlin", kts: "kotlin", cpp: "c", cc: "c", cxx: "c", h: "c", hpp: "c", m: "c", mm: "c",
          rb: "ruby", scss: "css", less: "css"
        };
        const key = alias[l] || l;

        if (key === "json") {
          code = code.replace(/(\u0000\u0002kvt_\d+_\u0003\u0000)(\s*:)/g, (m, tok, colon) => {
            const idx = Number(tok.replace(/\u0000\u0002kvt_|_\u0003\u0000/g, ""));
            tokens[idx] = tokens[idx].replace('tok-str', 'tok-prop');
            return tok + colon;
          });
          code = code.replace(/\b(true|false|null)\b/g, '<span class="tok-kw">$1</span>');
          code = code.replace(/\b(-?\d+(?:\.\d+)?)\b/g, '<span class="tok-num">$1</span>');
        } else {
          if (kwMap[key]) {
            const flags = key === "sql" ? "gi" : "g";
            const kwRegex = new RegExp(`\\b(${kwMap[key]})\\b`, flags);
            code = code.replace(kwRegex, '<span class="tok-kw">$1</span>');
          }
          code = code.replace(/\b(\d+(?:\.\d+)?)\b/g, '<span class="tok-num">$1</span>');
          code = code.replace(/\b([A-Z][A-Za-z0-9_]+)\b/g, '<span class="tok-type">$1</span>');
          code = code.replace(/\b([a-z_][A-Za-z0-9_]*)(?=\s*\()/g, '<span class="tok-fn">$1</span>');
        }

        return code.replace(/\u0000\u0002kvt_(\d+)_\u0003\u0000/g, (_, idx) => tokens[Number(idx)]);
      }

      __DIAGRAM_RENDERERS_SCRIPT__

      // ===== 1. Offline Mermaid Flowchart Renderer (graph / flowchart + subgraph) =====
      function renderMermaidFlowchart(rawCode, badgeLabel) {
        const lines = rawCode.replace(/\r\n/g, "\n").split("\n");
        let dir = "TB";
        const nodes = new Map();
        const edges = [];
        const subgraphs = [];
        const sgStack = [];
        const classDefs = new Map();
        const nodeStyles = new Map();
        const nodeClassRefs = [];
        const linkStyles = new Map();

        function ensureNode(id, label, shape) {
          const cleanId = id.trim();
          if (!cleanId) return null;
          if (!nodes.has(cleanId)) {
            nodes.set(cleanId, {
              id: cleanId,
              label: label || cleanId,
              shape: shape || "rect",
              subgraph: sgStack.length > 0 ? sgStack[sgStack.length - 1] : null
            });
          } else {
            const n = nodes.get(cleanId);
            if (label && n.label === n.id) n.label = label;
            if (shape && n.shape === "rect") n.shape = shape;
          }
          return nodes.get(cleanId);
        }

        function parseNodeToken(tok) {
          let t = tok.trim();
          let inlineClass = "";
          const clsM = t.match(/:::([A-Za-z0-9_-]+)$/);
          if (clsM) { inlineClass = clsM[1]; t = t.slice(0, clsM.index).trim(); }
          let m, node = null;
          if ((m = t.match(/^([A-Za-z0-9_.\u4e00-\u9fff-]+)\s*\(\[([\s\S]+?)\]\)$/))) {
            node = ensureNode(m[1], m[2].trim().replace(/^"|"$/g, ""), "pill");
          } else if ((m = t.match(/^([A-Za-z0-9_.\u4e00-\u9fff-]+)\s*\(\(([\s\S]+?)\)\)$/))) {
            node = ensureNode(m[1], m[2].trim().replace(/^"|"$/g, ""), "circle");
          } else if ((m = t.match(/^([A-Za-z0-9_.\u4e00-\u9fff-]+)\s*\[([\s\S]+?)\]$/))) {
            node = ensureNode(m[1], m[2].trim().replace(/^"|"$/g, ""), "rect");
          } else if ((m = t.match(/^([A-Za-z0-9_.\u4e00-\u9fff-]+)\s*\(([\s\S]+?)\)$/))) {
            node = ensureNode(m[1], m[2].trim().replace(/^"|"$/g, ""), "round");
          } else if ((m = t.match(/^([A-Za-z0-9_.\u4e00-\u9fff-]+)\s*\{([\s\S]+?)\}$/))) {
            node = ensureNode(m[1], m[2].trim().replace(/^"|"$/g, ""), "diamond");
          } else if ((m = t.match(/^([A-Za-z0-9_.\u4e00-\u9fff-]+)$/))) {
            node = ensureNode(m[1], null, null);
          }
          if (node && inlineClass) nodeClassRefs.push({ id: node.id, cls: inlineClass });
          return node;
        }

        // Edge regex supporting: -.label.->, -.->|label|, -.->, -->|label|, -- label -->, -->, ==>, ---
        const edgeRegex = /\s*(?:-\.([^.]+?)\.->|-\.->(?:\|([^|]+)\|)?|-->(?:\|([^|]+)\|)?|--\s+([^-][^>\n]*?)\s+-->|==>(?:\|([^|]+)\|)?|---(?:\|([^|]+)\|)?)\s*/g;

        for (const rawLine of lines) {
          const line = rawLine.trim();
          if (!line || line.startsWith("%%")) continue;

          const headerMatch = line.match(/^(?:graph|flowchart)\s+(TB|TD|LR|RL|BT)\b/i);
          if (headerMatch) {
            const d = headerMatch[1].toUpperCase();
            dir = (d === "LR" || d === "RL") ? "LR" : "TB";
            continue;
          }
          const cdM = line.match(/^classDef\s+([A-Za-z0-9_-]+)\s+(.+)$/i);
          if (cdM) { classDefs.set(cdM[1], parseMermaidStyleProps(cdM[2])); continue; }
          const stM = line.match(/^style\s+([A-Za-z0-9_.\u4e00-\u9fff-]+)\s+(.+)$/i);
          if (stM) { nodeStyles.set(stM[1], Object.assign({}, nodeStyles.get(stM[1]) || {}, parseMermaidStyleProps(stM[2]))); continue; }
          const clM = line.match(/^class\s+([A-Za-z0-9_.,\s\u4e00-\u9fff-]+?)\s+([A-Za-z0-9_-]+)$/i);
          if (clM) {
            for (const id of clM[1].split(",")) { const k = id.trim(); if (k) nodeClassRefs.push({ id: k, cls: clM[2] }); }
            continue;
          }
          const lsM = line.match(/^linkStyle\s+(\d+|default)\s+(.+)$/i);
          if (lsM) { linkStyles.set(lsM[1].toLowerCase(), parseMermaidStyleProps(lsM[2])); continue; }
          if (/^click\b/i.test(line)) continue;

          const sgMatch = line.match(/^subgraph\s+(.+)$/i);
          if (sgMatch) {
            let sgTitle = sgMatch[1].trim();
            let sgKey = "sg_" + subgraphs.length;
            const bracketTitle = sgTitle.match(/^([A-Za-z0-9_-]+)\s*\[([^\]]+)\]$/);
            if (bracketTitle) { sgKey = bracketTitle[1]; sgTitle = bracketTitle[2].trim(); }
            sgTitle = sgTitle.replace(/^"|"$/g, "");
            const sgObj = { id: sgKey, title: sgTitle };
            subgraphs.push(sgObj);
            sgStack.push(sgObj.id);
            continue;
          }
          if (line === "end") {
            if (sgStack.length > 0) sgStack.pop();
            continue;
          }

          // Split line by edges
          edgeRegex.lastIndex = 0;
          const matches = [];
          let m;
          while ((m = edgeRegex.exec(line)) !== null) {
            const full = m[0].trim();
            const dashed = full.startsWith("-.");
            const thick = full.startsWith("==");
            const noArrow = full.startsWith("---") && !full.includes(">");
            const label = (m[1] || m[2] || m[3] || m[4] || m[5] || m[6] || "").trim();
            matches.push({ index: m.index, length: m[0].length, dashed, thick, noArrow, label });
          }

          if (matches.length > 0) {
            let cursor = 0;
            const segments = [];
            for (const em of matches) {
              segments.push(line.slice(cursor, em.index).trim());
              cursor = em.index + em.length;
            }
            segments.push(line.slice(cursor).trim());

            for (let k = 0; k < matches.length; k++) {
              const fromNode = parseNodeToken(segments[k]);
              const toNode = parseNodeToken(segments[k + 1]);
              if (fromNode && toNode) {
                edges.push({
                  from: fromNode.id,
                  to: toNode.id,
                  dashed: matches[k].dashed,
                  thick: matches[k].thick,
                  noArrow: matches[k].noArrow,
                  label: matches[k].label
                });
              }
            }
          } else {
            parseNodeToken(line);
          }
        }

        const nodeList = Array.from(nodes.values());
        if (nodeList.length === 0) {
          return `<pre><span class="lang-badge">mermaid</span><code>${escapeHtml(rawCode)}</code></pre>`;
        }

        // Measure nodes (supporting <br/> multi-line text)
        for (const n of nodeList) {
          n.lines = n.label.split(/<br\s*\/?>|\n/i).map(s => s.trim()).filter(Boolean);
          if (n.lines.length === 0) n.lines = [n.id];
          const maxUnits = Math.max(6, ...n.lines.map(measureTextUnits));
          n.w = Math.max(116, Math.ceil(maxUnits * 7.6) + 32);
          n.h = Math.max(42, n.lines.length * 20 + 22);
          if (n.shape === "diamond") {
            n.w = Math.max(n.w + 26, 130);
            n.h = Math.max(n.h + 18, 62);
          }
        }

        // Longest-path topological layering
        const rank = new Map(nodeList.map(n => [n.id, 0]));
        for (let iter = 0; iter < nodeList.length; iter++) {
          let changed = false;
          for (const e of edges) {
            if (e.from === e.to) continue;
            const nr = (rank.get(e.from) || 0) + 1;
            if (nr > (rank.get(e.to) || 0) && nr < nodeList.length) {
              rank.set(e.to, nr);
              changed = true;
            }
          }
          if (!changed) break;
        }

        const layerMap = new Map();
        for (const n of nodeList) {
          const r = rank.get(n.id) || 0;
          if (!layerMap.has(r)) layerMap.set(r, []);
          layerMap.get(r).push(n);
        }

        // Sort nodes within each layer so same-subgraph nodes stay grouped
        const sgOrder = new Map(subgraphs.map((sg, i) => [sg.id, i]));
        for (const list of layerMap.values()) {
          list.sort((a, b) => {
            const sa = a.subgraph != null ? (sgOrder.get(a.subgraph) ?? 99) : 99;
            const sb = b.subgraph != null ? (sgOrder.get(b.subgraph) ?? 99) : 99;
            return sa - sb;
          });
        }

        const layerKeys = Array.from(layerMap.keys()).sort((a, b) => a - b);
        const hGap = 34;
        const vGap = 62;
        const padX = 44;
        const padY = 44;
        let totalW = 420;
        let totalH = 200;

        if (dir === "LR") {
          const colHeights = layerKeys.map(k => {
            const list = layerMap.get(k);
            return list.reduce((acc, n) => acc + n.h, 0) + Math.max(0, list.length - 1) * 28;
          });
          totalH = Math.max(200, ...colHeights) + padY * 2;
          let curX = padX;
          for (let idx = 0; idx < layerKeys.length; idx++) {
            const list = layerMap.get(layerKeys[idx]);
            const colH = colHeights[idx];
            let curY = (totalH - colH) / 2;
            const colW = Math.max(...list.map(n => n.w));
            for (const n of list) {
              n.x = curX + (colW - n.w) / 2;
              n.y = curY;
              curY += n.h + 28;
            }
            curX += colW + hGap + 34;
          }
          totalW = Math.max(420, curX - hGap - 34 + padX);
        } else {
          const rowWidths = layerKeys.map(k => {
            const list = layerMap.get(k);
            return list.reduce((acc, n) => acc + n.w, 0) + Math.max(0, list.length - 1) * hGap;
          });
          totalW = Math.max(420, ...rowWidths) + padX * 2;
          let curY = padY;
          for (let idx = 0; idx < layerKeys.length; idx++) {
            const list = layerMap.get(layerKeys[idx]);
            const rowW = rowWidths[idx];
            let curX = (totalW - rowW) / 2;
            const rowH = Math.max(...list.map(n => n.h));
            for (const n of list) {
              n.x = curX;
              n.y = curY + (rowH - n.h) / 2;
              curX += n.w + hGap;
            }
            curY += rowH + vGap;
          }
          totalH = Math.max(200, curY - vGap + padY);
        }

        const uid = "f" + Math.random().toString(36).slice(2, 7);
        let svgParts = [];
        svgParts.push(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${Math.ceil(totalW)} ${Math.ceil(totalH)}" width="${Math.ceil(totalW)}" height="${Math.ceil(totalH)}">`);
        svgParts.push(`<defs>
          <marker id="${uid}-arrow" viewBox="0 0 10 10" refX="8.5" refY="5" markerWidth="9" markerHeight="9" orient="auto">
            <path d="M 1.5 1.5 L 8.5 5 L 1.5 8.5" fill="none" stroke="#8E96B0" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/>
          </marker>
          <marker id="${uid}-arrow-accent" viewBox="0 0 10 10" refX="8.5" refY="5" markerWidth="9" markerHeight="9" orient="auto">
            <path d="M 1.5 1.5 L 8.5 5 L 1.5 8.5" fill="none" stroke="#7AA2F7" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/>
          </marker>
        </defs>`);

        // Merge classDef refs into nodeStyles (explicit `style` wins over `class`)
        const resolvedNodeStyles = new Map();
        for (const ref of nodeClassRefs) {
          const props = classDefs.get(ref.cls);
          if (props) resolvedNodeStyles.set(ref.id, Object.assign({}, resolvedNodeStyles.get(ref.id) || {}, props));
        }
        for (const [k, v] of nodeStyles.entries()) {
          resolvedNodeStyles.set(k, Object.assign({}, resolvedNodeStyles.get(k) || {}, v));
        }

        // Render subgraph containers behind nodes
        const sgColorMap = new Map();
        subgraphs.forEach((sg, si) => {
          const members = nodeList.filter(n => n.subgraph === sg.id);
          if (members.length === 0) return;
          const sgStyle = resolvedNodeStyles.get(sg.id) || {};
          const sgCol = sgStyle.fill || DIAG_PALETTE[si % DIAG_PALETTE.length];
          sgColorMap.set(sg.id, sgStyle.stroke || sgCol);
          const minX = Math.min(...members.map(n => n.x)) - 16;
          const minY = Math.min(...members.map(n => n.y)) - 30;
          const maxX = Math.max(...members.map(n => n.x + n.w)) + 16;
          const maxY = Math.max(...members.map(n => n.y + n.h)) + 14;
          const sgFillOp = sgStyle.fill ? "0.22" : "0.06";
          svgParts.push(`<rect x="${minX}" y="${minY}" width="${maxX - minX}" height="${maxY - minY}" rx="12" fill="${sgCol}" fill-opacity="${sgFillOp}" stroke="${sgStyle.stroke || sgCol}" stroke-opacity="0.55" stroke-width="1.2" stroke-dasharray="5 4"/>`);
          svgParts.push(`<text x="${minX + 12}" y="${minY + 18}" fill="${sgStyle.color || sgStyle.stroke || sgCol}" font-family="-apple-system, BlinkMacSystemFont, sans-serif" font-size="11.5" font-weight="600">${escapeHtml(sg.title)}</text>`);
        });

        // Render edges
        edges.forEach((e, ei) => {
          const from = nodes.get(e.from);
          const to = nodes.get(e.to);
          if (!from || !to) return;

          const ax = from.x + from.w / 2, ay = from.y + from.h / 2;
          const bx = to.x + to.w / 2, by = to.y + to.h / 2;
          let x1, y1, x2, y2, pathD;

          if (dir === "LR" || Math.abs(ay - by) <= 22) {
            if (ax < bx) {
              x1 = from.x + from.w; y1 = ay;
              x2 = to.x; y2 = by;
            } else {
              x1 = from.x; y1 = ay;
              x2 = to.x + to.w; y2 = by;
            }
            const midX = (x1 + x2) / 2;
            pathD = `M ${x1} ${y1} C ${midX} ${y1}, ${midX} ${y2}, ${x2} ${y2}`;
          } else {
            if (ay < by) {
              x1 = ax; y1 = from.y + from.h;
              x2 = bx; y2 = to.y;
            } else {
              x1 = ax; y1 = from.y;
              x2 = bx; y2 = to.y + to.h;
            }
            const midY = (y1 + y2) / 2;
            pathD = `M ${x1} ${y1} C ${x1} ${midY}, ${x2} ${midY}, ${x2} ${y2}`;
          }

          const lStyle = linkStyles.get(String(ei)) || linkStyles.get("default") || {};
          const stroke = lStyle.stroke || (e.dashed ? "#7AA2F7" : "#8E96B0");
          const sw = lStyle.strokeWidth || (e.thick ? "2.4" : "1.4");
          const dashAttr = lStyle.dasharray ? ` stroke-dasharray="${lStyle.dasharray}"` : (e.dashed ? ` stroke-dasharray="5 4"` : "");
          const markerAttr = e.noArrow ? "" : ` marker-end="url(#${uid}-${e.dashed ? "arrow-accent" : "arrow"})"`;
          svgParts.push(`<path d="${pathD}" fill="none" stroke="${stroke}" stroke-width="${sw}"${dashAttr}${markerAttr}/>`);

          if (e.label) {
            const lx = (x1 + x2) / 2;
            const ly = (y1 + y2) / 2;
            const pillW = Math.max(38, Math.ceil(measureTextUnits(e.label) * 7.0) + 16);
            svgParts.push(`<rect x="${lx - pillW / 2}" y="${ly - 10}" width="${pillW}" height="20" rx="10" fill="var(--code-bg)" stroke="var(--border)" stroke-width="1"/>`);
            svgParts.push(`<text x="${lx}" y="${ly + 4}" text-anchor="middle" fill="var(--accent)" font-family="-apple-system, BlinkMacSystemFont, sans-serif" font-size="11">${escapeHtml(e.label)}</text>`);
          }
        });

        // Render nodes
        for (const n of nodeList) {
          const st = resolvedNodeStyles.get(n.id) || {};
          const hasCustomFill = Boolean(st.fill);
          let defaultAccent = "";
          if (n.shape === "diamond") defaultAccent = "#E5C07B";
          else if (n.shape === "pill" || n.shape === "circle") defaultAccent = "#56B6C2";
          else if (n.subgraph && sgColorMap.has(n.subgraph)) defaultAccent = sgColorMap.get(n.subgraph);
          else if (n.shape === "round") defaultAccent = "#6FA6FF";

          const fill = st.fill || (defaultAccent || "var(--surface)");
          const fillOp = hasCustomFill ? "1" : (defaultAccent ? "0.14" : "1");
          const stroke = st.stroke || st.fill || (defaultAccent || "var(--border)");
          const strokeOp = (hasCustomFill || !defaultAccent) ? "1" : "0.78";
          const sw = st.strokeWidth || "1.25";
          const dashAttr = st.dasharray ? ` stroke-dasharray="${st.dasharray}"` : "";
          const textFill = st.color || (hasCustomFill ? pickContrastTextColor(st.fill) : "var(--heading)");

          svgParts.push(`<g transform="translate(${n.x}, ${n.y})">`);
          if (n.shape === "diamond") {
            const mx = n.w / 2, my = n.h / 2;
            svgParts.push(`<polygon points="${mx},0 ${n.w},${my} ${mx},${n.h} 0,${my}" fill="${fill}" fill-opacity="${fillOp}" stroke="${stroke}" stroke-opacity="${strokeOp}" stroke-width="${sw}"${dashAttr}/>`);
          } else if (n.shape === "pill" || n.shape === "circle") {
            svgParts.push(`<rect x="0" y="0" width="${n.w}" height="${n.h}" rx="${n.h / 2}" fill="${fill}" fill-opacity="${fillOp}" stroke="${stroke}" stroke-opacity="${strokeOp}" stroke-width="${sw}"${dashAttr}/>`);
          } else {
            const rx = n.shape === "round" ? 14 : 9;
            svgParts.push(`<rect x="0" y="0" width="${n.w}" height="${n.h}" rx="${rx}" fill="${fill}" fill-opacity="${fillOp}" stroke="${stroke}" stroke-opacity="${strokeOp}" stroke-width="${sw}"${dashAttr}/>`);
          }

          const lineH = 19;
          const startY = (n.h - (n.lines.length - 1) * lineH) / 2 + 4;
          n.lines.forEach((txt, idx) => {
            const y = startY + idx * lineH;
            svgParts.push(`<text x="${n.w / 2}" y="${y}" text-anchor="middle" fill="${textFill}" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="12.5">${escapeHtml(txt)}</text>`);
          });
          svgParts.push(`</g>`);
        }

        svgParts.push(`</svg>`);
        return wrapDiagramBox(badgeLabel || "MERMAID FLOWCHART", svgParts.join(""));
      }

      // ===== 2. Offline Mermaid UML & PlantUML Class Diagram Renderer =====
      function normalizeGenerics(str) {
        return str.replace(/~([^~]+)~/g, "<$1>");
      }

      function normalizeUMLOperator(rawOp) {
        let op = rawOp.replace(/-(?:up|down|left|right|u|d|l|r)(?=-|>|\||\*|o)/gi, "-");
        op = op.replace(/\.(?:up|down|left|right|u|d|l|r)(?=\.|>|\|)/gi, ".");
        op = op.replace(/-{2,}/g, "--").replace(/\.{2,}/g, "..");

        if (op === "<|--" || op === "<|-") return "<|--";
        if (op === "--|>" || op === "-|>") return "--|>";
        if (op === "<|.." || op === "<|.") return "<|..";
        if (op === "..|>" || op === ".|>") return "..|>";
        if (op === "*--" || op === "*-" || op === "*-->" || op === "*->") return "*--";
        if (op === "--*" || op === "-*" || op === "<--*" || op === "<-*") return "--*";
        if (op === "o--" || op === "o-" || op === "o-->" || op === "o->") return "o--";
        if (op === "--o" || op === "-o" || op === "<--o" || op === "<-o") return "--o";
        if (op === "..>" || op === ".>") return "..>";
        if (op === "<.." || op === "<.") return "<..";
        if (op === "-->" || op === "->") return "-->";
        if (op === "<--" || op === "<-") return "<--";
        if (op === "..") return "..";
        return "--";
      }

      function renderUMLClassDiagram(rawCode, dialectLabel) {
        const lines = rawCode.replace(/\r\n/g, "\n").split("\n");
        const classes = new Map();
        const aliasMap = new Map();
        const edges = [];
        const classDefs = new Map();
        const classStyles = new Map();
        let layoutDir = "TB";

        function resolveId(rawName) {
          const key = rawName.trim().replace(/^["`]|["`]$/g, "");
          return aliasMap.get(key) || key;
        }

        function ensureClass(rawId, displayName, color) {
          const id = resolveId(rawId);
          if (!id) return null;
          if (!classes.has(id)) {
            classes.set(id, {
              id,
              name: normalizeGenerics(displayName || id),
              stereotype: "",
              color: normalizeDiagramColor(color),
              attrs: [],
              methods: []
            });
          } else {
            const c = classes.get(id);
            if (displayName && c.name === id) c.name = normalizeGenerics(displayName);
            if (color) c.color = normalizeDiagramColor(color);
          }
          return classes.get(id);
        }

        function addMember(cls, rawMember) {
          let m = rawMember.trim();
          if (!m || m.startsWith("%%") || m.startsWith("'")) return;
          if (/^[-.=_]{2,}.*[-.=_]{0,}$/.test(m) && !/[A-Za-z0-9_]+\s*\(/.test(m) && !/^[+#\-~]/.test(m)) return;
          const stMatch = m.match(/^<<([^>]+)>>$/);
          if (stMatch) {
            cls.stereotype = stMatch[1].trim();
            return;
          }
          const isFieldHint = /\{field\}/i.test(m);
          const isMethodHint = /\{method\}/i.test(m);
          m = m.replace(/\{(static|abstract|field|method)\}/gi, (_, tag) => {
            const t = tag.toLowerCase();
            return (t === "static" || t === "abstract") ? `[${t}] ` : "";
          }).trim();
          m = normalizeGenerics(m);
          if (!m) return;
          if (isMethodHint || (!isFieldHint && m.includes("(") && m.includes(")"))) {
            cls.methods.push(m);
          } else {
            cls.attrs.push(m);
          }
        }

        let currentClass = null;
        let containerDepth = 0;

        for (const rawLine of lines) {
          const line = rawLine.trim();
          if (!line || line === "classDiagram" || /^@(start|end)uml\b/i.test(line) || line.startsWith("%%") || line.startsWith("'")) {
            continue;
          }
          if (/^(direction\s+LR|direction\s+RL|left\s+to\s+right\s+direction)$/i.test(line)) {
            layoutDir = "LR";
            continue;
          }
          if (/^(direction\s+TB|direction\s+TD|direction\s+BT|top\s+to\s+bottom\s+direction|skinparam\b|title\b|hide\b|show\b|set\b|note\b|end\s+note\b)/i.test(line)) {
            continue;
          }

          const cdM = line.match(/^classDef\s+([A-Za-z0-9_-]+)\s+(.+)$/i);
          if (cdM) { classDefs.set(cdM[1], parseMermaidStyleProps(cdM[2])); continue; }
          const stM = line.match(/^style\s+([A-Za-z0-9_.\u4e00-\u9fff-]+)\s+(.+)$/i);
          if (stM) { classStyles.set(stM[1], Object.assign({}, classStyles.get(stM[1]) || {}, parseMermaidStyleProps(stM[2]))); continue; }
          const clM = line.match(/^class\s+([A-Za-z0-9_.,\s\u4e00-\u9fff-]+?)\s+([A-Za-z0-9_-]+)$/i);
          if (clM && classDefs.has(clM[2])) {
            const props = classDefs.get(clM[2]);
            for (const id of clM[1].split(",")) { const k = id.trim(); if (k) classStyles.set(k, Object.assign({}, classStyles.get(k) || {}, props)); }
            continue;
          }

          if (currentClass) {
            if (line === "}") {
              currentClass = null;
            } else {
              addMember(currentClass, line);
            }
            continue;
          }

          if (/^(package|namespace|together)\b.*\{\s*$/i.test(line)) {
            containerDepth++;
            continue;
          }
          if (line === "}") {
            if (containerDepth > 0) containerDepth--;
            continue;
          }

          const aliasDecl = line.match(/^(abstract\s+class|abstract|interface|enum|struct|record|entity|class)\s+"([^"]+)"\s+as\s+([A-Za-z0-9_.\u4e00-\u9fff]+)(?:\s*<<([^>]+)>>)?(?:\s+(#[A-Za-z0-9]+))?(?:\s+extends\s+([A-Za-z0-9_.,\s\u4e00-\u9fff]+?))?(?:\s+implements\s+([A-Za-z0-9_.,\s\u4e00-\u9fff]+?))?(?:\s+(#[A-Za-z0-9]+))?\s*(\{)?\s*$/i);
          if (aliasDecl) {
            const kind = aliasDecl[1].toLowerCase();
            const display = aliasDecl[2];
            const alias = aliasDecl[3];
            aliasMap.set(alias, alias);
            const cls = ensureClass(alias, display, aliasDecl[5] || aliasDecl[8]);
            if (aliasDecl[4]) cls.stereotype = aliasDecl[4].trim();
            else if (kind === "interface") cls.stereotype = "interface";
            else if (kind.startsWith("abstract")) cls.stereotype = "abstract";
            else if (kind === "enum") cls.stereotype = "enum";
            else if (kind === "struct") cls.stereotype = "struct";
            if (aliasDecl[6]) {
              for (const p of aliasDecl[6].split(",")) {
                const pt = p.trim(); if (pt) { ensureClass(pt); edges.push({ left: pt, right: alias, op: "<|--", label: "", cardLeft: "", cardRight: "" }); }
              }
            }
            if (aliasDecl[7]) {
              for (const iface of aliasDecl[7].split(",")) {
                const it = iface.trim(); if (it) { ensureClass(it); edges.push({ left: it, right: alias, op: "<|..", label: "", cardLeft: "", cardRight: "" }); }
              }
            }
            if (aliasDecl[9] === "{") currentClass = cls;
            continue;
          }

          const blockMatch = line.match(/^(abstract\s+class|abstract|interface|enum|struct|record|entity|class)\s+([A-Za-z0-9_.~<>\u4e00-\u9fff]+)(?:\s*<<([^>]+)>>)?(?:\s+(#[A-Za-z0-9]+))?(?:\s+extends\s+([A-Za-z0-9_.,\s\u4e00-\u9fff]+?))?(?:\s+implements\s+([A-Za-z0-9_.,\s\u4e00-\u9fff]+?))?(?:\s+(#[A-Za-z0-9]+))?\s*(\{)?\s*$/i);
          if (blockMatch) {
            const kind = blockMatch[1].toLowerCase();
            const rawName = blockMatch[2];
            const baseId = rawName.replace(/[~<].*$/, "");
            const cls = ensureClass(baseId, rawName, blockMatch[4] || blockMatch[7]);
            if (blockMatch[3]) cls.stereotype = blockMatch[3].trim();
            else if (kind === "interface") cls.stereotype = "interface";
            else if (kind.startsWith("abstract")) cls.stereotype = "abstract";
            else if (kind === "enum") cls.stereotype = "enum";
            else if (kind === "struct") cls.stereotype = "struct";
            if (blockMatch[5]) {
              for (const p of blockMatch[5].split(",")) {
                const pt = p.trim(); if (pt) { ensureClass(pt); edges.push({ left: pt, right: baseId, op: "<|--", label: "", cardLeft: "", cardRight: "" }); }
              }
            }
            if (blockMatch[6]) {
              for (const iface of blockMatch[6].split(",")) {
                const it = iface.trim(); if (it) { ensureClass(it); edges.push({ left: it, right: baseId, op: "<|..", label: "", cardLeft: "", cardRight: "" }); }
              }
            }
            if (blockMatch[8] === "{") currentClass = cls;
            continue;
          }

          const relMatch = line.match(/^([A-Za-z0-9_.\u4e00-\u9fff]+)\s*(?:"([^"]*)"\s*)?((?:<\||\*|o|<)?(?:-(?:up|down|left|right|u|d|l|r)-|-{1,4}|\.(?:up|down|left|right|u|d|l|r)\.|\.{1,4})(?:\|>|\*|o|>)?)(?:\s*"([^"]*)")?\s+([A-Za-z0-9_.\u4e00-\u9fff]+)(?:\s*:\s*(.+))?$/i);
          if (relMatch) {
            const opRaw = relMatch[3];
            if (/^[-.]$/.test(opRaw)) continue;
            const left = resolveId(relMatch[1]);
            const cardLeft = relMatch[2] || "";
            const op = normalizeUMLOperator(opRaw);
            const cardRight = relMatch[4] || "";
            const right = resolveId(relMatch[5]);
            const label = (relMatch[6] || "").trim();
            ensureClass(left);
            ensureClass(right);
            edges.push({ left, right, op, label, cardLeft, cardRight });
            continue;
          }

          const memberMatch = line.match(/^([A-Za-z0-9_.\u4e00-\u9fff]+)\s*:\s*(.+)$/);
          if (memberMatch) {
            const cls = ensureClass(memberMatch[1]);
            if (cls) addMember(cls, memberMatch[2]);
            continue;
          }
        }

        const nodes = Array.from(classes.values());
        if (nodes.length === 0) {
          return `<pre><span class="lang-badge">${escapeHtml(dialectLabel || "uml")}</span><code>${escapeHtml(rawCode)}</code></pre>`;
        }

        const charW = 7.6;
        for (const n of nodes) {
          const allLines = [n.name, n.stereotype ? `«${n.stereotype}»` : "", ...n.attrs, ...n.methods];
          const maxChars = Math.max(12, ...allLines.map(measureTextUnits));
          n.w = Math.max(176, Math.ceil(maxChars * charW) + 34);
          const headerH = n.stereotype ? 50 : 36;
          const attrH = n.attrs.length > 0 ? n.attrs.length * 20 + 14 : 10;
          const methH = n.methods.length > 0 ? n.methods.length * 20 + 14 : 10;
          n.headerH = headerH;
          n.attrH = attrH;
          n.methH = methH;
          n.h = headerH + attrH + methH;
        }

        const rank = new Map(nodes.map(n => [n.id, 0]));
        for (let iter = 0; iter < nodes.length; iter++) {
          for (const e of edges) {
            let parent = null, child = null;
            if (["<|--", "<|..", "*--", "o--"].includes(e.op)) {
              parent = e.left; child = e.right;
            } else if (["--|>", "..|>", "--*", "--o"].includes(e.op)) {
              parent = e.right; child = e.left;
            } else if (["-->", "..>"].includes(e.op)) {
              parent = e.left; child = e.right;
            } else if (["<--", "<.."].includes(e.op)) {
              parent = e.right; child = e.left;
            }
            if (parent && child && parent !== child) {
              const nextRank = (rank.get(parent) || 0) + 1;
              if (nextRank > (rank.get(child) || 0) && nextRank < nodes.length) {
                rank.set(child, nextRank);
              }
            }
          }
        }

        const layerMap = new Map();
        const maxRank = Math.max(...rank.values());
        if (maxRank === 0 && nodes.length > 3) {
          nodes.forEach((n, idx) => {
            const r = Math.floor(idx / 3);
            if (!layerMap.has(r)) layerMap.set(r, []);
            layerMap.get(r).push(n);
          });
        } else {
          for (const n of nodes) {
            const r = rank.get(n.id) || 0;
            if (!layerMap.has(r)) layerMap.set(r, []);
            layerMap.get(r).push(n);
          }
        }

        const layerKeys = Array.from(layerMap.keys()).sort((a, b) => a - b);
        const hGap = 48;
        const vGap = 64;
        const padX = 28;
        const padY = 26;
        let totalW = 360;
        let totalH = 160;

        if (layoutDir === "LR") {
          const colHeights = layerKeys.map(k => {
            const list = layerMap.get(k);
            return list.reduce((acc, n) => acc + n.h, 0) + Math.max(0, list.length - 1) * 32;
          });
          totalH = Math.max(180, ...colHeights) + padY * 2;
          let curX = padX;
          for (let idx = 0; idx < layerKeys.length; idx++) {
            const list = layerMap.get(layerKeys[idx]);
            const colH = colHeights[idx];
            let curY = (totalH - colH) / 2;
            const colW = Math.max(...list.map(n => n.w));
            for (const n of list) {
              n.x = curX + (colW - n.w) / 2;
              n.y = curY;
              curY += n.h + 32;
            }
            curX += colW + hGap + 20;
          }
          totalW = Math.max(360, curX - hGap - 20 + padX);
        } else {
          const rowWidths = layerKeys.map(k => {
            const list = layerMap.get(k);
            return list.reduce((acc, n) => acc + n.w, 0) + Math.max(0, list.length - 1) * hGap;
          });
          totalW = Math.max(360, ...rowWidths) + padX * 2;
          let curY = padY;
          for (let idx = 0; idx < layerKeys.length; idx++) {
            const list = layerMap.get(layerKeys[idx]);
            const rowW = rowWidths[idx];
            let curX = (totalW - rowW) / 2;
            const rowH = Math.max(...list.map(n => n.h));
            for (const n of list) {
              n.x = curX;
              n.y = curY;
              curX += n.w + hGap;
            }
            curY += rowH + vGap;
          }
          totalH = Math.max(160, curY - vGap + padY);
        }

        function colorMember(m) {
          const esc = escapeHtml(m);
          if (m.startsWith("+")) return `<tspan fill="#98C379">+</tspan>${esc.slice(1)}`;
          if (m.startsWith("-")) return `<tspan fill="#F7768E">-</tspan>${esc.slice(1)}`;
          if (m.startsWith("#")) return `<tspan fill="#E0AF68">#</tspan>${esc.slice(1)}`;
          if (m.startsWith("~")) return `<tspan fill="#7DCFFF">~</tspan>${esc.slice(1)}`;
          return esc;
        }

        const uid = "u" + Math.random().toString(36).slice(2, 7);
        let svgParts = [];
        svgParts.push(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${Math.ceil(totalW)} ${Math.ceil(totalH)}" width="${Math.ceil(totalW)}" height="${Math.ceil(totalH)}">`);
        svgParts.push(`<defs>
          <marker id="${uid}-inherit" viewBox="0 0 12 12" refX="11" refY="6" markerWidth="11" markerHeight="11" orient="auto-start-reverse">
            <path d="M 1 1.5 L 11 6 L 1 10.5 Z" fill="#13141A" stroke="#7AA2F7" stroke-width="1.4"/>
          </marker>
          <marker id="${uid}-arrow" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="9" markerHeight="9" orient="auto-start-reverse">
            <path d="M 1.5 1.5 L 9 5 L 1.5 8.5" fill="none" stroke="#8E96B0" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round"/>
          </marker>
          <marker id="${uid}-comp" viewBox="0 0 14 10" refX="13" refY="5" markerWidth="13" markerHeight="10" orient="auto-start-reverse">
            <path d="M 1 5 L 7 1.2 L 13 5 L 7 8.8 Z" fill="#7AA2F7" stroke="#7AA2F7" stroke-width="1.2"/>
          </marker>
          <marker id="${uid}-agg" viewBox="0 0 14 10" refX="13" refY="5" markerWidth="13" markerHeight="10" orient="auto-start-reverse">
            <path d="M 1 5 L 7 1.2 L 13 5 L 7 8.8 Z" fill="#13141A" stroke="#7AA2F7" stroke-width="1.3"/>
          </marker>
        </defs>`);

        for (const e of edges) {
          const a = classes.get(e.left);
          const b = classes.get(e.right);
          if (!a || !b) continue;

          let from = a, to = b, markerEnd = "", dashed = false, stroke = "#8E96B0";
          let fromCard = e.cardLeft, toCard = e.cardRight;
          switch (e.op) {
            case "<|--": from = b; to = a; fromCard = e.cardRight; toCard = e.cardLeft; markerEnd = `url(#${uid}-inherit)`; stroke = "#7AA2F7"; break;
            case "--|>": from = a; to = b; markerEnd = `url(#${uid}-inherit)`; stroke = "#7AA2F7"; break;
            case "<|..": from = b; to = a; fromCard = e.cardRight; toCard = e.cardLeft; markerEnd = `url(#${uid}-inherit)`; dashed = true; stroke = "#7AA2F7"; break;
            case "..|>": from = a; to = b; markerEnd = `url(#${uid}-inherit)`; dashed = true; stroke = "#7AA2F7"; break;
            case "*--":  from = b; to = a; fromCard = e.cardRight; toCard = e.cardLeft; markerEnd = `url(#${uid}-comp)`; stroke = "#7AA2F7"; break;
            case "--*":  from = a; to = b; markerEnd = `url(#${uid}-comp)`; stroke = "#7AA2F7"; break;
            case "o--":  from = b; to = a; fromCard = e.cardRight; toCard = e.cardLeft; markerEnd = `url(#${uid}-agg)`; stroke = "#7AA2F7"; break;
            case "--o":  from = a; to = b; markerEnd = `url(#${uid}-agg)`; stroke = "#7AA2F7"; break;
            case "..>":  from = a; to = b; markerEnd = `url(#${uid}-arrow)`; dashed = true; break;
            case "<..":  from = b; to = a; fromCard = e.cardRight; toCard = e.cardLeft; markerEnd = `url(#${uid}-arrow)`; dashed = true; break;
            case "-->":  from = a; to = b; markerEnd = `url(#${uid}-arrow)`; break;
            case "<--":  from = b; to = a; fromCard = e.cardRight; toCard = e.cardLeft; markerEnd = `url(#${uid}-arrow)`; break;
            case "..":   from = a; to = b; dashed = true; break;
            default:     from = a; to = b; break;
          }

          const ax = from.x + from.w / 2, ay = from.y + from.h / 2;
          const bx = to.x + to.w / 2, by = to.y + to.h / 2;
          let x1, y1, x2, y2, pathD;

          if (from === to) {
            x1 = from.x + from.w; y1 = from.y + 20;
            x2 = from.x + from.w; y2 = from.y + from.h - 20;
            pathD = `M ${x1} ${y1} C ${x1 + 36} ${y1}, ${x2 + 36} ${y2}, ${x2} ${y2}`;
          } else if (layoutDir === "LR" || Math.abs(ay - by) <= 20) {
            if (ax < bx) {
              x1 = from.x + from.w; y1 = ay;
              x2 = to.x; y2 = by;
            } else {
              x1 = from.x; y1 = ay;
              x2 = to.x + to.w; y2 = by;
            }
            const midX = (x1 + x2) / 2;
            pathD = `M ${x1} ${y1} C ${midX} ${y1}, ${midX} ${y2}, ${x2} ${y2}`;
          } else {
            if (ay > by) {
              x1 = ax; y1 = from.y;
              x2 = bx; y2 = to.y + to.h;
            } else {
              x1 = ax; y1 = from.y + from.h;
              x2 = bx; y2 = to.y;
            }
            const midY = (y1 + y2) / 2;
            pathD = `M ${x1} ${y1} C ${x1} ${midY}, ${x2} ${midY}, ${x2} ${y2}`;
          }

          const dashAttr = dashed ? ` stroke-dasharray="5 4"` : "";
          const mEndAttr = markerEnd ? ` marker-end="${markerEnd}"` : "";
          svgParts.push(`<path d="${pathD}" fill="none" stroke="${stroke}" stroke-width="1.4"${dashAttr}${mEndAttr}/>`);

          if (fromCard) {
            const cx = x1 + (x2 - x1) * 0.14;
            const cy = y1 + (y2 - y1) * 0.14 - 5;
            svgParts.push(`<text x="${cx}" y="${cy}" text-anchor="middle" fill="#9AA2BC" font-family="SF Mono, Menlo, monospace" font-size="10.5">${escapeHtml(fromCard)}</text>`);
          }
          if (toCard) {
            const cx = x1 + (x2 - x1) * 0.86;
            const cy = y1 + (y2 - y1) * 0.86 - 5;
            svgParts.push(`<text x="${cx}" y="${cy}" text-anchor="middle" fill="#9AA2BC" font-family="SF Mono, Menlo, monospace" font-size="10.5">${escapeHtml(toCard)}</text>`);
          }
          if (e.label) {
            const lx = (x1 + x2) / 2;
            const ly = (y1 + y2) / 2 - 4;
            const pillW = Math.max(40, Math.ceil(measureTextUnits(e.label) * 7.2) + 16);
            svgParts.push(`<rect x="${lx - pillW / 2}" y="${ly - 10}" width="${pillW}" height="18" rx="9" fill="#1C1E28" stroke="#2F3344" stroke-width="1"/>`);
            svgParts.push(`<text x="${lx}" y="${ly + 3}" text-anchor="middle" fill="#A9B1D6" font-family="SF Mono, Menlo, monospace" font-size="11">${escapeHtml(e.label)}</text>`);
          }
        }

        const stereoPalette = { interface: "#C678DD", abstract: "#E5C07B", enum: "#98C379", struct: "#56B6C2", record: "#56B6C2", entity: "#D19A66" };
        for (const n of nodes) {
          const st = classStyles.get(n.id) || {};
          const customFill = st.fill || n.color;
          const semCol = stereoPalette[(n.stereotype || "").toLowerCase()] || "#6FA6FF";
          const hdrFill = customFill || semCol;
          const hdrOp = customFill ? "1" : "0.20";
          const cardStroke = st.stroke || customFill || semCol;
          const hdrText = st.color || (customFill ? pickContrastTextColor(customFill) : "var(--heading)");
          const stereoText = st.color || (customFill ? pickContrastTextColor(customFill) : semCol);

          svgParts.push(`<g transform="translate(${n.x}, ${n.y})">`);
          svgParts.push(`<rect x="0" y="0" width="${n.w}" height="${n.h}" rx="10" fill="var(--code-bg)" stroke="${cardStroke}" stroke-opacity="0.68" stroke-width="${st.strokeWidth || 1.2}"/>`);
          svgParts.push(`<path d="M 10 0 H ${n.w - 10} Q ${n.w} 0 ${n.w} 10 V ${n.headerH} H 0 V 10 Q 0 0 10 0 Z" fill="${hdrFill}" fill-opacity="${hdrOp}"/>`);

          if (n.stereotype) {
            svgParts.push(`<text x="${n.w / 2}" y="18" text-anchor="middle" fill="${stereoText}" font-family="SF Mono, Menlo, monospace" font-size="11">«${escapeHtml(n.stereotype)}»</text>`);
            svgParts.push(`<text x="${n.w / 2}" y="38" text-anchor="middle" fill="${hdrText}" font-family="-apple-system, BlinkMacSystemFont, sans-serif" font-size="13.5" font-weight="600">${escapeHtml(n.name)}</text>`);
          } else {
            svgParts.push(`<text x="${n.w / 2}" y="23" text-anchor="middle" fill="${hdrText}" font-family="-apple-system, BlinkMacSystemFont, sans-serif" font-size="13.5" font-weight="600">${escapeHtml(n.name)}</text>`);
          }

          svgParts.push(`<line x1="0" y1="${n.headerH}" x2="${n.w}" y2="${n.headerH}" stroke="${cardStroke}" stroke-opacity="0.42" stroke-width="1"/>`);

          n.attrs.forEach((attr, idx) => {
            const y = n.headerH + 18 + idx * 20;
            svgParts.push(`<text x="12" y="${y}" fill="#C8CDD9" font-family="SF Mono, Menlo, monospace" font-size="12">${colorMember(attr)}</text>`);
          });

          const div2Y = n.headerH + n.attrH;
          svgParts.push(`<line x1="0" y1="${div2Y}" x2="${n.w}" y2="${div2Y}" stroke="#2A2E3D" stroke-width="1"/>`);

          n.methods.forEach((meth, idx) => {
            const y = div2Y + 18 + idx * 20;
            svgParts.push(`<text x="12" y="${y}" fill="#B7C5E8" font-family="SF Mono, Menlo, monospace" font-size="12">${colorMember(meth)}</text>`);
          });

          svgParts.push(`</g>`);
        }

        svgParts.push(`</svg>`);
        return wrapDiagramBox(dialectLabel || "UML CLASS DIAGRAM", svgParts.join(""));
      }

      function parseInline(text) {
        let s = escapeHtml(text);
        const codeSpans = [];
        s = s.replace(/`([^`]+)`/g, (_, inner) => {
          const id = codeSpans.length;
          codeSpans.push(`<code>${inner}</code>`);
          return `\u0001CODE${id}\u0001`;
        });
        s = s.replace(/!\[([^\]]*)\]\(([^)]+)\)/g, '<img alt="$1" src="$2" />');
        s = s.replace(/\[([^\]]+)\]\(([^)]+)\)/g, '<a href="$2">$1</a>');
        s = s.replace(/\*\*\*([^*]+)\*\*\*/g, '<strong><em>$1</em></strong>');
        s = s.replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>');
        s = s.replace(/__([^_]+)__/g, '<strong>$1</strong>');
        s = s.replace(/\*([^*]+)\*/g, '<em>$1</em>');
        s = s.replace(/(^|\s)_([^_]+)_(?=\s|$|[.,!?;:])/g, '$1<em>$2</em>');
        s = s.replace(/~~([^~]+)~~/g, '<del>$1</del>');
        s = s.replace(/\u0001CODE(\d+)\u0001/g, (_, idx) => codeSpans[Number(idx)]);
        return s;
      }

      // ===== 3. Offline PlantUML Activity Diagram Renderer (with Swimlanes & Branches) =====
      function renderPlantUMLActivityDiagram(rawCode, badgeLabel) {
        const rawLines = rawCode.replace(/\r\n/g, "\n").split("\n");
        const lanes = [];
        const laneColors = [];
        const laneIndex = new Map();
        let currentLane = null;
        let skinActionBg = "";
        let skinActionBorder = "";

        function ensureLane(name, color) {
          const clean = name.trim();
          if (!laneIndex.has(clean)) {
            laneIndex.set(clean, lanes.length);
            lanes.push(clean);
            laneColors.push(normalizeDiagramColor(color));
          } else if (color) {
            laneColors[laneIndex.get(clean)] = normalizeDiagramColor(color);
          }
          return laneIndex.get(clean);
        }

        // Parse into AST
        const rootItems = [];
        const stack = [{ kind: "root", items: rootItems }];
        let pendingAction = null;

        function currentItems() {
          return stack[stack.length - 1].items;
        }

        for (let idx = 0; idx < rawLines.length; idx++) {
          const line = rawLines[idx].trim();
          if (pendingAction !== null) {
            const endMatch = line.match(/^(.*?)[;；]$/);
            if (endMatch) {
              if (endMatch[1].trim()) pendingAction.lines.push(endMatch[1].trim());
              currentItems().push(pendingAction);
              pendingAction = null;
            } else if (line) {
              pendingAction.lines.push(line);
            }
            continue;
          }

          const spBg = line.match(/^skinparam\s+ActivityBackgroundColor\s+(#[A-Za-z0-9]+|[A-Za-z]+)$/i);
          if (spBg) { skinActionBg = normalizeDiagramColor(spBg[1]); continue; }
          const spBd = line.match(/^skinparam\s+ActivityBorderColor\s+(#[A-Za-z0-9]+|[A-Za-z]+)$/i);
          if (spBd) { skinActionBorder = normalizeDiagramColor(spBd[1]); continue; }

          if (!line || /^@(start|end)uml\b/i.test(line) || /^(?:skinparam|title|header|footer|caption|legend|endlegend|pragma|scale|note|end\s+note)\b/i.test(line) || line.startsWith("'") || line.startsWith("%%")) {
            continue;
          }

          const laneMatch = line.match(/^\|(?:(#[A-Za-z0-9]+)\|)?([^|]+)\|$/);
          if (laneMatch) {
            currentLane = ensureLane(laneMatch[2], laneMatch[1]);
            continue;
          }

          if (/^start$/i.test(line)) {
            currentItems().push({ kind: "start", lane: currentLane ?? 0 });
            continue;
          }
          if (/^stop$/i.test(line)) {
            currentItems().push({ kind: "stop", lane: currentLane ?? 0 });
            continue;
          }
          if (/^(?:end|kill|detach)$/i.test(line)) {
            currentItems().push({ kind: "end", lane: currentLane ?? 0 });
            continue;
          }

          const ifMatch = line.match(/^if\s*[\(（](.+?)[\)）]\s*then(?:\s*[\(（](.+?)[\)）])?\s*$/i);
          if (ifMatch) {
            const branch = { label: (ifMatch[2] || "是").trim(), items: [] };
            const ifNode = { kind: "if", cond: ifMatch[1].trim(), lane: currentLane ?? 0, branches: [branch] };
            currentItems().push(ifNode);
            stack.push({ kind: "if", node: ifNode, items: branch.items });
            continue;
          }

          const elseifMatch = line.match(/^elseif\s*[\(（](.+?)[\)）]\s*then(?:\s*[\(（](.+?)[\)）])?\s*$/i);
          if (elseifMatch && stack.length > 1 && stack[stack.length - 1].kind === "if") {
            const lbl = elseifMatch[2] ? `${elseifMatch[1].trim()} (${elseifMatch[2].trim()})` : elseifMatch[1].trim();
            const branch = { label: lbl, items: [] };
            stack[stack.length - 1].node.branches.push(branch);
            stack[stack.length - 1].items = branch.items;
            continue;
          }

          const elseMatch = line.match(/^else(?:\s*[\(（](.+?)[\)）])?\s*$/i);
          if (elseMatch && stack.length > 1 && stack[stack.length - 1].kind === "if") {
            const branch = { label: (elseMatch[1] || "否").trim(), items: [] };
            stack[stack.length - 1].node.branches.push(branch);
            stack[stack.length - 1].items = branch.items;
            continue;
          }

          if (/^endif$/i.test(line)) {
            if (stack.length > 1 && stack[stack.length - 1].kind === "if") stack.pop();
            continue;
          }

          const whileMatch = line.match(/^while\s*[\(（](.+?)[\)）](?:\s*is\s*[\(（](.+?)[\)）])?\s*$/i);
          if (whileMatch) {
            const wNode = { kind: "while", cond: whileMatch[1].trim(), yesLabel: (whileMatch[2] || "是").trim(), noLabel: "否", lane: currentLane ?? 0, items: [] };
            currentItems().push(wNode);
            stack.push({ kind: "while", node: wNode, items: wNode.items });
            continue;
          }
          const endwhileMatch = line.match(/^endwhile(?:\s*[\(（](.+?)[\)）])?\s*$/i);
          if (endwhileMatch && stack.length > 1 && stack[stack.length - 1].kind === "while") {
            if (endwhileMatch[1]) stack[stack.length - 1].node.noLabel = endwhileMatch[1].trim();
            stack.pop();
            continue;
          }

          if (/^repeat$/i.test(line)) {
            const wNode = { kind: "while", cond: "循环条件", yesLabel: "继续", noLabel: "退出", lane: currentLane ?? 0, items: [] };
            currentItems().push(wNode);
            stack.push({ kind: "repeat", node: wNode, items: wNode.items });
            continue;
          }
          const repEnd = line.match(/^repeat\s+while\s*[\(（](.+?)[\)）](?:\s*is\s*[\(（](.+?)[\)）])?/i);
          if (repEnd && stack.length > 1 && stack[stack.length - 1].kind === "repeat") {
            stack[stack.length - 1].node.cond = repEnd[1].trim();
            if (repEnd[2]) stack[stack.length - 1].node.yesLabel = repEnd[2].trim();
            stack.pop();
            continue;
          }

          if (/^fork$/i.test(line)) {
            const branch = { label: "并行 1", items: [] };
            const fNode = { kind: "if", cond: "并行分支", lane: currentLane ?? 0, branches: [branch] };
            currentItems().push(fNode);
            stack.push({ kind: "fork", node: fNode, items: branch.items });
            continue;
          }
          if (/^fork\s+again$/i.test(line) && stack.length > 1 && stack[stack.length - 1].kind === "fork") {
            const fn = stack[stack.length - 1].node;
            const branch = { label: `并行 ${fn.branches.length + 1}`, items: [] };
            fn.branches.push(branch);
            stack[stack.length - 1].items = branch.items;
            continue;
          }
          if (/^end\s+(?:fork|merge)$/i.test(line) && stack.length > 1 && stack[stack.length - 1].kind === "fork") {
            stack.pop();
            continue;
          }
          if (/^partition\s+/i.test(line) || line === "{" || line === "}") {
            continue;
          }
          const legacyAct = line.match(/^\(\*\)\s*-+>\s*"([^"]+)"$/);
          if (legacyAct) {
            currentItems().push({ kind: "start", lane: currentLane ?? 0 });
            currentItems().push({ kind: "action", lines: [legacyAct[1]], lane: currentLane ?? 0 });
            continue;
          }

          const coloredAct = line.match(/^(#[A-Za-z0-9]+):(.*)$/);
          if (coloredAct || line.startsWith(":")) {
            const actColor = coloredAct ? normalizeDiagramColor(coloredAct[1]) : "";
            const body = coloredAct ? coloredAct[2] : line.slice(1);
            const singleEnd = body.match(/^(.*?)[;；]$/);
            if (singleEnd) {
              const txt = singleEnd[1].trim();
              currentItems().push({ kind: "action", lines: txt ? [txt] : [""], lane: currentLane ?? 0, color: actColor });
            } else {
              pendingAction = { kind: "action", lines: body.trim() ? [body.trim()] : [], lane: currentLane ?? 0, color: actColor };
            }
            continue;
          }
        }
        if (pendingAction) currentItems().push(pendingAction);
        if (rootItems.length === 0) {
          return `<pre><span class="lang-badge">plantuml</span><code>${escapeHtml(rawCode)}</code></pre>`;
        }

        const hasLanes = lanes.length > 0;
        const laneCount = hasLanes ? lanes.length : 1;
        const vGap = 32;
        const branchGap = 28;

        function measureNode(node) {
          if (node.kind === "start" || node.kind === "stop" || node.kind === "end") {
            node.w = 24; node.h = 24; return;
          }
          if (node.kind === "action") {
            const ls = node.lines.length > 0 ? node.lines : [""];
            const maxU = Math.max(6, ...ls.map(measureTextUnits));
            node.w = Math.max(120, Math.ceil(maxU * 7.6) + 32);
            node.h = Math.max(38, ls.length * 20 + 20);
            return;
          }
          if (node.kind === "if") {
            const u = Math.max(6, measureTextUnits(node.cond));
            node.diamondW = Math.max(118, Math.ceil(u * 7.8) + 46);
            node.diamondH = 52;
            for (const b of node.branches) {
              measureList(b.items);
              b.w = Math.max(110, ...b.items.map(it => it.w), Math.ceil(measureTextUnits(b.label) * 7.5) + 28);
              b.h = b.items.reduce((acc, it) => acc + it.h, 0) + Math.max(0, b.items.length - 1) * vGap;
            }
            const sumW = node.branches.reduce((acc, b) => acc + b.w, 0) + Math.max(0, node.branches.length - 1) * branchGap;
            const maxH = Math.max(24, ...node.branches.map(b => b.h));
            node.w = Math.max(node.diamondW, sumW);
            node.h = node.diamondH + 42 + maxH;
            return;
          }
          if (node.kind === "while") {
            const u = Math.max(6, measureTextUnits(node.cond));
            node.diamondW = Math.max(118, Math.ceil(u * 7.8) + 46);
            node.diamondH = 52;
            measureList(node.items);
            const innerW = Math.max(120, ...node.items.map(it => it.w));
            const innerH = node.items.reduce((acc, it) => acc + it.h, 0) + Math.max(0, node.items.length - 1) * vGap;
            node.w = Math.max(node.diamondW, innerW) + 44;
            node.h = node.diamondH + 38 + innerH + 22;
            return;
          }
        }

        function measureList(list) {
          for (const it of list) measureNode(it);
        }
        measureList(rootItems);

        // Compute swimlane widths
        const laneWidths = Array.from({ length: laneCount }, () => 220);
        for (let i = 0; i < lanes.length; i++) {
          laneWidths[i] = Math.max(laneWidths[i], Math.ceil(measureTextUnits(lanes[i]) * 8.5) + 60);
        }
        function absorbWidths(list) {
          for (const it of list) {
            const li = hasLanes ? Math.min(it.lane, laneCount - 1) : 0;
            laneWidths[li] = Math.max(laneWidths[li], it.w + 56);
          }
        }
        absorbWidths(rootItems);

        const padX = 24;
        const padTop = hasLanes ? 64 : 28;
        const padBottom = 36;
        const laneLeft = [];
        const laneCenter = [];
        let curLaneX = padX;
        for (let i = 0; i < laneCount; i++) {
          laneLeft.push(curLaneX);
          laneCenter.push(curLaneX + laneWidths[i] / 2);
          curLaneX += laneWidths[i];
        }
        const totalW = curLaneX + padX;

        const shapes = [];
        const arrows = [];
        const uid = "a" + Math.random().toString(36).slice(2, 7);

        function addArrow(x1, y1, x2, y2, label) {
          let d;
          if (Math.abs(x1 - x2) < 2) {
            d = `M ${x1} ${y1} L ${x2} ${y2}`;
          } else {
            const midY = y1 + (y2 - y1) * 0.5;
            d = `M ${x1} ${y1} L ${x1} ${midY} L ${x2} ${midY} L ${x2} ${y2}`;
          }
          arrows.push({ d, x1, y1, x2, y2, label: label || "" });
        }

        function layoutSequence(list, startY, fixedCenterX) {
          let y = startY;
          let prevTails = [];
          let firstEntry = null;

          for (const node of list) {
            const cx = fixedCenterX != null ? fixedCenterX : laneCenter[hasLanes ? Math.min(node.lane, laneCount - 1) : 0];

            if (node.kind === "start" || node.kind === "stop" || node.kind === "end") {
              const entry = { x: cx, y: y };
              const exit = { x: cx, y: y + node.h };
              if (!firstEntry) firstEntry = entry;
              for (const t of prevTails) addArrow(t.x, t.y, entry.x, entry.y, t.label);
              shapes.push({ ...node, x: cx - node.w / 2, y });
              prevTails = node.kind === "start" ? [exit] : [];
              y += node.h + vGap;
            } else if (node.kind === "action") {
              const entry = { x: cx, y: y };
              const exit = { x: cx, y: y + node.h };
              if (!firstEntry) firstEntry = entry;
              for (const t of prevTails) addArrow(t.x, t.y, entry.x, entry.y, t.label);
              shapes.push({ ...node, x: cx - node.w / 2, y });
              prevTails = [exit];
              y += node.h + vGap;
            } else if (node.kind === "if") {
              const entry = { x: cx, y: y };
              if (!firstEntry) firstEntry = entry;
              for (const t of prevTails) addArrow(t.x, t.y, entry.x, entry.y, t.label);

              const dx = cx - node.diamondW / 2;
              const dy = y;
              shapes.push({ kind: "diamond", text: node.cond, x: dx, y: dy, w: node.diamondW, h: node.diamondH });

              const totalBW = node.branches.reduce((acc, b) => acc + b.w, 0) + Math.max(0, node.branches.length - 1) * branchGap;
              let bx = cx - totalBW / 2;
              const branchTopY = dy + node.diamondH + 40;
              let maxBranchBottom = branchTopY;
              const nextTails = [];

              node.branches.forEach((b, bIdx) => {
                const bcx = bx + b.w / 2;
                const res = layoutSequence(b.items, branchTopY, bcx);
                const targetX = res.firstEntry ? res.firstEntry.x : bcx;
                const targetY = res.firstEntry ? res.firstEntry.y : branchTopY;

                // Route from left/right/bottom of diamond
                const startX = bIdx === 0 && node.branches.length >= 2 ? dx : (bIdx === node.branches.length - 1 && node.branches.length >= 2 ? dx + node.diamondW : cx);
                const startY = (startX === cx) ? (dy + node.diamondH) : (dy + node.diamondH / 2);
                const midY = dy + node.diamondH + 14;
                const d = (startX === cx)
                  ? `M ${startX} ${startY} L ${targetX} ${targetY}`
                  : `M ${startX} ${startY} L ${targetX} ${startY} L ${targetX} ${targetY}`;
                const lx = (startX === cx) ? targetX : (startX + targetX) / 2;
                const ly = (startX === cx) ? midY : startY - 11;
                arrows.push({ d, x1: startX, y1: startY, x2: targetX, y2: targetY, label: b.label, labelX: lx, labelY: ly });

                if (b.items.length === 0) {
                  nextTails.push({ x: bcx, y: branchTopY, label: "" });
                } else {
                  nextTails.push(...res.tails);
                }
                maxBranchBottom = Math.max(maxBranchBottom, res.bottomY);
                bx += b.w + branchGap;
              });

              prevTails = nextTails;
              y = maxBranchBottom + vGap;
            } else if (node.kind === "while") {
              const entry = { x: cx, y: y };
              if (!firstEntry) firstEntry = entry;
              for (const t of prevTails) addArrow(t.x, t.y, entry.x, entry.y, t.label);
              const dx = cx - node.diamondW / 2;
              const dy = y;
              shapes.push({ kind: "diamond", text: node.cond, x: dx, y: dy, w: node.diamondW, h: node.diamondH });
              const innerStartY = dy + node.diamondH + 34;
              const res = layoutSequence(node.items, innerStartY, cx);
              if (res.firstEntry) addArrow(cx, dy + node.diamondH, res.firstEntry.x, res.firstEntry.y, node.yesLabel);
              // Loop-back line on the right
              const loopX = cx + node.w / 2 - 12;
              for (const t of res.tails) {
                const backD = `M ${t.x} ${t.y} L ${t.x} ${res.bottomY + 10} L ${loopX} ${res.bottomY + 10} L ${loopX} ${dy + node.diamondH / 2} L ${dx + node.diamondW} ${dy + node.diamondH / 2}`;
                arrows.push({ d: backD, x1: t.x, y1: t.y, x2: dx + node.diamondW, y2: dy + node.diamondH / 2, label: "" });
              }
              const exitY = res.bottomY + 24;
              prevTails = [{ x: dx, y: dy + node.diamondH / 2, label: node.noLabel }];
              y = exitY + vGap;
            }
          }

          return { firstEntry, tails: prevTails, bottomY: Math.max(startY, y - vGap) };
        }

        const layoutRes = layoutSequence(rootItems, padTop, null);
        const totalH = Math.max(180, layoutRes.bottomY + padBottom);

        const svg = [];
        svg.push(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${Math.ceil(totalW)} ${Math.ceil(totalH)}" width="${Math.ceil(totalW)}" height="${Math.ceil(totalH)}">`);
        svg.push(`<defs>
          <marker id="${uid}-arr" viewBox="0 0 10 10" refX="8.5" refY="5" markerWidth="8.5" markerHeight="8.5" orient="auto">
            <path d="M 1.5 1.5 L 8.5 5 L 1.5 8.5" fill="none" stroke="var(--accent)" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/>
          </marker>
        </defs>`);

        // Swimlanes
        if (hasLanes) {
          for (let i = 0; i < lanes.length; i++) {
            const lx = laneLeft[i];
            const lw = laneWidths[i];
            const customLC = laneColors[i];
            const lCol = customLC || DIAG_PALETTE[i % DIAG_PALETTE.length];
            const colOp = customLC ? "0.14" : "0.045";
            const hdrOp = customLC ? "0.85" : "0.16";
            const hdrText = customLC ? pickContrastTextColor(customLC) : "var(--heading)";
            svg.push(`<rect x="${lx}" y="12" width="${lw}" height="${totalH - 24}" rx="10" fill="${lCol}" fill-opacity="${colOp}" stroke="${lCol}" stroke-opacity="0.42" stroke-width="1"/>`);
            svg.push(`<path d="M ${lx + 10} 12 H ${lx + lw - 10} Q ${lx + lw} 12 ${lx + lw} 22 V 44 H ${lx} V 22 Q ${lx} 12 ${lx + 10} 12 Z" fill="${lCol}" fill-opacity="${hdrOp}"/>`);
            svg.push(`<line x1="${lx}" y1="44" x2="${lx + lw}" y2="44" stroke="${lCol}" stroke-opacity="0.45" stroke-width="1"/>`);
            svg.push(`<text x="${lx + lw / 2}" y="32" text-anchor="middle" fill="${hdrText}" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="13" font-weight="600">${escapeHtml(lanes[i])}</text>`);
          }
        }

        // Arrows
        for (const a of arrows) {
          svg.push(`<path d="${a.d}" fill="none" stroke="var(--accent)" stroke-opacity="0.85" stroke-width="1.45" marker-end="url(#${uid}-arr)"/>`);
          if (a.label) {
            const lx = a.labelX != null ? a.labelX : (a.x1 + a.x2) / 2;
            const ly = a.labelY != null ? a.labelY : (a.y1 + a.y2) / 2;
            const pw = Math.max(34, Math.ceil(measureTextUnits(a.label) * 7.2) + 14);
            svg.push(`<rect x="${lx - pw / 2}" y="${ly - 9}" width="${pw}" height="18" rx="9" fill="var(--code-bg)" stroke="var(--border)" stroke-width="1"/>`);
            svg.push(`<text x="${lx}" y="${ly + 3.5}" text-anchor="middle" fill="var(--accent)" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="11" font-weight="500">${escapeHtml(a.label)}</text>`);
          }
        }

        // Shapes
        for (const s of shapes) {
          if (s.kind === "start") {
            const cx = s.x + s.w / 2, cy = s.y + s.h / 2;
            svg.push(`<circle cx="${cx}" cy="${cy}" r="9" fill="#98C379"/>`);
          } else if (s.kind === "stop") {
            const cx = s.x + s.w / 2, cy = s.y + s.h / 2;
            svg.push(`<circle cx="${cx}" cy="${cy}" r="10" fill="none" stroke="#E06C75" stroke-width="1.8"/>`);
            svg.push(`<circle cx="${cx}" cy="${cy}" r="5.5" fill="#E06C75"/>`);
          } else if (s.kind === "end") {
            const cx = s.x + s.w / 2, cy = s.y + s.h / 2;
            svg.push(`<circle cx="${cx}" cy="${cy}" r="10" fill="var(--code-bg)" stroke="#E06C75" stroke-width="1.8"/>`);
            svg.push(`<path d="M ${cx - 4.5} ${cy - 4.5} L ${cx + 4.5} ${cy + 4.5} M ${cx + 4.5} ${cy - 4.5} L ${cx - 4.5} ${cy + 4.5}" stroke="#E06C75" stroke-width="1.6" stroke-linecap="round"/>`);
          } else if (s.kind === "diamond") {
            const mx = s.x + s.w / 2, my = s.y + s.h / 2;
            svg.push(`<polygon points="${mx},${s.y} ${s.x + s.w},${my} ${mx},${s.y + s.h} ${s.x},${my}" fill="#E5C07B" fill-opacity="0.16" stroke="#E5C07B" stroke-width="1.35"/>`);
            svg.push(`<text x="${mx}" y="${my + 4.5}" text-anchor="middle" fill="var(--heading)" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="12.5" font-weight="500">${escapeHtml(s.text)}</text>`);
          } else if (s.kind === "action") {
            const customCol = s.color || skinActionBg;
            const laneAccent = hasLanes ? (laneColors[Math.min(s.lane, laneCount - 1)] || DIAG_PALETTE[Math.min(s.lane, laneCount - 1) % DIAG_PALETTE.length]) : "";
            const boxFill = customCol || "var(--surface)";
            const boxStroke = skinActionBorder || customCol || laneAccent || "var(--border)";
            const primaryText = customCol ? pickContrastTextColor(customCol) : "var(--heading)";
            const subText = customCol ? pickContrastTextColor(customCol) : "var(--muted)";
            svg.push(`<g transform="translate(${s.x}, ${s.y})">`);
            svg.push(`<rect x="0" y="0" width="${s.w}" height="${s.h}" rx="10" fill="${boxFill}" stroke="${boxStroke}" stroke-opacity="0.82" stroke-width="1.25"/>`);
            const lineH = 20;
            const startY = (s.h - (s.lines.length - 1) * lineH) / 2 + 4.5;
            s.lines.forEach((txt, i) => {
              const weight = (i === 0 && s.lines.length > 1) ? "600" : "400";
              const fill = (i === 0) ? primaryText : subText;
              const sz = (i === 0) ? "12.5" : "11.5";
              svg.push(`<text x="${s.w / 2}" y="${startY + i * lineH}" text-anchor="middle" fill="${fill}" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="${sz}" font-weight="${weight}">${escapeHtml(txt)}</text>`);
            });
            svg.push(`</g>`);
          }
        }

        svg.push(`</svg>`);
        return wrapDiagramBox(badgeLabel || "PLANTUML ACTIVITY", svg.join(""));
      }

      function renderMarkdown(md) {
        if (!md.trim()) {
          return `<div class="empty-hint">空白文档 — 开始输入 Markdown 或拖入任意文件</div>`;
        }
        const lines = md.replace(/\r\n/g, "\n").split("\n");
        let html = [];
        let i = 0;

        while (i < lines.length) {
          const line = lines[i];

          if (/^\s*$/.test(line)) {
            i++;
            continue;
          }

          const fenceMatch = line.match(/^(`{3,}|~{3,})([^\s`~]*)\s*$/);
          if (fenceMatch) {
            const fenceChar = fenceMatch[1][0];
            const fenceLen = fenceMatch[1].length;
            const closeRe = new RegExp(`^${fenceChar === "~" ? "~" : "`"}{${fenceLen},}\\s*$`);
            const lang = fenceMatch[2] || "";
            const codeLines = [];
            i++;
            while (i < lines.length && !closeRe.test(lines[i])) {
              codeLines.push(lines[i]);
              i++;
            }
            if (i < lines.length) i++;
            const rawBlock = codeLines.join("\n");
            const diagram = detectDiagramKind(lang, rawBlock);
            if (diagram) {
              html.push(renderAnyDiagram(diagram, rawBlock));
            } else {
              const badge = lang ? `<span class="lang-badge">${escapeHtml(lang)}</span>` : "";
              const highlighted = highlightCode(rawBlock, lang);
              html.push(`<pre>${badge}<button class="code-copy-btn" title="复制代码" onclick="window.copyCodeBlock(this)">复制</button><code>${highlighted}</code></pre>`);
            }
            continue;
          }

          const hMatch = line.match(/^(#{1,6})\s+(.+)$/);
          if (hMatch) {
            const level = hMatch[1].length;
            html.push(`<h${level}>${parseInline(hMatch[2].trim())}</h${level}>`);
            i++;
            continue;
          }

          if (/^(\*{3,}|-{3,}|_{3,})\s*$/.test(line.trim())) {
            html.push("<hr />");
            i++;
            continue;
          }

          if (/^\s*>\s?/.test(line)) {
            const qLines = [];
            while (i < lines.length && /^\s*>\s?/.test(lines[i])) {
              qLines.push(lines[i].replace(/^\s*>\s?/, ""));
              i++;
            }
            html.push(`<blockquote>${renderMarkdown(qLines.join("\n"))}</blockquote>`);
            continue;
          }

          if (line.includes("|") && i + 1 < lines.length && /^\s*\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)+\|?\s*$/.test(lines[i + 1])) {
            const splitRow = r => r.trim().replace(/^\|/, "").replace(/\|$/, "").split("|").map(c => c.trim());
            const headers = splitRow(line);
            i += 2;
            const rows = [];
            while (i < lines.length && lines[i].includes("|") && !/^\s*$/.test(lines[i])) {
              rows.push(splitRow(lines[i]));
              i++;
            }
            let tbl = "<table><thead><tr>" + headers.map(h => `<th>${parseInline(h)}</th>`).join("") + "</tr></thead><tbody>";
            for (const row of rows) {
              tbl += "<tr>" + headers.map((_, idx) => `<td>${parseInline(row[idx] || "")}</td>`).join("") + "</tr>";
            }
            tbl += "</tbody></table>";
            html.push(tbl);
            continue;
          }

          if (/^\s*[-*+]\s+/.test(line)) {
            const items = [];
            while (i < lines.length && /^\s*[-*+]\s+/.test(lines[i])) {
              const rawItem = lines[i].replace(/^\s*[-*+]\s+/, "");
              const taskMatch = rawItem.match(/^\[( |x|X)\]\s+(.*)$/);
              if (taskMatch) {
                const checked = taskMatch[1].toLowerCase() === "x" ? "checked" : "";
                items.push(`<li class="task-item"><input type="checkbox" ${checked} /><span>${parseInline(taskMatch[2])}</span></li>`);
              } else {
                items.push(`<li>${parseInline(rawItem)}</li>`);
              }
              i++;
            }
            html.push(`<ul>${items.join("")}</ul>`);
            continue;
          }

          if (/^\s*\d+\.\s+/.test(line)) {
            const items = [];
            while (i < lines.length && /^\s*\d+\.\s+/.test(lines[i])) {
              const rawItem = lines[i].replace(/^\s*\d+\.\s+/, "");
              items.push(`<li>${parseInline(rawItem)}</li>`);
              i++;
            }
            html.push(`<ol>${items.join("")}</ol>`);
            continue;
          }

          const pLines = [];
          while (
            i < lines.length &&
            !/^\s*$/.test(lines[i]) &&
            !/^(`{3,}|~{3,})/.test(lines[i]) &&
            !/^#{1,6}\s+/.test(lines[i]) &&
            !/^\s*>\s?/.test(lines[i]) &&
            !/^\s*[-*+]\s+/.test(lines[i]) &&
            !/^\s*\d+\.\s+/.test(lines[i])
          ) {
            pLines.push(lines[i]);
            i++;
          }
          html.push(`<p>${parseInline(pLines.join("<br />"))}</p>`);
        }

        return html.join("\n");
      }

      function renderJSONValueHTML(val) {
        if (val === null) return `<span class="tok-kw">null</span>`;
        if (typeof val === "boolean") return `<span class="tok-kw">${val}</span>`;
        if (typeof val === "number") return `<span class="tok-num">${val}</span>`;
        if (typeof val === "string") return `<span class="tok-str">"${escapeHtml(val)}"</span>`;
        return escapeHtml(String(val));
      }

      function buildJSONNodeHTML(key, val, path, depth) {
        const keyHtml = key !== null ? `<span class="tok-prop">"${escapeHtml(String(key))}"</span><span style="color:var(--muted)">: </span>` : "";
        const copyBtn = `<span class="tree-path-btn" data-path="${escapeHtml(path)}" onclick="window.copyTreePath(this)">复制路径</span>`;

        if (val !== null && typeof val === "object") {
          const isArr = Array.isArray(val);
          const entries = isArr ? val.map((v, idx) => [idx, v]) : Object.entries(val);
          const open = isArr ? "[" : "{";
          const close = isArr ? "]" : "}";
          const countLabel = isArr ? `${entries.length} 项` : `${entries.length} 个键`;
          if (entries.length === 0) {
            return `<div class="tree-node"><div class="tree-row" data-search="${escapeHtml(String(key ?? ""))}"><span class="tree-leaf-spacer"></span>${keyHtml}<span>${open}${close}</span>${copyBtn}</div></div>`;
          }
          const collapsedClass = depth >= 3 ? " collapsed" : "";
          const childrenHtml = entries.map(([k, v]) => {
            const childPath = isArr ? `${path}[${k}]` : (path === "$" ? `$.${k}` : `${path}.${k}`);
            return buildJSONNodeHTML(isArr ? null : k, v, childPath, depth + 1);
          }).join("");
          const headSummary = key !== null ? `"${key}": ${open}` : `${open} ${countLabel}`;
          return `
            <div class="tree-node${collapsedClass}">
              <div class="tree-row tree-head" data-search="${escapeHtml(String(key ?? ""))}" onclick="window.selectTreePair(event, this)">
                <span class="tree-toggle" onclick="event.stopPropagation();window.toggleTreeNode(this)">▾</span>
                ${keyHtml}<span class="tree-brace">${open}</span>
                <span class="tree-ellipsis"><span class="tree-count">… ${countLabel}</span><span class="tree-brace">${close}</span></span>
                <span class="tree-count">${countLabel}</span>
                ${copyBtn}
              </div>
              <div class="tree-children">${childrenHtml}<div class="tree-row tree-tail" onclick="window.selectTreePair(event, this)" ondblclick="window.jumpToTreeHead(event, this)"><span class="tree-leaf-spacer"></span><span class="tree-brace">${close}</span><span class="pair-jump-pill" title="定位到头部" onclick="window.jumpToTreeHead(event, this)">↑ ${escapeHtml(headSummary)}</span></div></div>
            </div>`;
        }
        const searchVal = `${key ?? ""} ${val ?? "null"}`;
        return `<div class="tree-node"><div class="tree-row" data-search="${escapeHtml(searchVal)}"><span class="tree-leaf-spacer"></span>${keyHtml}${renderJSONValueHTML(val)}${copyBtn}</div></div>`;
      }

      function renderJSONTree(rawCode) {
        if (!rawCode.trim()) return `<div class="empty-hint">空白 JSON 文件</div>`;
        try {
          const parsed = JSON.parse(rawCode);
          const body = buildJSONNodeHTML(null, parsed, "$", 0);
          return `
            <div class="tree-shell">
              <div class="tree-toolbar">
                <span class="tree-title">JSON 节点树</span>
                <button class="tree-btn" onclick="window.setAllTreeNodes(false)">全部展开</button>
                <button class="tree-btn" onclick="window.setAllTreeNodes(true)">全部收起</button>
                <input class="tree-search" type="text" placeholder="搜索键名或值..." oninput="window.filterTreeNodes(this.value)" onkeydown="if(event.key==='Enter'){event.preventDefault();window.stepTreeMatch(event.shiftKey?-1:1);}" />
                <span class="tree-nav-count" id="tree-match-count"></span>
                <button class="tree-btn" title="上一个匹配" onclick="window.stepTreeMatch(-1)">↑</button>
                <button class="tree-btn" title="下一个匹配" onclick="window.stepTreeMatch(1)">↓</button>
              </div>
              <div class="tree-body">${body}</div>
            </div>`;
        } catch (err) {
          return `
            <div class="tree-shell">
              <div class="tree-error">JSON 语法暂不完整：${escapeHtml(err.message)}</div>
              <div class="code-file-body">${renderCodeLines(rawCode, "json")}</div>
            </div>`;
        }
      }

      function buildXMLNodeHTML(node, path, depth) {
        if (node.nodeType === 8) {
          return `<div class="tree-node"><div class="tree-row"><span class="tree-leaf-spacer"></span><span class="tok-com">&lt;!--${escapeHtml(node.nodeValue || "")}--&gt;</span></div></div>`;
        }
        if (node.nodeType === 3) {
          const txt = (node.nodeValue || "").trim();
          if (!txt) return "";
          return `<div class="tree-node"><div class="tree-row" data-search="${escapeHtml(txt)}"><span class="tree-leaf-spacer"></span><span class="tok-str">${escapeHtml(txt)}</span></div></div>`;
        }
        if (node.nodeType !== 1) return "";

        const tag = node.tagName;
        const attrs = Array.from(node.attributes || []).map(a =>
          ` <span class="tok-prop">${escapeHtml(a.name)}</span>=<span class="tok-str">"${escapeHtml(a.value)}"</span>`
        ).join("");
        const attrSearch = Array.from(node.attributes || []).map(a => `${a.name}=${a.value}`).join(" ");
        const curPath = `${path}/${tag}`;
        const copyBtn = `<span class="tree-path-btn" data-path="${escapeHtml(curPath)}" onclick="window.copyTreePath(this)">复制路径</span>`;

        const meaningfulChildren = Array.from(node.childNodes).filter(c =>
          c.nodeType === 1 || c.nodeType === 8 || (c.nodeType === 3 && (c.nodeValue || "").trim().length > 0)
        );

        if (meaningfulChildren.length === 0) {
          return `<div class="tree-node"><div class="tree-row" data-search="${escapeHtml(tag + " " + attrSearch)}"><span class="tree-leaf-spacer"></span><span>&lt;</span><span class="tok-tag">${escapeHtml(tag)}</span>${attrs}<span> /&gt;</span>${copyBtn}</div></div>`;
        }
        if (meaningfulChildren.length === 1 && meaningfulChildren[0].nodeType === 3) {
          const txt = (meaningfulChildren[0].nodeValue || "").trim();
          return `<div class="tree-node"><div class="tree-row" data-search="${escapeHtml(tag + " " + attrSearch + " " + txt)}"><span class="tree-leaf-spacer"></span><span>&lt;</span><span class="tok-tag">${escapeHtml(tag)}</span>${attrs}<span>&gt;</span><span class="tok-str">${escapeHtml(txt)}</span><span>&lt;/</span><span class="tok-tag">${escapeHtml(tag)}</span><span>&gt;</span>${copyBtn}</div></div>`;
        }

        const collapsedClass = depth >= 3 ? " collapsed" : "";
        const childrenHtml = meaningfulChildren.map(c => buildXMLNodeHTML(c, curPath, depth + 1)).join("");
        const countLabel = `${meaningfulChildren.length} 子节点`;
        return `
          <div class="tree-node${collapsedClass}">
            <div class="tree-row tree-head" data-search="${escapeHtml(tag + " " + attrSearch)}" onclick="window.selectTreePair(event, this)">
              <span class="tree-toggle" onclick="event.stopPropagation();window.toggleTreeNode(this)">▾</span>
              <span class="tree-brace">&lt;</span><span class="tok-tag tree-brace">${escapeHtml(tag)}</span>${attrs}<span class="tree-brace">&gt;</span>
              <span class="tree-ellipsis"><span class="tree-count">… ${countLabel}</span><span>&lt;/</span><span class="tok-tag">${escapeHtml(tag)}</span><span>&gt;</span></span>
              <span class="tree-count">${countLabel}</span>
              ${copyBtn}
            </div>
            <div class="tree-children">${childrenHtml}<div class="tree-row tree-tail" onclick="window.selectTreePair(event, this)" ondblclick="window.jumpToTreeHead(event, this)"><span class="tree-leaf-spacer"></span><span class="tree-brace">&lt;/</span><span class="tok-tag tree-brace">${escapeHtml(tag)}</span><span class="tree-brace">&gt;</span><span class="pair-jump-pill" title="定位到头部" onclick="window.jumpToTreeHead(event, this)">↑ &lt;${escapeHtml(tag)}&gt;</span></div></div>
          </div>`;
      }

      function renderXMLTree(rawCode, lang) {
        if (!rawCode.trim()) return `<div class="empty-hint">空白 ${escapeHtml(lang.toUpperCase())} 文件</div>`;
        try {
          const parser = new DOMParser();
          const doc = parser.parseFromString(rawCode, "application/xml");
          const errNode = doc.querySelector("parsererror");
          if (errNode) {
            return `
              <div class="tree-shell">
                <div class="tree-error">XML 语法暂不完整：${escapeHtml(errNode.textContent || "解析错误")}</div>
                <div class="code-file-body">${renderCodeLines(rawCode, lang)}</div>
              </div>`;
          }
          const body = buildXMLNodeHTML(doc.documentElement, "", 0);
          return `
            <div class="tree-shell">
              <div class="tree-toolbar">
                <span class="tree-title">${escapeHtml(lang.toUpperCase())} 节点树</span>
                <button class="tree-btn" onclick="window.setAllTreeNodes(false)">全部展开</button>
                <button class="tree-btn" onclick="window.setAllTreeNodes(true)">全部收起</button>
                <input class="tree-search" type="text" placeholder="搜索标签、属性或值..." oninput="window.filterTreeNodes(this.value)" onkeydown="if(event.key==='Enter'){event.preventDefault();window.stepTreeMatch(event.shiftKey?-1:1);}" />
                <span class="tree-nav-count" id="tree-match-count"></span>
                <button class="tree-btn" title="上一个匹配" onclick="window.stepTreeMatch(-1)">↑</button>
                <button class="tree-btn" title="下一个匹配" onclick="window.stepTreeMatch(1)">↓</button>
              </div>
              <div class="tree-body">${body}</div>
            </div>`;
        } catch (err) {
          return `<div class="tree-shell"><div class="tree-error">XML 解析失败：${escapeHtml(err.message)}</div></div>`;
        }
      }

      let codeBlockPairs = [];

      function computeCodePairs(rawCode, lang) {
        const rawLines = rawCode.replace(/\r\n/g, "\n").split("\n");
        const pairs = [];
        const stack = [];
        const tagStack = [];
        const isMarkup = ["html", "htm", "xml", "plist", "svg", "vue", "svelte"].includes((lang || "").toLowerCase());
        const voidTags = new Set(["area","base","br","col","embed","hr","img","input","link","meta","param","source","track","wbr"]);

        const leadingCol = (line) => {
          let c = 0;
          for (const ch of line) {
            if (ch === " ") c += 1;
            else if (ch === "\t") c += 4;
            else break;
          }
          return c;
        };

        let inBlockComment = false;
        for (let lineIdx = 0; lineIdx < rawLines.length; lineIdx++) {
          const line = rawLines[lineIdx];
          let inStr = null;
          for (let i = 0; i < line.length; i++) {
            const ch = line[i];
            const next = line[i + 1] || "";
            if (inBlockComment) {
              if (ch === "*" && next === "/") { inBlockComment = false; i++; }
              continue;
            }
            if (inStr) {
              if (ch === "\\") { i++; continue; }
              if (ch === inStr) inStr = null;
              continue;
            }
            if (ch === "/" && next === "/") break;
            if (ch === "/" && next === "*") { inBlockComment = true; i++; continue; }
            if (ch === '"' || ch === "'" || ch === "`") { inStr = ch; continue; }
            if (ch === "{" || ch === "[" || ch === "(") {
              stack.push({ ch, line: lineIdx, col: leadingCol(line) });
            } else if (ch === "}" || ch === "]" || ch === ")") {
              const want = ch === "}" ? "{" : (ch === "]" ? "[" : "(");
              for (let s = stack.length - 1; s >= 0; s--) {
                if (stack[s].ch === want) {
                  const open = stack.splice(s, 1)[0];
                  if (lineIdx > open.line) {
                    pairs.push({ open: open.line, close: lineIdx, col: Math.min(open.col, leadingCol(line)) });
                  }
                  break;
                }
              }
            }
          }
          if (isMarkup) {
            const tagRe = /<(\/?)([A-Za-z][A-Za-z0-9:-]*)([^>]*)>/g;
            let m;
            while ((m = tagRe.exec(line)) !== null) {
              const isClose = m[1] === "/";
              const name = m[2].toLowerCase();
              const selfClose = /\/\s*$/.test(m[3]) || voidTags.has(name);
              if (selfClose) continue;
              if (!isClose) {
                tagStack.push({ name, line: lineIdx, col: leadingCol(line) });
              } else {
                for (let s = tagStack.length - 1; s >= 0; s--) {
                  if (tagStack[s].name === name) {
                    const open = tagStack.splice(s, 1)[0];
                    if (lineIdx > open.line) {
                      pairs.push({ open: open.line, close: lineIdx, col: Math.min(open.col, leadingCol(line)) });
                    }
                    break;
                  }
                }
              }
            }
          }
        }
        return pairs;
      }

      function renderCodeLines(rawCode, lang) {
        codeBlockPairs = computeCodePairs(rawCode, lang);
        const pairLines = new Set();
        for (const p of codeBlockPairs) { pairLines.add(p.open); pairLines.add(p.close); }
        const highlighted = highlightCode(rawCode, lang);
        const lines = highlighted.replace(/\r\n/g, "\n").split("\n");
        return lines.map((lineHtml, idx) => {
          const cls = pairLines.has(idx) ? "code-line code-has-pair" : "code-line";
          return `<div class="${cls}" data-line="${idx}" onclick="window.selectCodePair(event, this)"><span class="line-num">${idx + 1}</span><span class="line-code">${lineHtml || " "}</span></div>`;
        }).join("");
      }

      window.selectCodePair = function(event, lineEl) {
        if (event.target && event.target.closest(".pair-jump-pill")) return;
        const body = lineEl.closest(".code-file-body");
        if (!body) return;
        const lineIdx = Number(lineEl.getAttribute("data-line"));
        const wasTail = lineEl.classList.contains("code-pair-tail");
        const wasHead = lineEl.classList.contains("code-pair-head");

        body.querySelectorAll(".code-pair-head, .code-pair-tail").forEach(el => {
          el.classList.remove("code-pair-head", "code-pair-tail");
        });
        body.querySelectorAll(".code-pair-guide, .pair-jump-pill").forEach(el => el.remove());
        if (wasTail || wasHead) return;

        const pair = codeBlockPairs.find(p => p.close === lineIdx) || codeBlockPairs.find(p => p.open === lineIdx);
        if (!pair) return;
        const openEl = body.querySelector(`.code-line[data-line="${pair.open}"]`);
        const closeEl = body.querySelector(`.code-line[data-line="${pair.close}"]`);
        if (!openEl || !closeEl) return;

        openEl.classList.add("code-pair-head");
        closeEl.classList.add("code-pair-tail");

        const top = openEl.offsetTop + openEl.offsetHeight;
        const height = Math.max(0, closeEl.offsetTop - top);
        if (height > 0) {
          const guide = document.createElement("div");
          guide.className = "code-pair-guide";
          guide.style.top = top + "px";
          guide.style.height = height + "px";
          guide.style.left = `calc(52px + ${pair.col}ch + 0.35ch)`;
          body.appendChild(guide);
        }

        const pill = document.createElement("span");
        pill.className = "pair-jump-pill";
        pill.textContent = `↑ 第 ${pair.open + 1} 行`;
        pill.title = "定位到头部";
        pill.onclick = (e) => {
          e.stopPropagation();
          openEl.scrollIntoView({ behavior: "smooth", block: "center" });
        };
        closeEl.appendChild(pill);
      };

      window.selectTreePair = function(event, rowEl) {
        if (event.target && event.target.closest(".tree-toggle, .tree-path-btn, .pair-jump-pill")) return;
        const node = rowEl.classList.contains("tree-tail")
          ? (rowEl.parentElement ? rowEl.parentElement.parentElement : null)
          : rowEl.closest(".tree-node");
        if (!node || !node.classList.contains("tree-node")) return;
        const already = node.classList.contains("pair-active");
        document.querySelectorAll(".tree-node.pair-active").forEach(n => n.classList.remove("pair-active"));
        if (!already) node.classList.add("pair-active");
      };

      window.jumpToTreeHead = function(event, el) {
        event.stopPropagation();
        const tailRow = el.closest(".tree-tail");
        const node = tailRow && tailRow.parentElement ? tailRow.parentElement.parentElement : null;
        if (!node) return;
        const head = node.querySelector(":scope > .tree-row.tree-head");
        if (head) head.scrollIntoView({ behavior: "smooth", block: "center" });
      };

      window.toggleTreeNode = function(el) {
        const node = el.closest(".tree-node");
        if (node) node.classList.toggle("collapsed");
      };

      window.setAllTreeNodes = function(collapse) {
        document.querySelectorAll(".tree-node").forEach(n => {
          if (!n.querySelector(".tree-children")) return;
          if (collapse) n.classList.add("collapsed");
          else n.classList.remove("collapsed");
        });
      };

      let treeMatches = [];
      let treeMatchIdx = 0;

      function focusTreeMatch(idx) {
        treeMatches.forEach(r => r.classList.remove("match-active"));
        const countEl = document.getElementById("tree-match-count");
        if (treeMatches.length === 0) {
          if (countEl) countEl.textContent = "";
          return;
        }
        treeMatchIdx = ((idx % treeMatches.length) + treeMatches.length) % treeMatches.length;
        const active = treeMatches[treeMatchIdx];
        active.classList.add("match-active");
        active.scrollIntoView({ behavior: "smooth", block: "center" });
        if (countEl) countEl.textContent = `${treeMatchIdx + 1}/${treeMatches.length}`;
      }

      window.stepTreeMatch = function(delta) {
        if (treeMatches.length === 0) return;
        focusTreeMatch(treeMatchIdx + delta);
      };

      window.filterTreeNodes = function(query, targetIdx, caseSensitive) {
        const rawQ = (query || "").trim();
        const q = caseSensitive ? rawQ : rawQ.toLowerCase();
        const rows = document.querySelectorAll(".tree-row[data-search]");
        rows.forEach(r => { r.classList.remove("match-hit"); r.classList.remove("match-active"); });
        treeMatches = [];
        treeMatchIdx = 0;
        const countEl = document.getElementById("tree-match-count");
        if (!q) {
          if (countEl) countEl.textContent = "";
          return;
        }
        rows.forEach(r => {
          const hayRaw = r.getAttribute("data-search") || "";
          const hay = caseSensitive ? hayRaw : hayRaw.toLowerCase();
          if (hay.includes(q)) {
            r.classList.add("match-hit");
            treeMatches.push(r);
            let p = r.parentElement;
            while (p) {
              if (p.classList && p.classList.contains("tree-node")) p.classList.remove("collapsed");
              p = p.parentElement;
            }
          }
        });
        if (treeMatches.length > 0) {
          focusTreeMatch(typeof targetIdx === "number" ? targetIdx : 0);
        } else if (countEl) {
          countEl.textContent = "0/0";
        }
      };

      function clearPreviewMarks() {
        document.querySelectorAll("mark.preview-hit").forEach(m => {
          const parent = m.parentNode;
          if (parent) {
            parent.replaceChild(document.createTextNode(m.textContent || ""), m);
            parent.normalize();
          }
        });
      }

      window.findInPreview = function(base64Query, targetIdx, caseSensitive) {
        let query = "";
        try {
          if (base64Query) {
            const bin = atob(base64Query);
            const bytes = new Uint8Array(bin.length);
            for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
            query = new TextDecoder("utf-8").decode(bytes);
          }
        } catch (_) {}

        if (document.querySelector(".tree-shell")) {
          const input = document.querySelector(".tree-search");
          if (input && input.value !== query) input.value = query;
          window.filterTreeNodes(query, targetIdx, caseSensitive);
          return;
        }

        clearPreviewMarks();
        if (!query) return;
        const root = document.getElementById("content");
        if (!root) return;
        const needle = caseSensitive ? query : query.toLowerCase();
        const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, null);
        const textNodes = [];
        let node;
        while ((node = walker.nextNode())) {
          if (!node.nodeValue) continue;
          const tag = node.parentElement ? node.parentElement.tagName : "";
          if (tag === "SCRIPT" || tag === "STYLE") continue;
          textNodes.push(node);
        }
        const marks = [];
        for (const tn of textNodes) {
          const val = tn.nodeValue;
          const hay = caseSensitive ? val : val.toLowerCase();
          if (!hay.includes(needle)) continue;
          const frag = document.createDocumentFragment();
          let last = 0;
          let pos = hay.indexOf(needle, 0);
          while (pos !== -1) {
            if (pos > last) frag.appendChild(document.createTextNode(val.slice(last, pos)));
            const mk = document.createElement("mark");
            mk.className = "preview-hit";
            mk.textContent = val.slice(pos, pos + query.length);
            frag.appendChild(mk);
            marks.push(mk);
            last = pos + query.length;
            pos = hay.indexOf(needle, last);
          }
          if (last < val.length) frag.appendChild(document.createTextNode(val.slice(last)));
          tn.parentNode.replaceChild(frag, tn);
        }
        if (marks.length > 0) {
          const idx = ((targetIdx % marks.length) + marks.length) % marks.length;
          marks[idx].classList.add("preview-active");
          marks[idx].scrollIntoView({ behavior: "smooth", block: "center" });
        }
      };

      window.copyTreePath = function(btn) {
        const path = btn.getAttribute("data-path") || "";
        if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.copyText) {
          window.webkit.messageHandlers.copyText.postMessage(path);
        } else if (navigator.clipboard && navigator.clipboard.writeText) {
          navigator.clipboard.writeText(path).catch(() => {});
        }
        const old = btn.textContent;
        btn.textContent = "已复制";
        setTimeout(() => { btn.textContent = old; }, 1100);
      };

      window.updateContent = function(base64, mode, lang) {
        try {
          const binary = atob(base64);
          const bytes = new Uint8Array(binary.length);
          for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
          const text = new TextDecoder("utf-8").decode(bytes);
          const container = document.getElementById("content");
          const lowerLang = (lang || "").toLowerCase();
          if (mode === "code") {
            if (lowerLang === "json") {
              container.innerHTML = renderJSONTree(text);
            } else if (lowerLang === "xml" || lowerLang === "plist") {
              container.innerHTML = renderXMLTree(text, lowerLang);
            } else {
              container.innerHTML = `<div class="code-file-view"><div class="code-file-body">${renderCodeLines(text, lowerLang)}</div></div>`;
            }
          } else {
            container.innerHTML = renderMarkdown(text);
          }
        } catch (e) {
          document.getElementById("content").textContent = "预览渲染失败: " + e.message;
        }
      };

      window.syncScroll = function(fraction) {
        const maxScroll = Math.max(document.documentElement.scrollHeight - window.innerHeight, 0);
        window.scrollTo({ top: maxScroll * fraction, behavior: "auto" });
      };

      window.setPreviewWidth = function(px) {
        const el = document.getElementById("content");
        if (!el) return;
        el.style.maxWidth = (px && px > 0) ? (px + "px") : "none";
      };

      window.setTheme = function(theme) {
        document.documentElement.setAttribute("data-theme", theme === "light" ? "light" : "dark");
      };

      window.copyCodeBlock = function(btn) {
        const pre = btn.closest("pre");
        const code = pre && pre.querySelector("code");
        if (!code) return;
        const text = code.textContent || "";
        if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.copyText) {
          window.webkit.messageHandlers.copyText.postMessage(text);
        } else if (navigator.clipboard && navigator.clipboard.writeText) {
          navigator.clipboard.writeText(text).catch(() => {});
        }
        const old = btn.textContent;
        btn.textContent = "已复制";
        setTimeout(() => { btn.textContent = old; }, 1200);
      };

      window.scrollToHeading = function(idx) {
        const hs = document.querySelectorAll("#content > h1, #content > h2, #content > h3, #content > h4, #content > h5, #content > h6");
        if (!hs || idx < 0 || idx >= hs.length) return;
        const el = hs[idx];
        el.scrollIntoView({ behavior: "smooth", block: "center" });
        el.classList.remove("heading-flash");
        void el.offsetWidth;
        el.classList.add("heading-flash");
        setTimeout(() => el.classList.remove("heading-flash"), 1200);
      };

      window.getExportableHTML = function(title) {
        const themeAttr = document.documentElement.getAttribute("data-theme") || "dark";
        const styleEl = document.querySelector("style");
        const css = styleEl ? styleEl.textContent : "";
        const contentEl = document.getElementById("content");
        const clone = contentEl ? contentEl.cloneNode(true) : document.createElement("article");
        clone.querySelectorAll(".uml-zoom-bar, .code-copy-btn, .tree-toolbar, .tree-path-btn, .pair-jump-pill").forEach(el => el.remove());
        return `<!DOCTYPE html>\n<html lang="zh-CN" data-theme="${themeAttr}">\n<head>\n<meta charset="UTF-8" />\n<meta name="viewport" content="width=device-width, initial-scale=1.0" />\n<title>${escapeHtml(title || "KView Export")}</title>\n<style>${css}</style>\n</head>\n<body>\n<article id="content" style="max-width:960px">${clone.innerHTML}</article>\n</body>\n</html>`;
      };
    </script>
    </body>
    </html>
    """#
}
