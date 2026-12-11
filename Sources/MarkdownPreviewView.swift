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
    var onRequestAICitation: ((Bool) -> Void)?
    var onFocus: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        onFocus?()
        super.mouseDown(with: event)
    }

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

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        let citeRefItem = NSMenuItem(
            title: "复制 AI 路径行号 (@path#L起-L止)",
            action: #selector(handleCopyAILineRef),
            keyEquivalent: ""
        )
        citeRefItem.target = self

        let citeQuoteItem = NSMenuItem(
            title: "复制 AI 引用（含选中原文）",
            action: #selector(handleCopyAIWithQuote),
            keyEquivalent: ""
        )
        citeQuoteItem.target = self

        menu.insertItem(NSMenuItem.separator(), at: 0)
        menu.insertItem(citeQuoteItem, at: 0)
        menu.insertItem(citeRefItem, at: 0)
    }

    @objc private func handleCopyAILineRef() {
        onRequestAICitation?(false)
    }

    @objc private func handleCopyAIWithQuote() {
        onRequestAICitation?(true)
    }
}

struct MarkdownPreviewView: NSViewRepresentable {
    let tabID: UUID
    let markdown: String
    var externalReloadVersion: Int = 0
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
    var previewJumpLine: Int? = nil
    var previewJumpAnchor: String? = nil
    var previewJumpHighlightTerm: String? = nil
    var previewJumpRequestID: UUID = UUID()
    var exportPDFRequestID: UUID? = nil
    var exportHTMLRequestID: UUID? = nil
    var copyRichTextRequest: CopyRichTextRequest? = nil
    var copyAICitationRequest: CopyAICitationRequest? = nil
    var documentTitle: String = "Untitled"
    var onZoomStep: ((Double) -> Void)? = nil
    var onToast: ((String) -> Void)? = nil
    var onConsumeExport: (() -> Void)? = nil
    var onConsumeRichCopy: (() -> Void)? = nil
    var onConsumeAICitation: (() -> Void)? = nil
    var onActiveHeadingChange: ((Int) -> Void)? = nil
    var onOpenRelativeLink: ((String, Bool) -> Void)? = nil
    var onReceiveAICitationSelection: ((Int, Int, String, Bool) -> Void)? = nil
    var onExternalDiffHint: ((Int?, Bool, Int) -> Void)? = nil
    var onUserScroll: ((Double) -> Void)? = nil
    var onFocus: (() -> Void)? = nil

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
        config.userContentController.add(weakHandler, name: "activeHeading")
        config.userContentController.add(weakHandler, name: "openRelativeLink")
        config.userContentController.add(weakHandler, name: "aiCitation")
        config.userContentController.add(weakHandler, name: "copyRichHTML")
        config.userContentController.add(weakHandler, name: "externalDiffReport")
        config.userContentController.add(weakHandler, name: "previewScroll")
        config.userContentController.add(weakHandler, name: "paneFocused")

        let webView = ZoomablePreviewWebView(frame: .zero, configuration: config)
        webView.onZoomStep = onZoomStep
        webView.onFocus = onFocus
        let coordinator = context.coordinator
        webView.onRequestAICitation = { [weak coordinator] includeSnippet in
            coordinator?.triggerAICitationExtraction(includeSnippet: includeSnippet)
        }
        webView.navigationDelegate = coordinator
        webView.setValue(false, forKey: "drawsBackground")
        webView.pageZoom = CGFloat(previewZoom)

        coordinator.webView = webView
        coordinator.lastTabID = tabID
        coordinator.lastExternalReloadVersion = externalReloadVersion
        coordinator.pendingMarkdown = markdown
        coordinator.pendingFileKind = fileKind
        coordinator.pendingTheme = theme
        coordinator.pendingMaxWidth = maxWidth
        coordinator.lastAppliedZoom = previewZoom
        coordinator.currentBaseURL = documentBaseURL
        coordinator.documentTitle = documentTitle
        coordinator.onToast = onToast
        coordinator.onConsumeExport = onConsumeExport
        coordinator.onConsumeRichCopy = onConsumeRichCopy
        coordinator.onConsumeAICitation = onConsumeAICitation
        coordinator.onActiveHeadingChange = onActiveHeadingChange
        coordinator.onOpenRelativeLink = onOpenRelativeLink
        coordinator.onReceiveAICitationSelection = onReceiveAICitationSelection
        coordinator.onExternalDiffHint = onExternalDiffHint
        coordinator.onUserScroll = onUserScroll
        coordinator.onFocus = onFocus
        coordinator.lastOutlineJumpID = outlineJumpRequestID
        coordinator.lastPreviewJumpID = previewJumpRequestID
        if let pdfID = exportPDFRequestID {
            coordinator.lastExportPDFID = pdfID
            coordinator.pendingExportPDF = true
        }
        if let htmlID = exportHTMLRequestID {
            coordinator.lastExportHTMLID = htmlID
            coordinator.pendingExportHTML = true
        }
        if let richReq = copyRichTextRequest {
            coordinator.lastRichCopyID = richReq.id
            coordinator.pendingRichCopyLight = richReq.forceLightPublishTheme
        }
        webView.loadHTMLString(Self.resolvedHTMLTemplate, baseURL: documentBaseURL)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        let coordinator = context.coordinator
        if let zoomWebView = webView as? ZoomablePreviewWebView {
            zoomWebView.onZoomStep = onZoomStep
            zoomWebView.onFocus = onFocus
            zoomWebView.onRequestAICitation = { [weak coordinator] includeSnippet in
                coordinator?.triggerAICitationExtraction(includeSnippet: includeSnippet)
            }
        }
        coordinator.documentTitle = documentTitle
        coordinator.onToast = onToast
        coordinator.onConsumeExport = onConsumeExport
        coordinator.onConsumeRichCopy = onConsumeRichCopy
        coordinator.onConsumeAICitation = onConsumeAICitation
        coordinator.onActiveHeadingChange = onActiveHeadingChange
        coordinator.onOpenRelativeLink = onOpenRelativeLink
        coordinator.onReceiveAICitationSelection = onReceiveAICitationSelection
        coordinator.onExternalDiffHint = onExternalDiffHint
        coordinator.onUserScroll = onUserScroll
        coordinator.onFocus = onFocus
        coordinator.updateBaseURLIfNeeded(documentBaseURL, template: Self.resolvedHTMLTemplate)
        coordinator.updateTheme(theme)
        coordinator.updateContent(markdown, kind: fileKind, tabID: tabID, externalReloadVersion: externalReloadVersion)
        coordinator.updateScroll(scrollFraction)
        coordinator.updateMaxWidth(maxWidth)
        coordinator.updateZoom(previewZoom)
        coordinator.updateFind(query: findQuery, index: findCurrentIndex, caseSensitive: findCaseSensitive, jumpID: findJumpRequestID)
        coordinator.updateOutlineJump(index: outlineJumpHeadingIndex, jumpID: outlineJumpRequestID)
        coordinator.updatePreviewJump(line: previewJumpLine, anchor: previewJumpAnchor, highlightTerm: previewJumpHighlightTerm, jumpID: previewJumpRequestID)
        coordinator.updateExports(pdfID: exportPDFRequestID, htmlID: exportHTMLRequestID)
        coordinator.updateRichCopy(request: copyRichTextRequest)
        coordinator.updateAICitation(request: copyAICitationRequest)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        weak var webView: WKWebView?
        var isLoaded = false
        var currentBaseURL: URL?
        var lastTabID: UUID?
        var lastExternalReloadVersion: Int = 0
        var documentTitle: String = "Untitled"
        var onToast: ((String) -> Void)?
        var onConsumeExport: (() -> Void)?
        var onConsumeRichCopy: (() -> Void)?
        var onConsumeAICitation: (() -> Void)?
        var onActiveHeadingChange: ((Int) -> Void)?
        var onOpenRelativeLink: ((String, Bool) -> Void)?
        var onReceiveAICitationSelection: ((Int, Int, String, Bool) -> Void)?
        var onExternalDiffHint: ((Int?, Bool, Int) -> Void)?
        var onUserScroll: ((Double) -> Void)?
        var onFocus: (() -> Void)?
        var pendingMarkdown: String = ""
        var pendingFileKind: FileKind = .markdown
        var pendingTheme: AppTheme = .dark
        var pendingMaxWidth: Double = 0
        var pendingExternalReload: Bool = false
        private var lastRenderedMarkdown: String = ""
        private var lastRenderedKind: FileKind?
        private var lastAppliedTheme: AppTheme?
        private var lastScrollFraction: Double = -1
        private var lastUserReportedFraction: Double = -1
        private var lastUserScrollAt: Date = .distantPast
        private var lastAppliedMaxWidth: Double = -1
        private var debounceWorkItem: DispatchWorkItem?
        var lastOutlineJumpID: UUID?
        var lastPreviewJumpID: UUID?
        var pendingPreviewJump: (line: Int?, anchor: String?, term: String?)? = nil
        var lastExportPDFID: UUID?
        var lastExportHTMLID: UUID?
        var lastRichCopyID: UUID?
        var lastAICitationID: UUID?
        var pendingExportPDF: Bool = false
        var pendingExportHTML: Bool = false
        var pendingRichCopyLight: Bool? = nil

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "activeHeading", let num = message.body as? NSNumber {
                onActiveHeadingChange?(num.intValue)
                return
            }
            if message.name == "paneFocused" {
                onFocus?()
                return
            }
            if message.name == "previewScroll", let num = message.body as? NSNumber {
                let frac = min(max(num.doubleValue, 0.0), 1.0)
                lastUserReportedFraction = frac
                lastScrollFraction = frac
                lastUserScrollAt = Date()
                onUserScroll?(frac)
                return
            }
            if message.name == "openRelativeLink" {
                if let dict = message.body as? [String: Any], let href = dict["href"] as? String {
                    let inSplit = (dict["inSplit"] as? Bool) ?? false
                    onOpenRelativeLink?(href, inSplit)
                } else if let href = message.body as? String {
                    onOpenRelativeLink?(href, false)
                }
                return
            }
            if message.name == "aiCitation", let dict = message.body as? [String: Any] {
                let sLine = (dict["startLine"] as? Int) ?? 1
                let eLine = (dict["endLine"] as? Int) ?? sLine
                let snippet = (dict["snippet"] as? String) ?? ""
                let includeSnippet = (dict["includeSnippet"] as? Bool) ?? false
                onReceiveAICitationSelection?(sLine, eLine, snippet, includeSnippet)
                return
            }
            if message.name == "externalDiffReport", let dict = message.body as? [String: Any] {
                let changedCount = (dict["changedCount"] as? Int) ?? 0
                let outLine = dict["outOfViewLine"] as? Int
                let isAbove = (dict["isAbove"] as? Bool) ?? false
                onExternalDiffHint?(outLine, isAbove, changedCount)
                return
            }
            if message.name == "copyRichHTML", let dict = message.body as? [String: Any], let html = dict["html"] as? String {
                let plain = (dict["text"] as? String) ?? ""
                let lightMode = (dict["lightPublish"] as? Bool) ?? true
                let pb = NSPasteboard.general
                pb.clearContents()
                if let htmlData = html.data(using: .utf8) {
                    pb.setData(htmlData, forType: .html)
                }
                pb.setString(plain, forType: .string)
                onToast?(lightMode ? "已复制富文本（公众号 / 飞书白底排版）" : "已按当前主题复制富文本")
                return
            }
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
            let isExt = pendingExternalReload
            pendingExternalReload = false
            renderNow(pendingMarkdown, kind: pendingFileKind, isExternalReload: isExt, resetFingerprints: !isExt)
            if let jump = pendingPreviewJump {
                pendingPreviewJump = nil
                executePreviewJump(line: jump.line, anchor: jump.anchor, highlightTerm: jump.term)
            }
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
            if let forceLight = pendingRichCopyLight {
                pendingRichCopyLight = nil
                DispatchQueue.main.async { [weak self] in
                    self?.onConsumeRichCopy?()
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                    self?.triggerRichTextCopy(forceLightPublishTheme: forceLight)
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
                if url.isFileURL {
                    let inSplit = NSEvent.modifierFlags.contains(.option)
                    let basePath = currentBaseURL?.standardizedFileURL.path ?? ""
                    let targetPath = url.standardizedFileURL.path
                    if !basePath.isEmpty && targetPath.hasPrefix(basePath) {
                        var rel = String(targetPath.dropFirst(basePath.count))
                        if rel.hasPrefix("/") { rel.removeFirst() }
                        if let frag = url.fragment, !frag.isEmpty {
                            rel += "#\(frag)"
                        }
                        onOpenRelativeLink?(rel, inSplit)
                    } else {
                        onOpenRelativeLink?(targetPath, inSplit)
                    }
                    decisionHandler(.cancel)
                    return
                }
                NSWorkspace.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func updateContent(_ text: String, kind: FileKind, tabID: UUID, externalReloadVersion: Int) {
            let tabChanged = (lastTabID != tabID)
            let isExternalReload = !tabChanged && (externalReloadVersion != lastExternalReloadVersion)
            lastTabID = tabID
            lastExternalReloadVersion = externalReloadVersion
            pendingMarkdown = text
            pendingFileKind = kind
            if isExternalReload {
                pendingExternalReload = true
            }
            guard isLoaded else { return }
            if !tabChanged && !isExternalReload && text == lastRenderedMarkdown && kind == lastRenderedKind { return }

            debounceWorkItem?.cancel()
            if tabChanged {
                pendingExternalReload = false
                lastScrollFraction = -1
                renderNow(text, kind: kind, isExternalReload: false, resetFingerprints: true)
                webView?.evaluateJavaScript("window.scrollTo(0, 0);", completionHandler: nil)
                return
            }
            if isExternalReload {
                pendingExternalReload = false
                renderNow(text, kind: kind, isExternalReload: true, resetFingerprints: false)
                return
            }
            let delay: TimeInterval
            let length = text.utf16.count
            if length > 50_000 {
                delay = 0.24
            } else if length > 12_000 || text.contains("```mermaid") || text.contains("```plantuml") || text.contains("@startuml") {
                delay = 0.15
            } else {
                delay = 0.05
            }
            let item = DispatchWorkItem { [weak self] in
                self?.renderNow(text, kind: kind, isExternalReload: false, resetFingerprints: false)
            }
            debounceWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        }

        private func renderNow(_ text: String, kind: FileKind, isExternalReload: Bool, resetFingerprints: Bool) {
            guard isLoaded, let webView = webView else { return }
            lastRenderedMarkdown = text
            lastRenderedKind = kind
            let base64 = Data(text.utf8).base64EncodedString()
            let extFlag = isExternalReload ? "true" : "false"
            let resetFlag = resetFingerprints ? "true" : "false"
            switch kind {
            case .markdown:
                webView.evaluateJavaScript("window.updateContent('\(base64)', 'markdown', '', \(extFlag), \(resetFlag));", completionHandler: nil)
            case .code(let lang):
                let escapedLang = lang.replacingOccurrences(of: "'", with: "")
                webView.evaluateJavaScript("window.updateContent('\(base64)', 'code', '\(escapedLang)', \(extFlag), \(resetFlag));", completionHandler: nil)
            case .image, .pdf:
                break
            }
        }

        func updateScroll(_ fraction: Double) {
            guard isLoaded, let webView = webView else { return }
            if Date().timeIntervalSince(lastUserScrollAt) < 0.14 && abs(fraction - lastUserReportedFraction) < 0.015 {
                return
            }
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

        func updatePreviewJump(line: Int?, anchor: String?, highlightTerm: String?, jumpID: UUID) {
            guard jumpID != lastPreviewJumpID else { return }
            lastPreviewJumpID = jumpID
            guard line != nil || (anchor != nil && !(anchor?.isEmpty ?? true)) else { return }
            if isLoaded {
                executePreviewJump(line: line, anchor: anchor, highlightTerm: highlightTerm)
            } else {
                pendingPreviewJump = (line, anchor, highlightTerm)
            }
        }

        private func executePreviewJump(line: Int?, anchor: String?, highlightTerm: String?) {
            guard let webView = webView else { return }
            if let line = line {
                let termB64 = Data((highlightTerm ?? "").utf8).base64EncodedString()
                webView.evaluateJavaScript("window.scrollToSourceLine(\(line), '\(termB64)');", completionHandler: nil)
            } else if let anchor = anchor, !anchor.isEmpty {
                let anchorB64 = Data(anchor.utf8).base64EncodedString()
                webView.evaluateJavaScript("window.scrollToAnchorSlug('\(anchorB64)');", completionHandler: nil)
            }
        }

        func updateRichCopy(request: CopyRichTextRequest?) {
            guard let req = request, req.id != lastRichCopyID else { return }
            lastRichCopyID = req.id
            if isLoaded {
                DispatchQueue.main.async { [weak self] in
                    self?.onConsumeRichCopy?()
                }
                triggerRichTextCopy(forceLightPublishTheme: req.forceLightPublishTheme)
            } else {
                pendingRichCopyLight = req.forceLightPublishTheme
            }
        }

        private func triggerRichTextCopy(forceLightPublishTheme: Bool) {
            guard let webView = webView else { return }
            webView.evaluateJavaScript("window.copyAsRichText(\(forceLightPublishTheme ? "true" : "false"));", completionHandler: nil)
        }

        func updateAICitation(request: CopyAICitationRequest?) {
            guard let req = request, req.id != lastAICitationID else { return }
            lastAICitationID = req.id
            DispatchQueue.main.async { [weak self] in
                self?.onConsumeAICitation?()
            }
            if isLoaded {
                triggerAICitationExtraction(includeSnippet: req.includeSnippet)
            }
        }

        func triggerAICitationExtraction(includeSnippet: Bool) {
            guard isLoaded, let webView = webView else { return }
            webView.evaluateJavaScript("window.extractAICitation(\(includeSnippet ? "true" : "false"));", completionHandler: nil)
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

    static let resolvedHTMLTemplate: String = htmlTemplate.replacingOccurrences(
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
        --bg: #2A2F3A;
        --surface: #333947;
        --border: #434B5D;
        --subtle-border: rgba(255,255,255,0.09);
        --text: #DFE5F0;
        --heading: #F1F4FA;
        --strong: #F5F7FC;
        --muted: #A0AABF;
        --accent: #77ADFF;
        --quote-bg: rgba(119, 173, 255, 0.10);
        --quote-text: #C8D0E0;
        --inline-code-bg: rgba(255, 255, 255, 0.095);
        --inline-code-text: #ECC589;
        --code-bg: #232832;
        --code-header: #282E3A;
        --code-text: #DFE5F0;
        --table-stripe: rgba(255, 255, 255, 0.03);
        --uml-bg: #242934;
        --pair-active-bg: rgba(111, 166, 255, 0.16);
        --md-highlight-bg: rgba(245, 194, 66, 0.28);
        --tok-kw: #C982E0;
        --tok-str: #9EC881;
        --tok-com: #8E98AC;
        --tok-num: #D7A16E;
        --tok-type: #E8C582;
        --tok-fn: #6AB5F3;
        --tok-prop: #5FBCC8;
        --tok-tag: #E4747D;
      }
      html[data-theme="nord"] {
        color-scheme: dark;
        --bg: #2E3440;
        --surface: #3B4252;
        --border: #4C566A;
        --subtle-border: rgba(216, 222, 233, 0.10);
        --text: #ECEFF4;
        --heading: #F5F7FA;
        --strong: #FFFFFF;
        --muted: #A8B4CA;
        --accent: #88C0D0;
        --quote-bg: rgba(136, 192, 208, 0.11);
        --quote-text: #D8DEE9;
        --inline-code-bg: rgba(216, 222, 233, 0.10);
        --inline-code-text: #EBCB8B;
        --code-bg: #262B36;
        --code-header: #2B303C;
        --code-text: #ECEFF4;
        --table-stripe: rgba(216, 222, 233, 0.035);
        --uml-bg: #272C36;
        --pair-active-bg: rgba(136, 192, 208, 0.17);
        --md-highlight-bg: rgba(235, 203, 139, 0.26);
        --tok-kw: #B48EAD;
        --tok-str: #A3BE8C;
        --tok-com: #8C9BB6;
        --tok-num: #D08770;
        --tok-type: #EBCB8B;
        --tok-fn: #88C0D0;
        --tok-prop: #8FBCBB;
        --tok-tag: #BF616A;
      }
      html[data-theme="forest"] {
        color-scheme: dark;
        --bg: #29312D;
        --surface: #343E39;
        --border: #46534C;
        --subtle-border: rgba(227, 219, 200, 0.10);
        --text: #E3DBC8;
        --heading: #F1EAD8;
        --strong: #F7F1E1;
        --muted: #A0AEA2;
        --accent: #A7C080;
        --quote-bg: rgba(167, 192, 128, 0.11);
        --quote-text: #C4BCAA;
        --inline-code-bg: rgba(227, 219, 200, 0.095);
        --inline-code-text: #DBBC7F;
        --code-bg: #232A27;
        --code-header: #272F2B;
        --code-text: #E3DBC8;
        --table-stripe: rgba(227, 219, 200, 0.03);
        --uml-bg: #242B28;
        --pair-active-bg: rgba(167, 192, 128, 0.17);
        --md-highlight-bg: rgba(219, 188, 127, 0.26);
        --tok-kw: #D699B6;
        --tok-str: #A7C080;
        --tok-com: #8D9B91;
        --tok-num: #E69875;
        --tok-type: #DBBC7F;
        --tok-fn: #7FBBB3;
        --tok-prop: #83C092;
        --tok-tag: #E67E80;
      }
      html[data-theme="midnight"] {
        color-scheme: dark;
        --bg: #1A1D2A;
        --surface: #23283B;
        --border: #333A56;
        --subtle-border: rgba(169, 180, 214, 0.11);
        --text: #DCE3F8;
        --heading: #EEF2FF;
        --strong: #FFFFFF;
        --muted: #8E9AC0;
        --accent: #7AA2F7;
        --quote-bg: rgba(122, 162, 247, 0.11);
        --quote-text: #A9B4D6;
        --inline-code-bg: rgba(122, 162, 247, 0.12);
        --inline-code-text: #E0AF68;
        --code-bg: #151823;
        --code-header: #191C29;
        --code-text: #DCE3F8;
        --table-stripe: rgba(169, 180, 214, 0.035);
        --uml-bg: #161924;
        --pair-active-bg: rgba(122, 162, 247, 0.18);
        --md-highlight-bg: rgba(224, 175, 104, 0.26);
        --tok-kw: #BB9AF7;
        --tok-str: #9ECE6A;
        --tok-com: #7D89AE;
        --tok-num: #FF9E64;
        --tok-type: #E0AF68;
        --tok-fn: #7AA2F7;
        --tok-prop: #7DCFFF;
        --tok-tag: #F7768E;
      }
      html[data-theme="light"] {
        color-scheme: light;
        --bg: #F5F6F9;
        --surface: #ECEFF4;
        --border: #DBE0EA;
        --subtle-border: rgba(15, 23, 42, 0.08);
        --text: #252A35;
        --heading: #161B26;
        --strong: #131822;
        --muted: #586273;
        --accent: #1E58C8;
        --quote-bg: rgba(34, 98, 216, 0.06);
        --quote-text: #475569;
        --inline-code-bg: rgba(15, 23, 42, 0.065);
        --inline-code-text: #B0540C;
        --code-bg: #ECEFF5;
        --code-header: #E4E8F0;
        --code-text: #252A35;
        --table-stripe: rgba(15, 23, 42, 0.024);
        --uml-bg: #EFF2F7;
        --pair-active-bg: rgba(37, 99, 235, 0.10);
        --md-highlight-bg: rgba(245, 184, 46, 0.36);
        --svg-node-bg: #FFFFFF;
        --svg-node-border: #CBD5E1;
        --svg-lane-bg: #EEF2F8;
        --svg-title-text: #1E293B;
        --svg-sub-text: #475569;
        --svg-cluster-fill: rgba(37, 99, 235, 0.045);
        --svg-cluster-stroke: #94A3B8;
        --tok-kw: #9636A4;
        --tok-str: #1D7C38;
        --tok-com: #5B6578;
        --tok-num: #B0540C;
        --tok-type: #966605;
        --tok-fn: #2064CE;
        --tok-prop: #11748F;
        --tok-tag: #CA2733;
      }
      html[data-theme="sepia"] {
        color-scheme: light;
        --bg: #F4EEE1;
        --surface: #EAE2D2;
        --border: #DDD3BF;
        --subtle-border: rgba(71, 54, 31, 0.10);
        --text: #332B23;
        --heading: #231C15;
        --strong: #1E1812;
        --muted: #635445;
        --accent: #94471C;
        --quote-bg: rgba(164, 83, 36, 0.075);
        --quote-text: #5B4E40;
        --inline-code-bg: rgba(71, 54, 31, 0.08);
        --inline-code-text: #96491E;
        --code-bg: #ECE4D3;
        --code-header: #E4DAC6;
        --code-text: #332B23;
        --table-stripe: rgba(71, 54, 31, 0.03);
        --uml-bg: #EFE8D8;
        --pair-active-bg: rgba(164, 83, 36, 0.11);
        --md-highlight-bg: rgba(245, 184, 46, 0.36);
        --svg-node-bg: #FAF5EB;
        --svg-node-border: #CFC3AC;
        --svg-lane-bg: #EDE5D4;
        --svg-title-text: #2B231B;
        --svg-sub-text: #4E4032;
        --svg-cluster-fill: rgba(164, 83, 36, 0.055);
        --svg-cluster-stroke: #B5A58B;
        --tok-kw: #883C7C;
        --tok-str: #3A773C;
        --tok-com: #6B5D4E;
        --tok-num: #AE571D;
        --tok-type: #956615;
        --tok-fn: #2D6496;
        --tok-prop: #257474;
        --tok-tag: #B43732;
      }
      html[data-theme="sage"] {
        color-scheme: light;
        --bg: #EEF4EF;
        --surface: #E3ECE5;
        --border: #CFDDD2;
        --subtle-border: rgba(31, 61, 43, 0.09);
        --text: #1F2E26;
        --heading: #14221B;
        --strong: #101B15;
        --muted: #4B6155;
        --accent: #1B6B4A;
        --quote-bg: rgba(35, 122, 87, 0.075);
        --quote-text: #3E5448;
        --inline-code-bg: rgba(31, 61, 43, 0.075);
        --inline-code-text: #1F6E3D;
        --code-bg: #E5EEE7;
        --code-header: #DCE7DF;
        --code-text: #1F2E26;
        --table-stripe: rgba(31, 61, 43, 0.028);
        --uml-bg: #E8F0EA;
        --pair-active-bg: rgba(35, 122, 87, 0.12);
        --md-highlight-bg: rgba(235, 200, 74, 0.36);
        --svg-node-bg: #F7FBF8;
        --svg-node-border: #BED0C3;
        --svg-lane-bg: #E1ECE4;
        --svg-title-text: #14221B;
        --svg-sub-text: #3E5448;
        --svg-cluster-fill: rgba(35, 122, 87, 0.055);
        --svg-cluster-stroke: #95B29F;
        --tok-kw: #7D3B8A;
        --tok-str: #1F6E3D;
        --tok-com: #52685B;
        --tok-num: #B05717;
        --tok-type: #8D6412;
        --tok-fn: #1B667D;
        --tok-prop: #1E7569;
        --tok-tag: #BA3A3A;
      }
      html[data-theme="rose"] {
        color-scheme: light;
        --bg: #FAF4ED;
        --surface: #F2E9E1;
        --border: #E5D9CE;
        --subtle-border: rgba(87, 56, 71, 0.09);
        --text: #39324B;
        --heading: #292338;
        --strong: #211C2E;
        --muted: #625A73;
        --accent: #9A3D58;
        --quote-bg: rgba(180, 99, 122, 0.075);
        --quote-text: #5B526E;
        --inline-code-bg: rgba(87, 56, 71, 0.075);
        --inline-code-text: #9E4761;
        --code-bg: #F3EBE3;
        --code-header: #EBE1D7;
        --code-text: #39324B;
        --table-stripe: rgba(87, 56, 71, 0.028);
        --uml-bg: #F5EDE6;
        --pair-active-bg: rgba(180, 99, 122, 0.12);
        --md-highlight-bg: rgba(234, 157, 52, 0.28);
        --svg-node-bg: #FFFBF7;
        --svg-node-border: #DFCFC3;
        --svg-lane-bg: #EFE5DC;
        --svg-title-text: #292338;
        --svg-sub-text: #5B526E;
        --svg-cluster-fill: rgba(180, 99, 122, 0.055);
        --svg-cluster-stroke: #C8B2B8;
        --tok-kw: #907AA9;
        --tok-str: #286983;
        --tok-com: #68607A;
        --tok-num: #EA9D34;
        --tok-type: #C27A22;
        --tok-fn: #B4637A;
        --tok-prop: #56949F;
        --tok-tag: #C24D64;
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
        background: var(--pair-active-bg);
        box-shadow: inset 2px 0 0 var(--accent);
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
      html[data-scheme="light"] .uml-box svg rect[fill="#1C1F2B"],
      html[data-scheme="light"] .uml-box svg rect[fill="#1B1D26"],
      html[data-scheme="light"] .uml-box svg rect[fill="#1E212E"],
      html[data-scheme="light"] .uml-box svg polygon[fill="#1E212E"] {
        fill: var(--svg-node-bg);
        stroke: var(--svg-node-border);
      }
      html[data-scheme="light"] .uml-box svg path[fill="#232736"] { fill: var(--svg-lane-bg); }
      html[data-scheme="light"] .uml-box svg path[fill="#13141A"] { fill: var(--uml-bg); }
      html[data-scheme="light"] .uml-box svg rect[fill="#1B1D27"],
      html[data-scheme="light"] .uml-box svg rect[fill="#1C1E28"] {
        fill: var(--svg-node-bg);
        stroke: var(--svg-node-border);
      }
      html[data-scheme="light"] .uml-box svg rect[stroke-dasharray="5 4"] {
        fill: var(--svg-cluster-fill);
        fill-opacity: 1;
        stroke: var(--svg-cluster-stroke);
      }
      html[data-scheme="light"] .uml-box svg text[fill="#E6E9F4"],
      html[data-scheme="light"] .uml-box svg text[fill="#EEF0F8"] { fill: var(--svg-title-text); }
      html[data-scheme="light"] .uml-box svg text[fill="#C8CDD9"],
      html[data-scheme="light"] .uml-box svg text[fill="#B7C5E8"],
      html[data-scheme="light"] .uml-box svg text[fill="#A9B1D6"],
      html[data-scheme="light"] .uml-box svg text[fill="#B6C2E8"],
      html[data-scheme="light"] .uml-box svg text[fill="#8B96B8"],
      html[data-scheme="light"] .uml-box svg text[fill="#9AA2BC"] { fill: var(--svg-sub-text); }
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
        background: var(--pair-active-bg);
        box-shadow: inset 2px 0 0 var(--accent);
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
      /* YAML Frontmatter Card */
      details.frontmatter-card {
        background: var(--surface);
        border: 1px solid var(--border);
        border-radius: 10px;
        padding: 8px 14px;
        margin: 0 0 1.4em;
        font-size: 12.5px;
      }
      details.frontmatter-card > summary {
        cursor: pointer;
        user-select: none;
        font-weight: 600;
        color: var(--muted);
        font-size: 11.5px;
        letter-spacing: 0.03em;
        outline: none;
      }
      .frontmatter-grid {
        display: grid;
        grid-template-columns: minmax(84px, max-content) 1fr;
        gap: 5px 14px;
        margin-top: 8px;
        padding-top: 8px;
        border-top: 1px solid var(--subtle-border);
      }
      .fm-key {
        font-family: "SF Mono", Menlo, monospace;
        font-size: 11.5px;
        color: var(--muted);
      }
      .fm-val { color: var(--text); word-break: break-word; }
      .fm-tag {
        display: inline-block;
        padding: 1px 7px;
        margin: 1px 4px 1px 0;
        border-radius: 999px;
        font-size: 11px;
        background: var(--inline-code-bg);
        color: var(--accent);
        border: 1px solid var(--subtle-border);
      }
      /* GitHub Alerts */
      .md-alert {
        margin: 1.05em 0;
        padding: 11px 16px;
        border-left: 3.5px solid var(--accent);
        border-radius: 0 9px 9px 0;
        background: var(--quote-bg);
      }
      .md-alert-title {
        display: flex;
        align-items: center;
        gap: 7px;
        font-weight: 600;
        font-size: 0.94em;
        margin-bottom: 4px;
      }
      .md-alert-title svg { width: 15px; height: 15px; flex-shrink: 0; }
      .md-alert-body > p:first-child { margin-top: 0.15em; }
      .md-alert-body > p:last-child { margin-bottom: 0.1em; }
      .md-alert-note { border-left-color: #4C8BF5; background: rgba(76, 139, 245, 0.09); }
      .md-alert-note .md-alert-title { color: #4C8BF5; }
      .md-alert-tip { border-left-color: #34A853; background: rgba(52, 168, 83, 0.09); }
      .md-alert-tip .md-alert-title { color: #34A853; }
      .md-alert-important { border-left-color: #9B67E6; background: rgba(155, 103, 230, 0.09); }
      .md-alert-important .md-alert-title { color: #9B67E6; }
      .md-alert-warning { border-left-color: #D98A1C; background: rgba(217, 138, 28, 0.10); }
      .md-alert-warning .md-alert-title { color: #D98A1C; }
      .md-alert-caution { border-left-color: #DC4C46; background: rgba(220, 76, 70, 0.10); }
      .md-alert-caution .md-alert-title { color: #DC4C46; }
      /* Highlight, MathML & Footnotes */
      mark.md-highlight {
        background: var(--md-highlight-bg);
        color: inherit;
        padding: 1px 4px;
        border-radius: 4px;
      }
      .math-block {
        margin: 1.05em 0;
        padding: 10px 14px;
        overflow-x: auto;
        text-align: center;
        font-size: 1.08em;
      }
      .math-inline {
        font-size: 1.03em;
        padding: 0 1px;
      }
      sup.footnote-ref { font-size: 0.76em; line-height: 0; margin: 0 1px; }
      sup.footnote-ref a {
        padding: 0 3px;
        border-radius: 4px;
        background: var(--inline-code-bg);
      }
      .footnotes-section {
        margin-top: 2.4em;
        font-size: 0.88em;
        color: var(--muted);
      }
      .footnotes-section ol { padding-left: 1.5em; }
      .footnotes-section li { margin: 0.4em 0; }
      .footnote-backref { margin-left: 6px; font-size: 0.92em; user-select: none; }
      /* AI External Hot-Reload Diff Flash & Jump Flash */
      @keyframes aiDiffPulse {
        0% { background-color: rgba(119, 173, 255, 0.24); box-shadow: inset 3px 0 0 var(--accent); }
        65% { background-color: rgba(119, 173, 255, 0.14); box-shadow: inset 3px 0 0 var(--accent); }
        100% { background-color: transparent; box-shadow: inset 0 0 0 transparent; }
      }
      .ai-diff-flash {
        animation: aiDiffPulse 2.6s ease-out forwards;
        border-radius: 5px;
      }
      .line-jump-flash {
        background-color: rgba(242, 169, 59, 0.25) !important;
        box-shadow: inset 3px 0 0 var(--accent);
        transition: background-color 0.6s ease;
      }
      /* Inline Image Zoomable & Lightbox */
      img.md-zoomable-img {
        cursor: zoom-in;
        transition: transform 0.14s ease, box-shadow 0.14s ease;
      }
      img.md-zoomable-img:hover {
        box-shadow: 0 4px 18px rgba(0, 0, 0, 0.18);
      }
      #img-lightbox {
        position: fixed;
        inset: 0;
        z-index: 9999;
        display: none;
        align-items: center;
        justify-content: center;
        flex-direction: column;
        background: rgba(14, 17, 24, 0.82);
        backdrop-filter: blur(10px);
        -webkit-backdrop-filter: blur(10px);
      }
      #img-lightbox.open { display: flex; }
      #img-lightbox-stage {
        max-width: 92vw;
        max-height: 82vh;
        overflow: auto;
        display: flex;
        align-items: center;
        justify-content: center;
      }
      #img-lightbox-target {
        max-width: 90vw;
        max-height: 80vh;
        margin: 0;
        border-radius: 10px;
        box-shadow: 0 16px 48px rgba(0, 0, 0, 0.45);
        transform-origin: center center;
        transition: transform 0.12s ease-out;
      }
      .lightbox-bar {
        margin-top: 14px;
        display: inline-flex;
        align-items: center;
        gap: 8px;
        padding: 5px 12px;
        border-radius: 999px;
        background: rgba(32, 37, 48, 0.88);
        border: 1px solid rgba(255, 255, 255, 0.14);
        color: #E6ECF8;
        font-size: 12px;
      }
      .lightbox-btn {
        background: rgba(255, 255, 255, 0.10);
        color: #F1F5F9;
        border: none;
        border-radius: 999px;
        padding: 2px 9px;
        font-size: 11.5px;
        cursor: pointer;
      }
      .lightbox-btn:hover { background: rgba(255, 255, 255, 0.22); }
      /* ===== Presentation Mode Styles ===== */
      html.presentation-mode,
      html.presentation-mode body {
        font-size: calc(20px * var(--pres-scale, 1));
        line-height: 1.65;
        height: 100%;
      }
      html.presentation-mode:not(.pres-continuous),
      html.presentation-mode:not(.pres-continuous) body {
        overflow: hidden;
      }
      html.presentation-mode #content {
        max-width: none;
        padding: 0;
        margin: 0;
        width: 100%;
        min-height: 100vh;
      }
      html.presentation-mode.pres-continuous #content {
        max-width: 1060px;
        margin: 0 auto;
        padding: 56px 56px 120px;
      }
      .pres-stage {
        width: 100vw;
        height: 100vh;
        overflow-y: auto;
        overflow-x: hidden;
        padding: 56px 7vw 76px;
        display: flex;
        flex-direction: column;
        align-items: center;
      }
      .pres-slide {
        width: 100%;
        max-width: 1180px;
        margin: auto 0;
        animation: presSlideIn 0.22s cubic-bezier(0.22, 1, 0.36, 1) both;
      }
      .pres-slide.pres-from-prev {
        animation-name: presSlideInPrev;
      }
      @keyframes presSlideIn {
        from { opacity: 0; transform: translateY(10px); }
        to { opacity: 1; transform: translateY(0); }
      }
      @keyframes presSlideInPrev {
        from { opacity: 0; transform: translateY(-10px); }
        to { opacity: 1; transform: translateY(0); }
      }
      .pres-slide > *:first-child { margin-top: 0 !important; }
      .pres-slide > *:last-child { margin-bottom: 0 !important; }
      .pres-slide h1 { font-size: 2.05em; border-bottom-width: 2px; margin-bottom: 0.55em; }
      .pres-slide h2 { font-size: 1.55em; margin-bottom: 0.5em; }
      .pres-slide h3 { font-size: 1.24em; }
      .pres-slide pre code { font-size: 0.78em; }
      .pres-slide table { font-size: 0.90em; }
      .pres-slide.pres-cover {
        text-align: center;
        display: flex;
        flex-direction: column;
        align-items: center;
        justify-content: center;
        min-height: 56vh;
      }
      .pres-slide.pres-cover h1 {
        font-size: 2.65em;
        border-bottom: none;
        padding-bottom: 0;
        margin-bottom: 0.35em;
        letter-spacing: -0.015em;
      }
      .pres-slide.pres-cover h2 {
        font-size: 1.85em;
        border-bottom: none;
        padding-bottom: 0;
        margin-bottom: 0.35em;
      }
      .pres-slide.pres-cover h1::after,
      .pres-slide.pres-cover h2::after {
        content: "";
        display: block;
        width: 72px;
        height: 4px;
        border-radius: 999px;
        background: var(--accent);
        margin: 0.38em auto 0;
        opacity: 0.9;
      }
      .pres-slide.pres-cover p {
        font-size: 1.12em;
        color: var(--quote-text);
        max-width: 780px;
      }
      .pres-slide.pres-cover blockquote {
        text-align: left;
        max-width: 780px;
      }
      .pres-cover-meta {
        margin-top: 1.4em;
        display: inline-flex;
        flex-wrap: wrap;
        gap: 10px;
        justify-content: center;
      }
      .pres-meta-pill {
        padding: 4px 12px;
        border-radius: 999px;
        font-size: 0.72em;
        background: var(--surface);
        color: var(--muted);
        border: 1px solid var(--border);
      }
      html.presentation-mode .uml-box {
        padding: 10px 14px 14px;
        margin: 0.9em 0;
      }
      html.presentation-mode .uml-box-header {
        opacity: 0.18;
        transition: opacity 0.16s ease;
        margin-bottom: 6px;
      }
      html.presentation-mode .uml-box:hover .uml-box-header {
        opacity: 1;
      }
      html.presentation-mode .uml-box svg {
        max-height: 58vh;
        max-width: 100%;
        width: auto;
        height: auto;
      }
      html.presentation-mode img:not(#img-lightbox-target) {
        max-height: 60vh;
        width: auto;
        max-width: 100%;
        object-fit: contain;
        display: block;
        margin-left: auto;
        margin-right: auto;
      }
      html.presentation-mode[data-theme="sepia"] .pres-slide.pres-cover h1,
      html.presentation-mode[data-theme="rose"] .pres-slide.pres-cover h1 {
        font-family: "New York", "Songti SC", Georgia, serif;
      }
      @media (prefers-reduced-motion: reduce) {
        .pres-slide,
        .pres-slide.pres-from-prev {
          animation: none !important;
        }
        .ai-diff-flash {
          animation: none !important;
          background-color: rgba(119, 173, 255, 0.14);
          box-shadow: inset 3px 0 0 var(--accent);
        }
        h1, h2, h3, h4, h5, h6,
        img.md-zoomable-img,
        #img-lightbox-target {
          transition: none !important;
        }
        #img-lightbox {
          backdrop-filter: none;
          -webkit-backdrop-filter: none;
          background: rgba(14, 17, 24, 0.94);
        }
      }
      @media (prefers-contrast: more) {
        pre, .uml-box, .code-file-view, details.frontmatter-card {
          border-width: 1.5px;
        }
        a { text-decoration: underline; }
      }
    </style>
    </head>
    <body>
    <article id="content"></article>
    <div id="img-lightbox" onclick="window.closeImageLightbox(event)">
      <div id="img-lightbox-stage">
        <img id="img-lightbox-target" alt="" />
      </div>
      <div class="lightbox-bar" onclick="event.stopPropagation()">
        <span id="img-lightbox-caption" style="max-width:260px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;opacity:0.82;"></span>
        <button class="lightbox-btn" onclick="window.stepLightboxZoom(-0.25)">−</button>
        <span id="img-lightbox-zoom" style="font-family:'SF Mono',Menlo,monospace;min-width:42px;text-align:center;">100%</span>
        <button class="lightbox-btn" onclick="window.stepLightboxZoom(0.25)">+</button>
        <button class="lightbox-btn" onclick="window.stepLightboxZoom(0)">重置</button>
        <button class="lightbox-btn" onclick="window.closeImageLightbox()">关闭 (Esc)</button>
      </div>
    </div>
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
          if (m.startsWith("+")) return `<tspan fill="var(--tok-str)">+</tspan>${esc.slice(1)}`;
          if (m.startsWith("-")) return `<tspan fill="var(--tok-tag)">-</tspan>${esc.slice(1)}`;
          if (m.startsWith("#")) return `<tspan fill="var(--tok-num)">#</tspan>${esc.slice(1)}`;
          if (m.startsWith("~")) return `<tspan fill="var(--tok-prop)">~</tspan>${esc.slice(1)}`;
          return esc;
        }

        const uid = "u" + Math.random().toString(36).slice(2, 7);
        let svgParts = [];
        svgParts.push(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${Math.ceil(totalW)} ${Math.ceil(totalH)}" width="${Math.ceil(totalW)}" height="${Math.ceil(totalH)}">`);
        svgParts.push(`<defs>
          <marker id="${uid}-inherit" viewBox="0 0 12 12" refX="11" refY="6" markerWidth="11" markerHeight="11" orient="auto-start-reverse">
            <path d="M 1 1.5 L 11 6 L 1 10.5 Z" fill="var(--uml-bg)" stroke="#7AA2F7" stroke-width="1.4"/>
          </marker>
          <marker id="${uid}-arrow" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="9" markerHeight="9" orient="auto-start-reverse">
            <path d="M 1.5 1.5 L 9 5 L 1.5 8.5" fill="none" stroke="#8E96B0" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round"/>
          </marker>
          <marker id="${uid}-comp" viewBox="0 0 14 10" refX="13" refY="5" markerWidth="13" markerHeight="10" orient="auto-start-reverse">
            <path d="M 1 5 L 7 1.2 L 13 5 L 7 8.8 Z" fill="#7AA2F7" stroke="#7AA2F7" stroke-width="1.2"/>
          </marker>
          <marker id="${uid}-agg" viewBox="0 0 14 10" refX="13" refY="5" markerWidth="13" markerHeight="10" orient="auto-start-reverse">
            <path d="M 1 5 L 7 1.2 L 13 5 L 7 8.8 Z" fill="var(--uml-bg)" stroke="#7AA2F7" stroke-width="1.3"/>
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
            svgParts.push(`<text x="${cx}" y="${cy}" text-anchor="middle" fill="var(--muted)" font-family="SF Mono, Menlo, monospace" font-size="10.5">${escapeHtml(fromCard)}</text>`);
          }
          if (toCard) {
            const cx = x1 + (x2 - x1) * 0.86;
            const cy = y1 + (y2 - y1) * 0.86 - 5;
            svgParts.push(`<text x="${cx}" y="${cy}" text-anchor="middle" fill="var(--muted)" font-family="SF Mono, Menlo, monospace" font-size="10.5">${escapeHtml(toCard)}</text>`);
          }
          if (e.label) {
            const lx = (x1 + x2) / 2;
            const ly = (y1 + y2) / 2 - 4;
            const pillW = Math.max(40, Math.ceil(measureTextUnits(e.label) * 7.2) + 16);
            svgParts.push(`<rect x="${lx - pillW / 2}" y="${ly - 10}" width="${pillW}" height="18" rx="9" fill="var(--surface)" stroke="var(--border)" stroke-width="1"/>`);
            svgParts.push(`<text x="${lx}" y="${ly + 3}" text-anchor="middle" fill="var(--text)" font-family="SF Mono, Menlo, monospace" font-size="11">${escapeHtml(e.label)}</text>`);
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
            svgParts.push(`<text x="12" y="${y}" fill="var(--text)" font-family="SF Mono, Menlo, monospace" font-size="12">${colorMember(attr)}</text>`);
          });

          const div2Y = n.headerH + n.attrH;
          svgParts.push(`<line x1="0" y1="${div2Y}" x2="${n.w}" y2="${div2Y}" stroke="var(--border)" stroke-width="1"/>`);

          n.methods.forEach((meth, idx) => {
            const y = div2Y + 18 + idx * 20;
            svgParts.push(`<text x="12" y="${y}" fill="var(--text)" font-family="SF Mono, Menlo, monospace" font-size="12">${colorMember(meth)}</text>`);
          });

          svgParts.push(`</g>`);
        }

        svgParts.push(`</svg>`);
        return wrapDiagramBox(dialectLabel || "UML CLASS DIAGRAM", svgParts.join(""));
      }

      // ===== Offline TeX -> Native WebKit MathML Core Renderer =====
      const TEX_SYMBOLS = {
        alpha: "α", beta: "β", gamma: "γ", delta: "δ", epsilon: "ϵ", varepsilon: "ε",
        zeta: "ζ", eta: "η", theta: "θ", vartheta: "ϑ", iota: "ι", kappa: "κ",
        lambda: "λ", mu: "μ", nu: "ν", xi: "ξ", pi: "π", varpi: "ϖ", rho: "ρ",
        varrho: "ϱ", sigma: "σ", varsigma: "ς", tau: "τ", upsilon: "υ", phi: "ϕ",
        varphi: "φ", chi: "χ", psi: "ψ", omega: "ω",
        Gamma: "Γ", Delta: "Δ", Theta: "Θ", Lambda: "Λ", Xi: "Ξ", Pi: "Π",
        Sigma: "Σ", Upsilon: "Υ", Phi: "Φ", Psi: "Ψ", Omega: "Ω",
        infty: "∞", partial: "∂", nabla: "∇", ell: "ℓ", hbar: "ℏ", emptyset: "∅",
        varnothing: "∅", forall: "∀", exists: "∃", nexists: "∄", neg: "¬", lnot: "¬",
        pm: "±", mp: "∓", times: "×", cdot: "⋅", cdots: "⋯", ldots: "…", dots: "…",
        vdots: "⋮", ddots: "⋱", div: "÷", ast: "∗", star: "⋆", circ: "∘", bullet: "∙",
        oplus: "⊕", otimes: "⊗", odot: "⊙", wedge: "∧", land: "∧", vee: "∨", lor: "∨",
        cap: "∩", cup: "∪", sqcup: "⊔", sqcap: "⊓", setminus: "∖",
        leq: "≤", le: "≤", geq: "≥", ge: "≥", neq: "≠", ne: "≠", approx: "≈",
        equiv: "≡", sim: "∼", simeq: "≃", cong: "≅", propto: "∝", ll: "≪", gg: "≫",
        prec: "≺", succ: "≻", preceq: "⪯", succeq: "⪰",
        in: "∈", notin: "∉", ni: "∋", subset: "⊂", supset: "⊃", subseteq: "⊆",
        supseteq: "⊇", subsetneq: "⊊", mid: "∣", parallel: "∥", perp: "⊥",
        to: "→", rightarrow: "→", leftarrow: "←", gets: "←", leftrightarrow: "↔",
        Rightarrow: "⇒", Leftarrow: "⇐", Leftrightarrow: "⇔", iff: "⟺", implies: "⟹",
        mapsto: "↦", longrightarrow: "⟶", hookrightarrow: "↪", uparrow: "↑", downarrow: "↓",
        sum: "∑", prod: "∏", coprod: "∐", int: "∫", iint: "∬", iiint: "∭", oint: "∮",
        bigcup: "⋃", bigcap: "⋂", bigoplus: "⨁", bigotimes: "⨂",
        langle: "⟨", rangle: "⟩", lceil: "⌈", rceil: "⌉", lfloor: "⌊", rfloor: "⌋",
        Vert: "‖", "|": "‖", "{": "{", "}": "}", "%": "%", "$": "$", "_": "_", "&": "&", "#": "#",
        quad: "\u2003", qquad: "\u2003\u2003", ",": "\u2009", ";": "\u2005", ":": "\u2005", " ": "\u00A0"
      };
      const TEX_BIG_OPS = new Set(["∑", "∏", "∐", "⋃", "⋂", "⨁", "⨂", "lim", "max", "min", "sup", "inf", "argmax", "argmin"]);
      const TEX_FUNCS = new Set(["sin","cos","tan","cot","sec","csc","arcsin","arccos","arctan","sinh","cosh","tanh","log","ln","lg","exp","lim","max","min","sup","inf","arg","det","dim","ker","deg","gcd","Pr","hom","softmax","argmax","argmin","diag","tr","rank","Var","Cov"]);
      const TEX_ACCENTS = { hat: "^", widehat: "^", bar: "¯", overline: "¯", vec: "→", overrightarrow: "→", tilde: "~", widetilde: "~", dot: "˙", ddot: "¨", check: "ˇ" };
      const TEX_BB = { R: "ℝ", N: "ℕ", Z: "ℤ", Q: "ℚ", C: "ℂ", E: "𝔼", P: "ℙ", F: "𝔽", I: "𝕀", H: "ℍ", S: "𝕊", "1": "𝟙" };

      function texToMathML(rawTex, displayMode) {
        const src = String(rawTex || "").trim();
        if (!src) return "";
        try {
          const inner = parseTexExpr(src, 0, src.length, displayMode).html;
          return `<math xmlns="http://www.w3.org/1998/Math/MathML" display="${displayMode ? "block" : "inline"}"><mrow>${inner}</mrow></math>`;
        } catch (_) {
          return `<code>${escapeHtml(src)}</code>`;
        }
      }

      function readTexGroup(s, pos) {
        while (pos < s.length && /\s/.test(s[pos])) pos++;
        if (pos >= s.length) return { content: "", next: pos };
        if (s[pos] === "{") {
          let depth = 1, i = pos + 1;
          while (i < s.length && depth > 0) {
            if (s[i] === "\\") { i += 2; continue; }
            if (s[i] === "{") depth++;
            else if (s[i] === "}") depth--;
            i++;
          }
          return { content: s.slice(pos + 1, Math.max(pos + 1, i - 1)), next: i };
        }
        if (s[pos] === "\\") {
          let i = pos + 1;
          if (i < s.length && !/[A-Za-z]/.test(s[i])) {
            return { content: s.slice(pos, i + 1), next: i + 1 };
          }
          while (i < s.length && /[A-Za-z]/.test(s[i])) i++;
          return { content: s.slice(pos, i), next: i };
        }
        return { content: s[pos], next: pos + 1 };
      }

      function parseTexAtom(s, pos, displayMode) {
        while (pos < s.length && /\s/.test(s[pos])) pos++;
        if (pos >= s.length) return { html: "", rawOp: "", next: pos };
        const ch = s[pos];
        if (ch === "{") {
          const g = readTexGroup(s, pos);
          const inner = parseTexExpr(g.content, 0, g.content.length, displayMode).html;
          return { html: `<mrow>${inner}</mrow>`, rawOp: "", next: g.next };
        }
        if (ch === "\\") {
          let i = pos + 1;
          if (i >= s.length) return { html: "", rawOp: "", next: i };
          if (!/[A-Za-z]/.test(s[i])) {
            const sym = s[i];
            const mapped = TEX_SYMBOLS[sym] || sym;
            return { html: `<mo>${escapeHtml(mapped)}</mo>`, rawOp: mapped, next: i + 1 };
          }
          while (i < s.length && /[A-Za-z]/.test(s[i])) i++;
          const cmd = s.slice(pos + 1, i);
          if (cmd === "frac" || cmd === "dfrac" || cmd === "tfrac" || cmd === "cfrac") {
            const num = readTexGroup(s, i);
            const den = readTexGroup(s, num.next);
            return {
              html: `<mfrac><mrow>${parseTexExpr(num.content, 0, num.content.length, displayMode).html}</mrow><mrow>${parseTexExpr(den.content, 0, den.content.length, displayMode).html}</mrow></mfrac>`,
              rawOp: "",
              next: den.next
            };
          }
          if (cmd === "binom") {
            const topG = readTexGroup(s, i);
            const botG = readTexGroup(s, topG.next);
            return {
              html: `<mrow><mo>(</mo><mfrac linethickness="0"><mrow>${parseTexExpr(topG.content, 0, topG.content.length, displayMode).html}</mrow><mrow>${parseTexExpr(botG.content, 0, botG.content.length, displayMode).html}</mrow></mfrac><mo>)</mo></mrow>`,
              rawOp: "",
              next: botG.next
            };
          }
          if (cmd === "sqrt") {
            let cur = i;
            while (cur < s.length && /\s/.test(s[cur])) cur++;
            if (s[cur] === "[") {
              const closeIdx = s.indexOf("]", cur + 1);
              if (closeIdx !== -1) {
                const deg = s.slice(cur + 1, closeIdx);
                const body = readTexGroup(s, closeIdx + 1);
                return {
                  html: `<mroot><mrow>${parseTexExpr(body.content, 0, body.content.length, displayMode).html}</mrow><mrow>${parseTexExpr(deg, 0, deg.length, false).html}</mrow></mroot>`,
                  rawOp: "",
                  next: body.next
                };
              }
            }
            const body = readTexGroup(s, cur);
            return {
              html: `<msqrt><mrow>${parseTexExpr(body.content, 0, body.content.length, displayMode).html}</mrow></msqrt>`,
              rawOp: "",
              next: body.next
            };
          }
          if (cmd === "text" || cmd === "textrm" || cmd === "textit" || cmd === "textbf" || cmd === "mbox") {
            const g = readTexGroup(s, i);
            return { html: `<mtext>${escapeHtml(g.content)}</mtext>`, rawOp: g.content.trim(), next: g.next };
          }
          if (cmd === "mathrm" || cmd === "operatorname") {
            const g = readTexGroup(s, i);
            return { html: `<mi mathvariant="normal">${escapeHtml(g.content)}</mi>`, rawOp: g.content.trim(), next: g.next };
          }
          if (cmd === "mathbf" || cmd === "boldsymbol" || cmd === "bm") {
            const g = readTexGroup(s, i);
            return { html: `<mrow style="font-weight:700">${parseTexExpr(g.content, 0, g.content.length, displayMode).html}</mrow>`, rawOp: "", next: g.next };
          }
          if (cmd === "mathbb") {
            const g = readTexGroup(s, i);
            const chKey = g.content.trim();
            return { html: `<mi>${escapeHtml(TEX_BB[chKey] || chKey)}</mi>`, rawOp: "", next: g.next };
          }
          if (cmd === "mathcal" || cmd === "mathscr" || cmd === "mathfrak" || cmd === "mathsf" || cmd === "mathtt") {
            const g = readTexGroup(s, i);
            return { html: `<mi>${escapeHtml(g.content.trim())}</mi>`, rawOp: "", next: g.next };
          }
          if (TEX_ACCENTS[cmd]) {
            const g = readTexGroup(s, i);
            return {
              html: `<mover accent="true"><mrow>${parseTexExpr(g.content, 0, g.content.length, displayMode).html}</mrow><mo>${escapeHtml(TEX_ACCENTS[cmd])}</mo></mover>`,
              rawOp: "",
              next: g.next
            };
          }
          if (cmd === "left" || cmd === "right") {
            let cur = i;
            while (cur < s.length && /\s/.test(s[cur])) cur++;
            let delim = "";
            if (s[cur] === "\\") {
              const g = readTexGroup(s, cur);
              const dCmd = g.content.replace(/^\\/, "");
              delim = TEX_SYMBOLS[dCmd] || dCmd;
              cur = g.next;
            } else if (cur < s.length) {
              delim = s[cur] === "." ? "" : s[cur];
              cur++;
            }
            return { html: delim ? `<mo stretchy="true">${escapeHtml(delim)}</mo>` : "", rawOp: "", next: cur };
          }
          if (cmd === "begin") {
            const envG = readTexGroup(s, i);
            const env = envG.content.trim();
            const endToken = `\\end{${env}}`;
            const endIdx = s.indexOf(endToken, envG.next);
            if (endIdx !== -1) {
              const body = s.slice(envG.next, endIdx);
              const rows = body.split(/\\\\/).map(r => r.trim()).filter(Boolean);
              const trs = rows.map(row => {
                const cols = row.split("&").map(c => `<mtd><mrow>${parseTexExpr(c.trim(), 0, c.trim().length, displayMode).html}</mrow></mtd>`).join("");
                return `<mtr>${cols}</mtr>`;
              }).join("");
              const table = `<mtable>${trs}</mtable>`;
              let wrapped = table;
              if (env === "pmatrix") wrapped = `<mrow><mo>(</mo>${table}<mo>)</mo></mrow>`;
              else if (env === "bmatrix") wrapped = `<mrow><mo>[</mo>${table}<mo>]</mo></mrow>`;
              else if (env === "Bmatrix") wrapped = `<mrow><mo>{</mo>${table}<mo>}</mo></mrow>`;
              else if (env === "vmatrix") wrapped = `<mrow><mo>|</mo>${table}<mo>|</mo></mrow>`;
              else if (env === "Vmatrix") wrapped = `<mrow><mo>‖</mo>${table}<mo>‖</mo></mrow>`;
              else if (env === "cases") wrapped = `<mrow><mo stretchy="true">{</mo>${table}</mrow>`;
              return { html: wrapped, rawOp: "", next: endIdx + endToken.length };
            }
          }
          if (TEX_FUNCS.has(cmd)) {
            return { html: `<mi mathvariant="normal">${escapeHtml(cmd)}</mi>`, rawOp: cmd, next: i };
          }
          if (TEX_SYMBOLS[cmd]) {
            const sym = TEX_SYMBOLS[cmd];
            const isOp = /^[∑∏∐∫∬∭∮⋃⋂⨁⨂±∓×⋅÷∗⋆∘∙⊕⊗⊙∧∨∩∪∖≤≥≠≈≡∼≃≅∝≪≫≺≻⪯⪰∈∉∋⊂⊃⊆⊇⊊∣∥⊥→←↔⇒⇐⇔⟺⟹↦⟶↪↑↓⟨⟩⌈⌉⌊⌋‖]$/.test(sym);
            return { html: isOp ? `<mo>${escapeHtml(sym)}</mo>` : `<mi>${escapeHtml(sym)}</mi>`, rawOp: sym, next: i };
          }
          return { html: `<mi>${escapeHtml(cmd)}</mi>`, rawOp: cmd, next: i };
        }
        if (/[0-9]/.test(ch)) {
          let i = pos + 1;
          while (i < s.length && /[0-9.]/.test(s[i])) i++;
          return { html: `<mn>${escapeHtml(s.slice(pos, i))}</mn>`, rawOp: "", next: i };
        }
        if (/[A-Za-z]/.test(ch)) {
          return { html: `<mi>${escapeHtml(ch)}</mi>`, rawOp: "", next: pos + 1 };
        }
        if (ch === "'") {
          return { html: `<mo>′</mo>`, rawOp: "", next: pos + 1 };
        }
        return { html: `<mo>${escapeHtml(ch)}</mo>`, rawOp: ch, next: pos + 1 };
      }

      function parseTexExpr(s, start, end, displayMode) {
        let pos = start;
        const out = [];
        while (pos < end) {
          while (pos < end && /\s/.test(s[pos])) pos++;
          if (pos >= end) break;
          if (s[pos] === "}" || s[pos] === "&") { pos++; continue; }
          const atom = parseTexAtom(s, pos, displayMode);
          if (atom.next <= pos) { pos++; continue; }
          pos = atom.next;
          let subHtml = null, supHtml = null;
          while (pos < end) {
            while (pos < end && /\s/.test(s[pos])) pos++;
            if (s[pos] === "_" && subHtml === null) {
              const g = parseTexAtom(s, pos + 1, false);
              subHtml = g.html;
              pos = g.next;
            } else if (s[pos] === "^" && supHtml === null) {
              const g = parseTexAtom(s, pos + 1, false);
              supHtml = g.html;
              pos = g.next;
            } else {
              break;
            }
          }
          const useUnderOver = displayMode && TEX_BIG_OPS.has(atom.rawOp);
          if (subHtml !== null && supHtml !== null) {
            out.push(useUnderOver
              ? `<munderover>${atom.html}<mrow>${subHtml}</mrow><mrow>${supHtml}</mrow></munderover>`
              : `<msubsup>${atom.html}<mrow>${subHtml}</mrow><mrow>${supHtml}</mrow></msubsup>`);
          } else if (subHtml !== null) {
            out.push(useUnderOver
              ? `<munder>${atom.html}<mrow>${subHtml}</mrow></munder>`
              : `<msub>${atom.html}<mrow>${subHtml}</mrow></msub>`);
          } else if (supHtml !== null) {
            out.push(useUnderOver
              ? `<mover>${atom.html}<mrow>${supHtml}</mrow></mover>`
              : `<msup>${atom.html}<mrow>${supHtml}</mrow></msup>`);
          } else {
            out.push(atom.html);
          }
        }
        return { html: out.join(""), next: pos };
      }

      let _activeFootnotes = new Map();
      let _referencedFootnoteOrder = [];

      function registerFootnoteRef(rawId) {
        const id = String(rawId || "").trim();
        if (!id) return null;
        let idx = _referencedFootnoteOrder.indexOf(id);
        if (idx === -1) {
          _referencedFootnoteOrder.push(id);
          idx = _referencedFootnoteOrder.length - 1;
        }
        return { id, num: idx + 1 };
      }

      function slugifyHeading(raw) {
        return String(raw || "")
          .replace(/`[^`]*`/g, m => m.slice(1, -1))
          .replace(/[*_~=\[\]()]/g, "")
          .trim()
          .toLowerCase()
          .replace(/\s+/g, "-")
          .replace(/[^\w\u4e00-\u9fff-]/g, "");
      }

      function parseInline(text) {
        const codeSpans = [];
        const mathSpans = [];
        let raw = String(text || "");

        // 1. Protect inline code spans before HTML escaping
        raw = raw.replace(/`([^`]+)`/g, (_, inner) => {
          const id = codeSpans.length;
          codeSpans.push(`<code>${escapeHtml(inner)}</code>`);
          return `\u0001CODE${id}\u0001`;
        });

        // 2. Protect inline math \( ... \) and $ ... $ (strict non-space boundary avoids currency like "$100 and $200")
        raw = raw.replace(/\\\((.+?)\\\)/g, (_, tex) => {
          const id = mathSpans.length;
          mathSpans.push(`<span class="math-inline">${texToMathML(tex, false)}</span>`);
          return `\u0001MATH${id}\u0001`;
        });
        raw = raw.replace(/\$(?!\s)([^$\n]+?)(?<!\s)\$(?![0-9])/g, (full, tex) => {
          if (/^\d+(?:[.,]\d+)*$/.test(tex)) return full;
          const id = mathSpans.length;
          mathSpans.push(`<span class="math-inline">${texToMathML(tex, false)}</span>`);
          return `\u0001MATH${id}\u0001`;
        });

        let s = escapeHtml(raw);
        s = s.replace(/!\[([^\]]*)\]\(([^)]+)\)/g, '<img class="md-zoomable-img" alt="$1" src="$2" onclick="window.openImageLightbox(this)" />');
        s = s.replace(/\[\^([^\]]+)\]/g, (_, fnId) => {
          const info = registerFootnoteRef(fnId);
          if (!info) return `[^${fnId}]`;
          const safeId = info.id.replace(/[^A-Za-z0-9_-]/g, "_");
          return `<sup class="footnote-ref"><a id="fnref-${safeId}" href="#fn-${safeId}">[${info.num}]</a></sup>`;
        });
        s = s.replace(/\[([^\]]+)\]\(([^)]+)\)/g, '<a href="$2">$1</a>');
        s = s.replace(/\*\*\*([^*]+)\*\*\*/g, '<strong><em>$1</em></strong>');
        s = s.replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>');
        s = s.replace(/__([^_]+)__/g, '<strong>$1</strong>');
        s = s.replace(/\*([^*]+)\*/g, '<em>$1</em>');
        s = s.replace(/(^|\s)_([^_]+)_(?=\s|$|[.,!?;:])/g, '$1<em>$2</em>');
        s = s.replace(/~~([^~]+)~~/g, '<del>$1</del>');
        s = s.replace(/==([^=\n]+)==/g, '<mark class="md-highlight">$1</mark>');
        s = s.replace(/\u0001MATH(\d+)\u0001/g, (_, idx) => mathSpans[Number(idx)]);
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

      const ALERT_META = {
        note: {
          label: "Note",
          svg: '<svg viewBox="0 0 16 16" fill="currentColor"><path d="M0 8a8 8 0 1 1 16 0A8 8 0 0 1 0 8Zm8-6.5a6.5 6.5 0 1 0 0 13 6.5 6.5 0 0 0 0-13ZM6.5 7.75A.75.75 0 0 1 7.25 7h1a.75.75 0 0 1 .75.75v2.75h.25a.75.75 0 0 1 0 1.5h-2a.75.75 0 0 1 0-1.5h.25v-2h-.25a.75.75 0 0 1-.75-.75ZM8 6a1 1 0 1 1 0-2 1 1 0 0 1 0 2Z"/></svg>'
        },
        tip: {
          label: "Tip",
          svg: '<svg viewBox="0 0 16 16" fill="currentColor"><path d="M8 1.5c-2.363 0-4 1.69-4 3.75 0 .984.424 1.625.984 2.304l.214.253c.223.264.47.556.673.848.284.411.537.896.621 1.49a.75.75 0 0 1-1.484.211c-.04-.282-.163-.547-.37-.847a8.456 8.456 0 0 0-.542-.68c-.084-.1-.173-.205-.268-.32C3.201 7.75 2.5 6.766 2.5 5.25 2.5 2.31 4.863 0 8 0s5.5 2.31 5.5 5.25c0 1.516-.701 2.5-1.328 3.259-.095.115-.184.22-.268.319-.207.245-.383.453-.541.681-.208.3-.33.565-.37.847a.751.751 0 0 1-1.485-.212c.084-.593.337-1.078.621-1.489.203-.292.45-.584.673-.848.075-.088.147-.173.213-.253.561-.679.985-1.32.985-2.304 0-2.06-1.637-3.75-4-3.75ZM5.75 12h4.5a.75.75 0 0 1 0 1.5h-4.5a.75.75 0 0 1 0-1.5ZM6 15.25a.75.75 0 0 1 .75-.75h2.5a.75.75 0 0 1 0 1.5h-2.5a.75.75 0 0 1-.75-.75Z"/></svg>'
        },
        important: {
          label: "Important",
          svg: '<svg viewBox="0 0 16 16" fill="currentColor"><path d="M0 1.75C0 .784.784 0 1.75 0h12.5C15.216 0 16 .784 16 1.75v9.5A1.75 1.75 0 0 1 14.25 13H8.06l-2.573 2.573A1.458 1.458 0 0 1 3 14.543V13H1.75A1.75 1.75 0 0 1 0 11.25Zm1.75-.25a.25.25 0 0 0-.25.25v9.5c0 .138.112.25.25.25h2a.75.75 0 0 1 .75.75v2.19l2.72-2.72a.749.749 0 0 1 .53-.22h6.5a.25.25 0 0 0 .25-.25v-9.5a.25.25 0 0 0-.25-.25Zm7 2.25v2.5a.75.75 0 0 1-1.5 0v-2.5a.75.75 0 0 1 1.5 0ZM9 9a1 1 0 1 1-2 0 1 1 0 0 1 2 0Z"/></svg>'
        },
        warning: {
          label: "Warning",
          svg: '<svg viewBox="0 0 16 16" fill="currentColor"><path d="M6.457 1.047c.659-1.234 2.427-1.234 3.086 0l6.082 11.378A1.75 1.75 0 0 1 14.082 15H1.918a1.75 1.75 0 0 1-1.543-2.575Zm1.763.707a.25.25 0 0 0-.44 0L1.698 13.132a.25.25 0 0 0 .22.368h12.164a.25.25 0 0 0 .22-.368Zm.53 3.996v2.5a.75.75 0 0 1-1.5 0v-2.5a.75.75 0 0 1 1.5 0ZM9 11a1 1 0 1 1-2 0 1 1 0 0 1 2 0Z"/></svg>'
        },
        caution: {
          label: "Caution",
          svg: '<svg viewBox="0 0 16 16" fill="currentColor"><path d="M4.47.22A.749.749 0 0 1 5 0h6c.199 0 .389.079.53.22l4.25 4.25c.141.14.22.331.22.53v6a.749.749 0 0 1-.22.53l-4.25 4.25A.749.749 0 0 1 11 16H5a.749.749 0 0 1-.53-.22L.22 11.53A.749.749 0 0 1 0 11V5c0-.199.079-.389.22-.53Zm.84 1.28L1.5 5.31v5.38l3.81 3.81h5.38l3.81-3.81V5.31L10.69 1.5ZM8 4a.75.75 0 0 1 .75.75v3.5a.75.75 0 0 1-1.5 0v-3.5A.75.75 0 0 1 8 4Zm0 8a1 1 0 1 1 0-2 1 1 0 0 1 0 2Z"/></svg>'
        }
      };

      function lineIndentCols(str) {
        let cols = 0;
        for (let i = 0; i < str.length; i++) {
          if (str[i] === " ") cols += 1;
          else if (str[i] === "\t") cols += 4;
          else break;
        }
        return cols;
      }

      function renderNestedList(listLines) {
        const parsed = [];
        for (const obj of listLines) {
          const m = obj.text.match(/^(\s*)([-*+]|\d+\.)\s+(.*)$/);
          if (m) {
            parsed.push({
              indent: lineIndentCols(m[1]),
              ordered: /\d+\./.test(m[2]),
              bodyLines: [m[3]],
              startLine: obj.lineNo,
              endLine: obj.lineNo
            });
          } else if (parsed.length > 0) {
            parsed[parsed.length - 1].bodyLines.push(obj.text.trim());
            parsed[parsed.length - 1].endLine = obj.lineNo;
          }
        }
        if (parsed.length === 0) return "";

        function buildLevel(idx, minIndent) {
          if (idx >= parsed.length) return { html: "", next: idx };
          const firstOrdered = parsed[idx].ordered;
          const tag = firstOrdered ? "ol" : "ul";
          const startLine = parsed[idx].startLine;
          let endLine = parsed[idx].endLine;
          const itemsHtml = [];
          let cur = idx;

          while (cur < parsed.length) {
            const item = parsed[cur];
            if (item.indent < minIndent) break;
            if (item.indent > minIndent && itemsHtml.length === 0) {
              minIndent = item.indent;
            }
            if (item.indent > minIndent) {
              const sub = buildLevel(cur, item.indent);
              if (itemsHtml.length > 0) {
                itemsHtml[itemsHtml.length - 1] = itemsHtml[itemsHtml.length - 1].replace(/<\/li>$/, sub.html + "</li>");
              }
              cur = sub.next;
              if (cur > idx) endLine = parsed[cur - 1].endLine;
              continue;
            }
            const rawText = item.bodyLines.join("<br />");
            const taskMatch = rawText.match(/^\[( |x|X)\]\s+(.*)$/s);
            let itemEndLine = item.endLine;
            let nestedHtml = "";
            let nextIdx = cur + 1;
            if (nextIdx < parsed.length && parsed[nextIdx].indent > item.indent) {
              const sub = buildLevel(nextIdx, parsed[nextIdx].indent);
              nestedHtml = sub.html;
              nextIdx = sub.next;
              if (nextIdx > cur + 1) itemEndLine = parsed[nextIdx - 1].endLine;
            }
            endLine = Math.max(endLine, itemEndLine);
            if (taskMatch) {
              const checked = taskMatch[1].toLowerCase() === "x" ? "checked" : "";
              itemsHtml.push(`<li class="task-item" data-start-line="${item.startLine}" data-end-line="${itemEndLine}"><input type="checkbox" ${checked} /><div><span>${parseInline(taskMatch[2])}</span>${nestedHtml}</div></li>`);
            } else {
              itemsHtml.push(`<li data-start-line="${item.startLine}" data-end-line="${itemEndLine}">${parseInline(rawText)}${nestedHtml}</li>`);
            }
            cur = nextIdx;
          }
          return {
            html: `<${tag} data-start-line="${startLine}" data-end-line="${endLine}">${itemsHtml.join("")}</${tag}>`,
            next: cur
          };
        }

        const out = [];
        let cursor = 0;
        const baseIndent = parsed[0].indent;
        while (cursor < parsed.length) {
          const built = buildLevel(cursor, Math.min(baseIndent, parsed[cursor].indent));
          out.push(built.html);
          if (built.next <= cursor) break;
          cursor = built.next;
        }
        return out.join("\n");
      }

      function renderFrontmatterHTML(fmLines, startLine, endLine) {
        const entries = [];
        let curKey = null;
        let curList = null;

        for (const raw of fmLines) {
          const listItem = raw.match(/^\s*-\s+(.+)$/);
          if (listItem && curKey) {
            if (!curList) curList = [];
            curList.push(listItem[1].trim().replace(/^['"]|['"]$/g, ""));
            continue;
          }
          if (curKey && curList) {
            entries.push({ key: curKey, list: curList });
            curKey = null;
            curList = null;
          }
          const kv = raw.match(/^([A-Za-z0-9_\u4e00-\u9fff.-]+)\s*:\s*(.*)$/);
          if (kv) {
            const key = kv[1].trim();
            const val = kv[2].trim();
            if (!val) {
              curKey = key;
              curList = [];
            } else if (/^\[.*\]$/.test(val)) {
              const arr = val.slice(1, -1).split(",").map(x => x.trim().replace(/^['"]|['"]$/g, "")).filter(Boolean);
              entries.push({ key, list: arr });
            } else {
              entries.push({ key, value: val.replace(/^['"]|['"]$/g, "") });
            }
          }
        }
        if (curKey && curList) {
          entries.push({ key: curKey, list: curList });
        }
        if (entries.length === 0) return "";

        const rows = entries.map(e => {
          const valHtml = e.list
            ? e.list.map(t => `<span class="fm-tag">${escapeHtml(t)}</span>`).join("")
            : escapeHtml(e.value || "");
          return `<div class="fm-key">${escapeHtml(e.key)}</div><div class="fm-val">${valHtml}</div>`;
        }).join("");

        return `<details class="frontmatter-card" open data-start-line="${startLine}" data-end-line="${endLine}">
          <summary>文档元数据 (${entries.length})</summary>
          <div class="frontmatter-grid">${rows}</div>
        </details>`;
      }

      function renderMarkdownBlocks(lineObjs, isTopLevel) {
        let html = [];
        let i = 0;

        if (isTopLevel && lineObjs.length >= 3 && lineObjs[0].text.trim() === "---") {
          let closeIdx = -1;
          let hasKV = false;
          for (let k = 1; k < Math.min(lineObjs.length, 65); k++) {
            const t = lineObjs[k].text.trim();
            if (t === "---" || t === "...") { closeIdx = k; break; }
            if (/^[A-Za-z0-9_\u4e00-\u9fff.-]+\s*:/.test(t)) hasKV = true;
          }
          if (closeIdx > 1 && hasKV) {
            const fmCard = renderFrontmatterHTML(
              lineObjs.slice(1, closeIdx).map(o => o.text),
              lineObjs[0].lineNo,
              lineObjs[closeIdx].lineNo
            );
            if (fmCard) html.push(fmCard);
            i = closeIdx + 1;
          }
        }

        while (i < lineObjs.length) {
          const curObj = lineObjs[i];
          const line = curObj.text;

          if (/^\s*$/.test(line)) {
            i++;
            continue;
          }

          // Fenced code blocks & diagrams
          const fenceMatch = line.match(/^(`{3,}|~{3,})([^\s`~]*)\s*$/);
          if (fenceMatch) {
            const startLine = curObj.lineNo;
            const fenceChar = fenceMatch[1][0];
            const fenceLen = fenceMatch[1].length;
            const closeRe = new RegExp(`^${fenceChar === "~" ? "~" : "`"}{${fenceLen},}\\s*$`);
            const lang = fenceMatch[2] || "";
            const codeLines = [];
            let endLine = startLine;
            i++;
            while (i < lineObjs.length && !closeRe.test(lineObjs[i].text)) {
              codeLines.push(lineObjs[i].text);
              endLine = lineObjs[i].lineNo;
              i++;
            }
            if (i < lineObjs.length) {
              endLine = lineObjs[i].lineNo;
              i++;
            }
            const rawBlock = codeLines.join("\n");
            if (lang.toLowerCase() === "math" || lang.toLowerCase() === "latex") {
              html.push(`<div class="math-block" data-start-line="${startLine}" data-end-line="${endLine}">${texToMathML(rawBlock, true)}</div>`);
              continue;
            }
            const diagram = detectDiagramKind(lang, rawBlock);
            if (diagram) {
              const diagHtml = renderAnyDiagram(diagram, rawBlock).replace(
                /^<div class="uml-box"/,
                `<div class="uml-box" data-start-line="${startLine}" data-end-line="${endLine}"`
              );
              html.push(diagHtml);
            } else {
              const badge = lang ? `<span class="lang-badge">${escapeHtml(lang)}</span>` : "";
              const highlighted = highlightCode(rawBlock, lang);
              html.push(`<pre data-start-line="${startLine}" data-end-line="${endLine}">${badge}<button class="code-copy-btn" title="复制代码" onclick="window.copyCodeBlock(this)">复制</button><code>${highlighted}</code></pre>`);
            }
            continue;
          }

          // Display Math $$ ... $$ or \[ ... \]
          const singleMath = line.match(/^\s*\$\$(.+)\$\$\s*$/) || line.match(/^\s*\\\[(.+)\\\]\s*$/);
          if (singleMath) {
            html.push(`<div class="math-block" data-start-line="${curObj.lineNo}" data-end-line="${curObj.lineNo}">${texToMathML(singleMath[1], true)}</div>`);
            i++;
            continue;
          }
          if (/^\s*(\$\$|\\\[)\s*$/.test(line)) {
            const isBracket = line.includes("\\[");
            const closeRe = isBracket ? /^\s*\\\]\s*$/ : /^\s*\$\$\s*$/;
            const startLine = curObj.lineNo;
            let endLine = startLine;
            const mathLines = [];
            i++;
            while (i < lineObjs.length && !closeRe.test(lineObjs[i].text)) {
              mathLines.push(lineObjs[i].text);
              endLine = lineObjs[i].lineNo;
              i++;
            }
            if (i < lineObjs.length) {
              endLine = lineObjs[i].lineNo;
              i++;
            }
            html.push(`<div class="math-block" data-start-line="${startLine}" data-end-line="${endLine}">${texToMathML(mathLines.join("\n"), true)}</div>`);
            continue;
          }

          // Headings
          const hMatch = line.match(/^(#{1,6})\s+(.+)$/);
          if (hMatch) {
            const level = hMatch[1].length;
            const cleanText = hMatch[2].trim().replace(/\s+#+\s*$/, "");
            const slug = slugifyHeading(cleanText);
            const idAttr = slug ? ` id="${escapeHtml(slug)}"` : "";
            html.push(`<h${level}${idAttr} data-start-line="${curObj.lineNo}" data-end-line="${curObj.lineNo}">${parseInline(cleanText)}</h${level}>`);
            i++;
            continue;
          }

          // Horizontal rule
          if (/^(\*{3,}|-{3,}|_{3,})\s*$/.test(line.trim())) {
            html.push(`<hr data-start-line="${curObj.lineNo}" data-end-line="${curObj.lineNo}" />`);
            i++;
            continue;
          }

          // Blockquotes & GitHub Alerts
          if (/^\s*>\s?/.test(line)) {
            const startLine = curObj.lineNo;
            let endLine = startLine;
            const qObjs = [];
            while (i < lineObjs.length && /^\s*>\s?/.test(lineObjs[i].text)) {
              endLine = lineObjs[i].lineNo;
              qObjs.push({
                text: lineObjs[i].text.replace(/^\s*>\s?/, ""),
                lineNo: lineObjs[i].lineNo
              });
              i++;
            }
            const alertMatch = qObjs.length > 0 ? qObjs[0].text.match(/^\s*\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\](?:\s+(.*))?$/i) : null;
            if (alertMatch) {
              const kind = alertMatch[1].toLowerCase();
              const meta = ALERT_META[kind] || ALERT_META.note;
              const customTitle = (alertMatch[2] || "").trim();
              const bodyObjs = qObjs.slice(1);
              const bodyHtml = bodyObjs.length > 0 ? renderMarkdownBlocks(bodyObjs, false) : "";
              html.push(`<div class="md-alert md-alert-${kind}" data-start-line="${startLine}" data-end-line="${endLine}">
                <div class="md-alert-title">${meta.svg}<span>${escapeHtml(customTitle || meta.label)}</span></div>
                <div class="md-alert-body">${bodyHtml}</div>
              </div>`);
            } else {
              html.push(`<blockquote data-start-line="${startLine}" data-end-line="${endLine}">${renderMarkdownBlocks(qObjs, false)}</blockquote>`);
            }
            continue;
          }

          // Tables with alignment
          if (line.includes("|") && i + 1 < lineObjs.length && /^\s*\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)+\|?\s*$/.test(lineObjs[i + 1].text)) {
            const startLine = curObj.lineNo;
            let endLine = lineObjs[i + 1].lineNo;
            const splitRow = r => r.trim().replace(/^\|/, "").replace(/\|$/, "").split("|").map(c => c.trim());
            const headers = splitRow(line);
            const aligns = splitRow(lineObjs[i + 1].text).map(cell => {
              const left = cell.startsWith(":");
              const right = cell.endsWith(":");
              if (left && right) return "center";
              if (right) return "right";
              return "left";
            });
            i += 2;
            const rows = [];
            while (i < lineObjs.length && lineObjs[i].text.includes("|") && !/^\s*$/.test(lineObjs[i].text)) {
              endLine = lineObjs[i].lineNo;
              rows.push({ cells: splitRow(lineObjs[i].text), lineNo: lineObjs[i].lineNo });
              i++;
            }
            const alignAttr = idx => aligns[idx] && aligns[idx] !== "left" ? ` style="text-align:${aligns[idx]}"` : "";
            let tbl = `<table data-start-line="${startLine}" data-end-line="${endLine}"><thead><tr>` +
              headers.map((h, idx) => `<th${alignAttr(idx)}>${parseInline(h)}</th>`).join("") +
              "</tr></thead><tbody>";
            for (const row of rows) {
              tbl += `<tr data-start-line="${row.lineNo}" data-end-line="${row.lineNo}">` +
                headers.map((_, idx) => `<td${alignAttr(idx)}>${parseInline(row.cells[idx] || "")}</td>`).join("") +
                "</tr>";
            }
            tbl += "</tbody></table>";
            html.push(tbl);
            continue;
          }

          // Multi-level nested lists (ul / ol / task items)
          if (/^\s*([-*+]|\d+\.)\s+/.test(line)) {
            const listLines = [];
            while (i < lineObjs.length) {
              const t = lineObjs[i].text;
              if (/^\s*([-*+]|\d+\.)\s+/.test(t)) {
                listLines.push(lineObjs[i]);
                i++;
              } else if (!/^\s*$/.test(t) && /^\s{2,}\S/.test(t) && !/^(`{3,}|~{3,})/.test(t.trim())) {
                listLines.push(lineObjs[i]);
                i++;
              } else {
                break;
              }
            }
            html.push(renderNestedList(listLines));
            continue;
          }

          // Paragraphs
          const startLine = curObj.lineNo;
          let endLine = startLine;
          const pLines = [];
          while (
            i < lineObjs.length &&
            !/^\s*$/.test(lineObjs[i].text) &&
            !/^(`{3,}|~{3,})/.test(lineObjs[i].text) &&
            !/^\s*(\$\$|\\\[)/.test(lineObjs[i].text) &&
            !/^#{1,6}\s+/.test(lineObjs[i].text) &&
            !/^(\*{3,}|-{3,}|_{3,})\s*$/.test(lineObjs[i].text.trim()) &&
            !/^\s*>\s?/.test(lineObjs[i].text) &&
            !/^\s*([-*+]|\d+\.)\s+/.test(lineObjs[i].text)
          ) {
            endLine = lineObjs[i].lineNo;
            pLines.push(lineObjs[i].text);
            i++;
          }
          if (pLines.length > 0) {
            html.push(`<p data-start-line="${startLine}" data-end-line="${endLine}">${parseInline(pLines.join("<br />"))}</p>`);
          } else {
            i++;
          }
        }

        return html.join("\n");
      }

      function renderMarkdown(md) {
        if (!md.trim()) {
          return `<div class="empty-hint">空白文档 — 开始输入 Markdown 或拖入任意文件</div>`;
        }
        _activeFootnotes = new Map();
        _referencedFootnoteOrder = [];

        const rawLines = md.replace(/\r\n/g, "\n").split("\n");
        const mainLineObjs = [];
        let inFence = false;
        let fenceRe = null;

        for (let idx = 0; idx < rawLines.length; idx++) {
          const line = rawLines[idx];
          const lineNo = idx + 1;
          const fm = line.match(/^(`{3,}|~{3,})/);
          if (fm) {
            if (!inFence) {
              inFence = true;
              fenceRe = new RegExp(`^${fm[1][0] === "~" ? "~" : "`"}{${fm[1].length},}\\s*$`);
            } else if (fenceRe && fenceRe.test(line)) {
              inFence = false;
              fenceRe = null;
            }
            mainLineObjs.push({ text: line, lineNo });
            continue;
          }
          if (!inFence) {
            const fnDef = line.match(/^\[\^([^\]]+)\]:\s*(.*)$/);
            if (fnDef) {
              const fnId = fnDef[1].trim();
              const parts = [fnDef[2]];
              let endL = lineNo;
              while (idx + 1 < rawLines.length && (/^\s{2,}\S/.test(rawLines[idx + 1]) || /^\t\S/.test(rawLines[idx + 1]))) {
                idx++;
                endL = idx + 1;
                parts.push(rawLines[idx].trim());
              }
              _activeFootnotes.set(fnId, { text: parts.join(" "), startLine: lineNo, endLine: endL });
              continue;
            }
          }
          mainLineObjs.push({ text: line, lineNo });
        }

        let bodyHtml = renderMarkdownBlocks(mainLineObjs, true);

        // Append footnotes section if any were referenced or defined
        const allFnIds = [..._referencedFootnoteOrder];
        for (const k of _activeFootnotes.keys()) {
          if (!allFnIds.includes(k)) allFnIds.push(k);
        }
        if (allFnIds.length > 0 && _activeFootnotes.size > 0) {
          const fnItems = allFnIds.map(id => {
            const def = _activeFootnotes.get(id);
            const safeId = id.replace(/[^A-Za-z0-9_-]/g, "_");
            const content = def ? parseInline(def.text) : escapeHtml(id);
            const sLine = def ? def.startLine : 1;
            const eLine = def ? def.endLine : sLine;
            return `<li id="fn-${safeId}" data-start-line="${sLine}" data-end-line="${eLine}">${content}<a class="footnote-backref" href="#fnref-${safeId}" title="返回正文">↩</a></li>`;
          }).join("");
          bodyHtml += `\n<section class="footnotes-section"><hr /><ol>${fnItems}</ol></section>`;
        }

        return bodyHtml;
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
          const lineNo = idx + 1;
          return `<div class="${cls}" data-line="${idx}" data-start-line="${lineNo}" data-end-line="${lineNo}" onclick="window.selectCodePair(event, this)"><span class="line-num">${lineNo}</span><span class="line-code">${lineHtml || " "}</span></div>`;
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

      let _currentRenderMode = "markdown";
      let _configuredMaxWidth = 960;
      let _prevBlockFingerprints = [];
      let _lastContextTarget = null;
      let _lightboxZoom = 1;

      function applyEffectiveContentWidth() {
        const el = document.getElementById("content");
        if (!el) return;
        if (_currentRenderMode === "markdown" && _configuredMaxWidth && _configuredMaxWidth > 0) {
          el.style.maxWidth = _configuredMaxWidth + "px";
        } else {
          el.style.maxWidth = "none";
        }
      }

      function decodeB64UTF8(b64) {
        if (!b64) return "";
        const binary = atob(b64);
        const bytes = new Uint8Array(binary.length);
        for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
        return new TextDecoder("utf-8").decode(bytes);
      }

      function collectDiffableUnits(container, mode) {
        if (!container) return [];
        if (mode === "code") {
          const lines = container.querySelectorAll(".code-line");
          if (lines.length > 0) return Array.from(lines);
          return Array.from(container.querySelectorAll(".tree-row"));
        }
        return Array.from(container.children).filter(el => !el.classList.contains("footnotes-section"));
      }

      function unitFingerprint(el) {
        const txt = (el.textContent || "").replace(/\s+/g, " ").trim();
        return el.tagName + "::" + txt;
      }

      function captureViewportAnchor(container, mode) {
        const units = collectDiffableUnits(container, mode);
        for (const el of units) {
          const rect = el.getBoundingClientRect();
          if (rect.bottom > 16) {
            return {
              line: Number(el.getAttribute("data-start-line") || "0"),
              fp: unitFingerprint(el),
              topOffset: rect.top,
              scrollY: window.scrollY
            };
          }
        }
        return { line: 0, fp: "", topOffset: 0, scrollY: window.scrollY };
      }

      function restoreViewportAnchor(container, mode, anchor) {
        if (!anchor) return;
        const units = collectDiffableUnits(container, mode);
        let matched = units.find(el => unitFingerprint(el) === anchor.fp);
        if (!matched && anchor.line > 0) {
          matched = units.find(el => Number(el.getAttribute("data-start-line") || "0") >= anchor.line);
        }
        if (matched) {
          const curTop = matched.getBoundingClientRect().top;
          window.scrollBy({ top: curTop - anchor.topOffset, behavior: "auto" });
        } else {
          window.scrollTo({ top: anchor.scrollY, behavior: "auto" });
        }
      }

      window.updateContent = function(base64, mode, lang, isExternalReload, resetFingerprints) {
        try {
          const text = decodeB64UTF8(base64);
          const container = document.getElementById("content");
          const lowerLang = (lang || "").toLowerCase();
          _currentRenderMode = mode === "code" ? "code" : "markdown";
          applyEffectiveContentWidth();

          const savedAnchor = isExternalReload ? captureViewportAnchor(container, _currentRenderMode) : null;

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
            _lastReportedHeading = -1;
            requestAnimationFrame(() => reportActiveHeading(true));
          }

          const newUnits = collectDiffableUnits(container, _currentRenderMode);
          const newFps = newUnits.map(unitFingerprint);

          if (isExternalReload && savedAnchor) {
            _suppressHeadingSpyUntil = Date.now() + 350;
            restoreViewportAnchor(container, _currentRenderMode, savedAnchor);

            const oldCounts = new Map();
            for (const fp of _prevBlockFingerprints) {
              oldCounts.set(fp, (oldCounts.get(fp) || 0) + 1);
            }
            const changedEls = [];
            newUnits.forEach((el, idx) => {
              const fp = newFps[idx];
              const rem = oldCounts.get(fp) || 0;
              if (rem > 0 && _prevBlockFingerprints[idx] === fp) {
                oldCounts.set(fp, rem - 1);
              } else if (rem > 0) {
                oldCounts.set(fp, rem - 1);
              } else {
                el.classList.add("ai-diff-flash");
                changedEls.push(el);
              }
            });

            let anyVisible = false;
            let firstOffscreen = null;
            const vh = window.innerHeight || 700;
            for (const el of changedEls) {
              const r = el.getBoundingClientRect();
              if (r.bottom >= 20 && r.top <= vh - 20) {
                anyVisible = true;
              } else if (!firstOffscreen) {
                firstOffscreen = {
                  line: Number(el.getAttribute("data-start-line") || "1"),
                  isAbove: r.top < 20
                };
              }
            }
            if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.externalDiffReport) {
              if (!anyVisible && firstOffscreen && changedEls.length > 0) {
                window.webkit.messageHandlers.externalDiffReport.postMessage({
                  outOfViewLine: firstOffscreen.line,
                  isAbove: firstOffscreen.isAbove,
                  changedCount: changedEls.length
                });
              } else {
                window.webkit.messageHandlers.externalDiffReport.postMessage({
                  outOfViewLine: null,
                  isAbove: false,
                  changedCount: 0
                });
              }
            }
          } else if (resetFingerprints) {
            if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.externalDiffReport) {
              window.webkit.messageHandlers.externalDiffReport.postMessage({ outOfViewLine: null, isAbove: false, changedCount: 0 });
            }
          }

          _prevBlockFingerprints = newFps;
        } catch (e) {
          document.getElementById("content").textContent = "预览渲染失败: " + e.message;
        }
      };

      let _suppressScrollReportUntil = 0;

      window.syncScroll = function(fraction) {
        _suppressScrollReportUntil = Date.now() + 140;
        const maxScroll = Math.max(document.documentElement.scrollHeight - window.innerHeight, 0);
        window.scrollTo({ top: maxScroll * fraction, behavior: "auto" });
      };

      window.setPreviewWidth = function(px) {
        _configuredMaxWidth = px || 0;
        applyEffectiveContentWidth();
      };

      // ===== Internal Relative Link, Anchor & Line Jumping =====
      function flashTargetElement(el) {
        if (!el) return;
        el.scrollIntoView({ behavior: "smooth", block: "center" });
        el.classList.remove("line-jump-flash");
        void el.offsetWidth;
        el.classList.add("line-jump-flash");
        setTimeout(() => el.classList.remove("line-jump-flash"), 1600);
      }

      window.scrollToAnchorSlug = function(anchorB64) {
        const raw = decodeB64UTF8(anchorB64).replace(/^#/, "").trim();
        if (!raw) return;
        let target = document.getElementById(raw) || document.getElementById(slugifyHeading(raw));
        if (!target) {
          const lower = raw.toLowerCase();
          const hs = document.querySelectorAll("#content h1, #content h2, #content h3, #content h4, #content h5, #content h6");
          for (const h of hs) {
            if ((h.textContent || "").trim().toLowerCase() === lower || slugifyHeading(h.textContent || "") === slugifyHeading(raw)) {
              target = h;
              break;
            }
          }
        }
        if (target) {
          _suppressHeadingSpyUntil = Date.now() + 450;
          flashTargetElement(target);
        }
      };

      window.scrollToSourceLine = function(targetLine, termB64) {
        const line = Math.max(1, Number(targetLine || 1));
        const term = decodeB64UTF8(termB64).trim();
        const container = document.getElementById("content");
        if (!container) return;
        const candidates = Array.from(container.querySelectorAll("[data-start-line]"));
        let best = null;
        let bestSpan = Infinity;
        for (const el of candidates) {
          const s = Number(el.getAttribute("data-start-line") || "0");
          const e = Number(el.getAttribute("data-end-line") || String(s));
          if (s <= line && line <= e) {
            const span = e - s;
            if (span <= bestSpan) {
              bestSpan = span;
              best = el;
            }
          }
        }
        if (!best) {
          for (const el of candidates) {
            const s = Number(el.getAttribute("data-start-line") || "0");
            if (s >= line) { best = el; break; }
            best = el;
          }
        }
        if (best) {
          _suppressHeadingSpyUntil = Date.now() + 450;
          flashTargetElement(best);
        }
        if (term) {
          window.findInPreview(termB64, 0, false);
        }
      };

      document.addEventListener("mousedown", function() {
        if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.paneFocused) {
          window.webkit.messageHandlers.paneFocused.postMessage(true);
        }
      }, true);

      document.addEventListener("contextmenu", function(e) {
        if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.paneFocused) {
          window.webkit.messageHandlers.paneFocused.postMessage(true);
        }
        _lastContextTarget = e.target;
      }, true);

      document.addEventListener("click", function(e) {
        const a = e.target && e.target.closest ? e.target.closest("#content a") : null;
        if (!a) return;
        const rawHref = a.getAttribute("href") || "";
        if (!rawHref) return;
        const inSplit = !!e.altKey;
        if (rawHref.startsWith("#")) {
          e.preventDefault();
          if (inSplit && window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.openRelativeLink) {
            window.webkit.messageHandlers.openRelativeLink.postMessage({ href: rawHref, inSplit: true });
            return;
          }
          const slug = decodeURIComponent(rawHref.slice(1));
          const b64 = btoa(unescape(encodeURIComponent(slug)));
          window.scrollToAnchorSlug(b64);
          return;
        }
        if (!/^(?:https?:|mailto:|tel:|javascript:)/i.test(rawHref)) {
          e.preventDefault();
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.openRelativeLink) {
            window.webkit.messageHandlers.openRelativeLink.postMessage({ href: rawHref, inSplit: inSplit });
          }
        }
      });

      // ===== Image Lightbox Controller =====
      function applyLightboxZoom() {
        const img = document.getElementById("img-lightbox-target");
        const label = document.getElementById("img-lightbox-zoom");
        if (img) img.style.transform = `scale(${_lightboxZoom})`;
        if (label) label.textContent = Math.round(_lightboxZoom * 100) + "%";
      }

      window.openImageLightbox = function(imgEl) {
        if (!imgEl || !imgEl.src) return;
        const box = document.getElementById("img-lightbox");
        const target = document.getElementById("img-lightbox-target");
        const cap = document.getElementById("img-lightbox-caption");
        _lightboxZoom = 1;
        target.src = imgEl.src;
        target.alt = imgEl.alt || "";
        if (cap) cap.textContent = imgEl.alt || "";
        applyLightboxZoom();
        box.classList.add("open");
      };

      window.closeImageLightbox = function(ev) {
        if (ev && ev.target && ev.target.id === "img-lightbox-target") return;
        const box = document.getElementById("img-lightbox");
        if (box) box.classList.remove("open");
      };

      window.stepLightboxZoom = function(delta) {
        _lightboxZoom = delta === 0 ? 1 : Math.min(4.0, Math.max(0.25, Math.round((_lightboxZoom + delta) * 20) / 20));
        applyLightboxZoom();
      };

      document.addEventListener("keydown", function(e) {
        if (e.key === "Escape") {
          const box = document.getElementById("img-lightbox");
          if (box && box.classList.contains("open")) {
            box.classList.remove("open");
          }
        }
      });

      document.getElementById("img-lightbox").addEventListener("wheel", function(e) {
        const box = document.getElementById("img-lightbox");
        if (!box || !box.classList.contains("open")) return;
        e.preventDefault();
        window.stepLightboxZoom(e.deltaY < 0 ? 0.12 : -0.12);
      }, { passive: false });

      // ===== AI Citation Line-Range Extractor (Right-Click & ⇧⌘C) =====
      function nearestLineElement(node) {
        let cur = node && node.nodeType === 1 ? node : (node ? node.parentElement : null);
        while (cur && cur.id !== "content") {
          if (cur.hasAttribute && cur.hasAttribute("data-start-line")) return cur;
          cur = cur.parentElement;
        }
        return null;
      }

      window.extractAICitation = function(includeSnippet) {
        const container = document.getElementById("content");
        const sel = window.getSelection();
        let startLine = null, endLine = null, snippet = "";

        if (sel && !sel.isCollapsed && sel.rangeCount > 0) {
          const range = sel.getRangeAt(0);
          snippet = sel.toString().trim();
          const allTracked = container ? Array.from(container.querySelectorAll("[data-start-line]")) : [];
          for (const el of allTracked) {
            if (range.intersectsNode(el)) {
              // Prefer deepest leaf blocks that intersect the selection
              const hasChildHit = Array.from(el.querySelectorAll("[data-start-line]")).some(ch => range.intersectsNode(ch));
              if (hasChildHit) continue;
              const s = Number(el.getAttribute("data-start-line") || "1");
              const e = Number(el.getAttribute("data-end-line") || String(s));
              startLine = startLine === null ? s : Math.min(startLine, s);
              endLine = endLine === null ? e : Math.max(endLine, e);
            }
          }
          if (startLine === null) {
            const aEl = nearestLineElement(range.startContainer);
            const bEl = nearestLineElement(range.endContainer);
            if (aEl) {
              startLine = Number(aEl.getAttribute("data-start-line") || "1");
              endLine = Number(aEl.getAttribute("data-end-line") || String(startLine));
            }
            if (bEl) {
              const bs = Number(bEl.getAttribute("data-start-line") || "1");
              const be = Number(bEl.getAttribute("data-end-line") || String(bs));
              startLine = startLine === null ? bs : Math.min(startLine, bs);
              endLine = endLine === null ? be : Math.max(endLine, be);
            }
          }
        }

        if (startLine === null && _lastContextTarget) {
          const ctxEl = nearestLineElement(_lastContextTarget);
          if (ctxEl) {
            startLine = Number(ctxEl.getAttribute("data-start-line") || "1");
            endLine = Number(ctxEl.getAttribute("data-end-line") || String(startLine));
            if (!snippet) snippet = (ctxEl.textContent || "").trim();
          }
        }

        if (startLine === null && container) {
          const anchor = captureViewportAnchor(container, _currentRenderMode);
          startLine = Math.max(1, anchor.line || 1);
          endLine = startLine;
        }

        if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.aiCitation) {
          window.webkit.messageHandlers.aiCitation.postMessage({
            startLine: startLine || 1,
            endLine: endLine || startLine || 1,
            snippet: snippet,
            includeSnippet: !!includeSnippet
          });
        }
      };

      // ===== WeChat / Feishu / Email Ready Rich-Text Copy Pipeline =====
      const LIGHT_PUBLISH_VARS = {
        "--bg": "#FFFFFF",
        "--surface": "#F4F6FA",
        "--border": "#DCE2EC",
        "--subtle-border": "#E5EAF2",
        "--text": "#252A35",
        "--heading": "#111827",
        "--strong": "#0F172A",
        "--muted": "#64748B",
        "--accent": "#2563EB",
        "--quote-bg": "#F1F5FD",
        "--quote-text": "#475569",
        "--inline-code-bg": "#F1F5F9",
        "--inline-code-text": "#B45309",
        "--code-bg": "#F6F8FA",
        "--code-header": "#EEF2F7",
        "--code-text": "#1E293B",
        "--uml-bg": "#F8FAFC",
        "--tok-kw": "#9333EA",
        "--tok-str": "#15803D",
        "--tok-com": "#64748B",
        "--tok-num": "#C2410C",
        "--tok-type": "#A16207",
        "--tok-fn": "#1D4ED8",
        "--tok-prop": "#0E7490",
        "--tok-tag": "#DC2626"
      };

      function rasterizeSVGForRichCopy(svgEl, forceLight) {
        return new Promise(resolve => {
          try {
            const cs = getComputedStyle(document.documentElement);
            const lookup = (name, fb) => {
              if (forceLight && LIGHT_PUBLISH_VARS[name]) return LIGHT_PUBLISH_VARS[name];
              return (cs.getPropertyValue(name) || "").trim() || fb;
            };
            const w = parseFloat(svgEl.getAttribute("width")) || (svgEl.viewBox && svgEl.viewBox.baseVal ? svgEl.viewBox.baseVal.width : 0) || svgEl.getBoundingClientRect().width || 640;
            const h = parseFloat(svgEl.getAttribute("height")) || (svgEl.viewBox && svgEl.viewBox.baseVal ? svgEl.viewBox.baseVal.height : 0) || svgEl.getBoundingClientRect().height || 320;
            const clone = svgEl.cloneNode(true);
            clone.setAttribute("xmlns", "http://www.w3.org/2000/svg");
            clone.setAttribute("width", String(Math.ceil(w)));
            clone.setAttribute("height", String(Math.ceil(h)));
            clone.removeAttribute("style");

            const bgRect = document.createElementNS("http://www.w3.org/2000/svg", "rect");
            bgRect.setAttribute("x", "0");
            bgRect.setAttribute("y", "0");
            bgRect.setAttribute("width", "100%");
            bgRect.setAttribute("height", "100%");
            bgRect.setAttribute("rx", "10");
            bgRect.setAttribute("fill", lookup("--uml-bg", "#F8FAFC"));
            clone.insertBefore(bgRect, clone.firstChild);

            let xml = new XMLSerializer().serializeToString(clone);
            xml = xml.replace(/var\((--[a-zA-Z0-9_-]+)\)/g, (_, vName) => lookup(vName, "#475569"));
            if (forceLight) {
              xml = xml
                .replace(/fill="#(?:1C1F2B|1B1D26|1E212E|1B1D27|1C1E28|13141A)"/gi, 'fill="#FFFFFF"')
                .replace(/fill="#232736"/gi, 'fill="#EEF2F8"')
                .replace(/fill="#(?:E6E9F4|EEF0F8)"/gi, 'fill="#1E293B"')
                .replace(/fill="#(?:C8CDD9|B7C5E8|A9B1D6|B6C2E8|8B96B8|9AA2BC)"/gi, 'fill="#475569"');
            }

            const scale = 2;
            const canvas = document.createElement("canvas");
            canvas.width = Math.ceil(w) * scale;
            canvas.height = Math.ceil(h) * scale;
            const ctx = canvas.getContext("2d");
            const img = new Image();
            img.onload = function() {
              ctx.scale(scale, scale);
              ctx.drawImage(img, 0, 0, Math.ceil(w), Math.ceil(h));
              resolve({ dataUrl: canvas.toDataURL("image/png"), width: Math.ceil(w) });
            };
            img.onerror = function() { resolve(null); };
            img.src = "data:image/svg+xml;charset=utf-8," + encodeURIComponent(xml);
          } catch (_) {
            resolve(null);
          }
        });
      }

      window.copyAsRichText = async function(forceLightPublish) {
        const contentEl = document.getElementById("content");
        if (!contentEl) return;
        const cs = getComputedStyle(document.documentElement);
        const pal = (name, fb) => (forceLightPublish && LIGHT_PUBLISH_VARS[name])
          ? LIGHT_PUBLISH_VARS[name]
          : ((cs.getPropertyValue(name) || "").trim() || fb);

        const clone = contentEl.cloneNode(true);
        clone.querySelectorAll(".frontmatter-card, .uml-zoom-bar, .code-copy-btn, .lang-badge, .tree-toolbar, .tree-path-btn, .pair-jump-pill").forEach(el => el.remove());

        // Rasterize all Mermaid / PlantUML SVG diagrams to 2x PNG <img> for WeChat / Feishu compatibility
        const liveBoxes = Array.from(contentEl.querySelectorAll(".uml-box"));
        const cloneBoxes = Array.from(clone.querySelectorAll(".uml-box"));
        for (let i = 0; i < cloneBoxes.length; i++) {
          const liveSvg = liveBoxes[i] && liveBoxes[i].querySelector(".uml-svg-stage svg");
          const cBox = cloneBoxes[i];
          const header = cBox.querySelector(".uml-box-header");
          if (header) header.remove();
          if (liveSvg) {
            const png = await rasterizeSVGForRichCopy(liveSvg, !!forceLightPublish);
            if (png && png.dataUrl) {
              cBox.innerHTML = `<img src="${png.dataUrl}" width="${png.width}" style="max-width:100%;height:auto;display:block;margin:0 auto;border-radius:8px;" />`;
              cBox.setAttribute("style", `margin:16px 0;padding:12px;background:${pal("--uml-bg","#F8FAFC")};border:1px solid ${pal("--border","#DCE2EC")};border-radius:10px;text-align:center;`);
            }
          }
        }

        const fontSans = `-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', sans-serif`;
        const fontMono = `'SF Mono', Menlo, Monaco, Consolas, monospace`;

        clone.querySelectorAll("h1, h2, h3, h4, h5, h6").forEach(h => {
          const lvl = Number(h.tagName.slice(1));
          const sizes = { 1: "24px", 2: "20px", 3: "17px", 4: "15.5px", 5: "14.5px", 6: "14px" };
          const bdr = lvl === 1 ? `border-bottom:1px solid ${pal("--border","#DCE2EC")};padding-bottom:8px;` : (lvl === 2 ? `border-bottom:1px solid ${pal("--subtle-border","#E5EAF2")};padding-bottom:5px;` : "");
          h.setAttribute("style", `font-family:${fontSans};color:${pal("--heading","#111827")};font-size:${sizes[lvl] || "16px"};font-weight:600;line-height:1.4;margin:22px 0 10px;${bdr}`);
        });
        clone.querySelectorAll("p").forEach(p => {
          p.setAttribute("style", `font-family:${fontSans};color:${pal("--text","#252A35")};font-size:15px;line-height:1.8;margin:11px 0;`);
        });
        clone.querySelectorAll("strong").forEach(el => {
          el.setAttribute("style", `color:${pal("--strong","#0F172A")};font-weight:600;`);
        });
        clone.querySelectorAll("a").forEach(el => {
          el.setAttribute("style", `color:${pal("--accent","#2563EB")};text-decoration:none;`);
        });
        clone.querySelectorAll("blockquote").forEach(bq => {
          bq.setAttribute("style", `margin:14px 0;padding:10px 16px;border-left:3.5px solid ${pal("--accent","#2563EB")};background:${pal("--quote-bg","#F1F5FD")};color:${pal("--quote-text","#475569")};border-radius:0 8px 8px 0;`);
        });
        const alertColors = {
          note: ["#2563EB", "#EFF6FF"],
          tip: ["#16A34A", "#F0FDF4"],
          important: ["#7C3AED", "#F5F3FF"],
          warning: ["#D97706", "#FFFBEB"],
          caution: ["#DC2626", "#FEF2F2"]
        };
        clone.querySelectorAll(".md-alert").forEach(al => {
          let fg = "#2563EB", bg = "#EFF6FF";
          for (const k of Object.keys(alertColors)) {
            if (al.classList.contains("md-alert-" + k)) { fg = alertColors[k][0]; bg = alertColors[k][1]; break; }
          }
          al.setAttribute("style", `margin:14px 0;padding:12px 16px;border-left:4px solid ${fg};background:${forceLightPublish ? bg : pal("--quote-bg", bg)};border-radius:0 8px 8px 0;`);
          const t = al.querySelector(".md-alert-title");
          if (t) {
            t.querySelectorAll("svg").forEach(s => s.remove());
            t.setAttribute("style", `color:${fg};font-weight:600;font-size:14px;margin-bottom:4px;`);
          }
        });
        clone.querySelectorAll("code").forEach(c => {
          if (c.parentElement && c.parentElement.tagName === "PRE") {
            c.setAttribute("style", `font-family:${fontMono};font-size:13px;line-height:1.65;color:${pal("--code-text","#1E293B")};background:transparent;white-space:pre;`);
          } else {
            c.setAttribute("style", `font-family:${fontMono};font-size:13.5px;background:${pal("--inline-code-bg","#F1F5F9")};color:${pal("--inline-code-text","#B45309")};padding:2px 6px;border-radius:4px;`);
          }
        });
        clone.querySelectorAll("pre").forEach(pre => {
          pre.setAttribute("style", `margin:14px 0;padding:14px 16px;background:${pal("--code-bg","#F6F8FA")};border:1px solid ${pal("--border","#DCE2EC")};border-radius:8px;overflow-x:auto;line-height:1.65;`);
        });
        const tokMap = {
          "tok-kw": "--tok-kw", "tok-str": "--tok-str", "tok-com": "--tok-com",
          "tok-num": "--tok-num", "tok-type": "--tok-type", "tok-fn": "--tok-fn",
          "tok-prop": "--tok-prop", "tok-tag": "--tok-tag"
        };
        for (const [cls, vName] of Object.entries(tokMap)) {
          clone.querySelectorAll("." + cls).forEach(sp => {
            sp.setAttribute("style", `color:${pal(vName, "#334155")};${cls === "tok-com" ? "font-style:italic;" : ""}`);
          });
        }
        clone.querySelectorAll("table").forEach(tbl => {
          tbl.setAttribute("style", `width:100%;border-collapse:collapse;margin:16px 0;font-size:14px;font-family:${fontSans};`);
        });
        clone.querySelectorAll("th").forEach(th => {
          const align = th.style.textAlign || "left";
          th.setAttribute("style", `border:1px solid ${pal("--border","#DCE2EC")};padding:8px 12px;background:${pal("--surface","#F4F6FA")};color:${pal("--heading","#111827")};font-weight:600;text-align:${align};`);
        });
        clone.querySelectorAll("td").forEach(td => {
          const align = td.style.textAlign || "left";
          td.setAttribute("style", `border:1px solid ${pal("--border","#DCE2EC")};padding:8px 12px;color:${pal("--text","#252A35")};text-align:${align};`);
        });
        clone.querySelectorAll("ul, ol").forEach(lst => {
          lst.setAttribute("style", `padding-left:24px;margin:10px 0;color:${pal("--text","#252A35")};font-size:15px;line-height:1.78;`);
        });
        clone.querySelectorAll("li").forEach(li => {
          li.setAttribute("style", `margin:4px 0;line-height:1.78;`);
        });
        clone.querySelectorAll("mark.md-highlight").forEach(mk => {
          mk.setAttribute("style", `background:#FEF08A;color:#1E293B;padding:1px 4px;border-radius:3px;`);
        });

        const wrapperBg = forceLightPublish ? "#FFFFFF" : pal("--bg", "#FFFFFF");
        const finalHTML = `<section style="font-family:${fontSans};font-size:15px;line-height:1.8;color:${pal("--text","#252A35")};background-color:${wrapperBg};padding:8px 4px;word-wrap:break-word;">${clone.innerHTML}</section>`;
        const plainText = (clone.innerText || clone.textContent || "").trim();

        if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.copyRichHTML) {
          window.webkit.messageHandlers.copyRichHTML.postMessage({
            html: finalHTML,
            text: plainText,
            lightPublish: !!forceLightPublish
          });
        }
      };

      const VALID_THEMES = new Set(["dark", "nord", "forest", "midnight", "light", "sepia", "sage", "rose"]);
      const LIGHT_THEMES = new Set(["light", "sepia", "sage", "rose"]);

      window.setTheme = function(theme) {
        const normalized = VALID_THEMES.has(theme) ? theme : "dark";
        const scheme = LIGHT_THEMES.has(normalized) ? "light" : "dark";
        document.documentElement.setAttribute("data-theme", normalized);
        document.documentElement.setAttribute("data-scheme", scheme);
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

      let _lastReportedHeading = -1;
      let _headingScrollRaf = 0;
      let _suppressHeadingSpyUntil = 0;

      function reportActiveHeading(force) {
        const hs = document.querySelectorAll("#content > h1, #content > h2, #content > h3, #content > h4, #content > h5, #content > h6");
        if (!hs || hs.length === 0) return;
        let active = 0;
        const atBottom = (window.scrollY > 10) && ((window.scrollY + window.innerHeight) >= (document.documentElement.scrollHeight - 24));
        if (atBottom) {
          active = hs.length - 1;
        } else {
          for (let i = 0; i < hs.length; i++) {
            const top = hs[i].getBoundingClientRect().top;
            if (top <= 120) {
              active = i;
            } else {
              break;
            }
          }
        }
        if (force || active !== _lastReportedHeading) {
          _lastReportedHeading = active;
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.activeHeading) {
            window.webkit.messageHandlers.activeHeading.postMessage(active);
          }
        }
      }

      window.addEventListener("scroll", function() {
        if (_headingScrollRaf) return;
        _headingScrollRaf = requestAnimationFrame(function() {
          _headingScrollRaf = 0;
          if (Date.now() >= _suppressHeadingSpyUntil) {
            reportActiveHeading(false);
          }
          if (Date.now() >= _suppressScrollReportUntil && window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.previewScroll) {
            const maxScroll = Math.max(document.documentElement.scrollHeight - window.innerHeight, 0);
            const frac = maxScroll > 0 ? Math.min(1, Math.max(0, window.scrollY / maxScroll)) : 0;
            window.webkit.messageHandlers.previewScroll.postMessage(frac);
          }
        });
      }, { passive: true });

      window.scrollToHeading = function(idx) {
        const hs = document.querySelectorAll("#content > h1, #content > h2, #content > h3, #content > h4, #content > h5, #content > h6");
        if (!hs || idx < 0 || idx >= hs.length) return;
        _suppressHeadingSpyUntil = Date.now() + 450;
        _lastReportedHeading = idx;
        const el = hs[idx];
        el.scrollIntoView({ behavior: "smooth", block: "center" });
        el.classList.remove("heading-flash");
        void el.offsetWidth;
        el.classList.add("heading-flash");
        setTimeout(() => el.classList.remove("heading-flash"), 1200);
      };

      window.getExportableHTML = function(title) {
        const themeAttr = document.documentElement.getAttribute("data-theme") || "dark";
        const schemeAttr = document.documentElement.getAttribute("data-scheme") || (LIGHT_THEMES.has(themeAttr) ? "light" : "dark");
        const styleEl = document.querySelector("style");
        const css = styleEl ? styleEl.textContent : "";
        const contentEl = document.getElementById("content");
        const clone = contentEl ? contentEl.cloneNode(true) : document.createElement("article");
        clone.querySelectorAll(".uml-zoom-bar, .code-copy-btn, .tree-toolbar, .tree-path-btn, .pair-jump-pill").forEach(el => el.remove());
        return `<!DOCTYPE html>\n<html lang="zh-CN" data-theme="${themeAttr}" data-scheme="${schemeAttr}">\n<head>\n<meta charset="UTF-8" />\n<meta name="viewport" content="width=device-width, initial-scale=1.0" />\n<title>${escapeHtml(title || "KView Export")}</title>\n<style>${css}</style>\n</head>\n<body>\n<article id="content" style="max-width:960px">${clone.innerHTML}</article>\n</body>\n</html>`;
      };

      // ===== Presentation Mode Engine =====
      let _presSlides = [];
      let _presIndex = 0;
      let _presEffectiveMode = "hr";

      function parsePresentationFrontmatter(fmLines) {
        const meta = { title: "", subtitle: "", author: "", date: "" };
        for (const raw of fmLines) {
          const kv = raw.match(/^([A-Za-z0-9_.-]+)\s*:\s*(.+)$/);
          if (!kv) continue;
          const k = kv[1].trim().toLowerCase();
          const v = kv[2].trim().replace(/^['"]|['"]$/g, "");
          if (k === "title") meta.title = v;
          else if (k === "subtitle" || k === "description") meta.subtitle = v;
          else if (k === "author" || k === "authors") meta.author = v;
          else if (k === "date") meta.date = v;
        }
        return meta;
      }

      function splitMarkdownForPresentation(md, strategy) {
        if (!md || !md.trim()) {
          return {
            effectiveMode: "hr",
            slides: [{
              html: `<div class="empty-hint">空白文档 — 暂无可演示的内容</div>`,
              title: "空白文档",
              preview: "",
              isCover: true
            }]
          };
        }

        const rawLines = md.replace(/\r\n/g, "\n").split("\n");
        let startIdx = 0;
        let fmMeta = { title: "", subtitle: "", author: "", date: "" };

        if (rawLines.length >= 3 && rawLines[0].trim() === "---") {
          let closeIdx = -1;
          let hasKV = false;
          for (let k = 1; k < Math.min(rawLines.length, 65); k++) {
            const t = rawLines[k].trim();
            if (t === "---" || t === "...") { closeIdx = k; break; }
            if (/^[A-Za-z0-9_\u4e00-\u9fff.-]+\s*:/.test(t)) hasKV = true;
          }
          if (closeIdx > 1 && hasKV) {
            fmMeta = parsePresentationFrontmatter(rawLines.slice(1, closeIdx));
            startIdx = closeIdx + 1;
          }
        }

        if (strategy === "continuous") {
          return {
            effectiveMode: "continuous",
            slides: [{
              html: renderMarkdown(md),
              title: fmMeta.title || "连续滚屏",
              preview: "",
              isCover: false
            }]
          };
        }

        _activeFootnotes = new Map();
        const mainLineObjs = [];
        let inFence = false;
        let fenceRe = null;

        for (let idx = startIdx; idx < rawLines.length; idx++) {
          const line = rawLines[idx];
          const lineNo = idx + 1;
          const fm = line.match(/^(`{3,}|~{3,})/);
          if (fm) {
            if (!inFence) {
              inFence = true;
              fenceRe = new RegExp(`^${fm[1][0] === "~" ? "~" : "`"}{${fm[1].length},}\\s*$`);
            } else if (fenceRe && fenceRe.test(line)) {
              inFence = false;
              fenceRe = null;
            }
            mainLineObjs.push({ text: line, lineNo, inFence: true });
            continue;
          }
          if (!inFence) {
            const fnDef = line.match(/^\[\^([^\]]+)\]:\s*(.*)$/);
            if (fnDef) {
              const fnId = fnDef[1].trim();
              const parts = [fnDef[2]];
              let endL = lineNo;
              while (idx + 1 < rawLines.length && (/^\s{2,}\S/.test(rawLines[idx + 1]) || /^\t\S/.test(rawLines[idx + 1]))) {
                idx++;
                endL = idx + 1;
                parts.push(rawLines[idx].trim());
              }
              _activeFootnotes.set(fnId, { text: parts.join(" "), startLine: lineNo, endLine: endL });
              continue;
            }
          }
          mainLineObjs.push({ text: line, lineNo, inFence });
        }

        const hrIndices = [];
        const h12Indices = [];
        const h3Indices = [];
        for (let k = 0; k < mainLineObjs.length; k++) {
          const o = mainLineObjs[k];
          if (o.inFence) continue;
          const trimmed = o.text.trim();
          if (/^(\*{3,}|-{3,}|_{3,})$/.test(trimmed)) {
            hrIndices.push(k);
          } else if (/^#{1,2}\s+/.test(o.text)) {
            h12Indices.push(k);
          } else if (/^###\s+/.test(o.text)) {
            h3Indices.push(k);
          }
        }

        let effectiveMode = "heading";
        const chunks = [];

        if (strategy === "hr" || (strategy === "auto" && hrIndices.length >= 1)) {
          effectiveMode = "hr";
          let cur = [];
          const hrSet = new Set(hrIndices);
          for (let k = 0; k < mainLineObjs.length; k++) {
            if (hrSet.has(k)) {
              if (cur.some(x => x.text.trim() !== "")) chunks.push(cur);
              cur = [];
            } else {
              cur.push(mainLineObjs[k]);
            }
          }
          if (cur.some(x => x.text.trim() !== "")) chunks.push(cur);
        } else {
          effectiveMode = "heading";
          const splitSet = new Set(h12Indices.length > 0 ? h12Indices : h3Indices);
          let cur = [];
          for (let k = 0; k < mainLineObjs.length; k++) {
            if (splitSet.has(k) && cur.some(x => x.text.trim() !== "")) {
              chunks.push(cur);
              cur = [mainLineObjs[k]];
            } else {
              cur.push(mainLineObjs[k]);
            }
          }
          if (cur.some(x => x.text.trim() !== "")) chunks.push(cur);
        }

        if (chunks.length === 0) {
          chunks.push(mainLineObjs);
        }

        const slides = chunks.map((chunkObjs, idx) => {
          _referencedFootnoteOrder = [];
          let slideHtml = renderMarkdownBlocks(chunkObjs, false);
          if (_referencedFootnoteOrder.length > 0 && _activeFootnotes.size > 0) {
            const fnItems = _referencedFootnoteOrder.map(id => {
              const def = _activeFootnotes.get(id);
              const safeId = id.replace(/[^A-Za-z0-9_-]/g, "_");
              const content = def ? parseInline(def.text) : escapeHtml(id);
              return `<li id="fn-${safeId}">${content}</li>`;
            }).join("");
            slideHtml += `\n<section class="footnotes-section"><hr /><ol>${fnItems}</ol></section>`;
          }

          const tmp = document.createElement("div");
          tmp.innerHTML = slideHtml;
          const firstHeading = tmp.querySelector("h1, h2, h3, h4, h5, h6");
          let title = firstHeading ? (firstHeading.textContent || "").trim() : "";
          if (!title) {
            const plain = (tmp.textContent || "").replace(/\s+/g, " ").trim();
            title = plain ? plain.slice(0, 36) : `第 ${idx + 1} 页`;
          }

          const hasHeavy = !!tmp.querySelector("pre, table, ul, ol, .uml-box, img, .math-block");
          const childCount = tmp.children.length;
          const firstTag = tmp.children[0] ? tmp.children[0].tagName : "";
          const isCover = (idx === 0 && !!tmp.querySelector("h1") && !hasHeavy && childCount <= 4)
            || (!hasHeavy && childCount <= 2 && /^H[12]$/.test(firstTag));

          if (idx === 0 && isCover && (fmMeta.author || fmMeta.date)) {
            const pills = [];
            if (fmMeta.author) pills.push(`<span class="pres-meta-pill">${escapeHtml(fmMeta.author)}</span>`);
            if (fmMeta.date) pills.push(`<span class="pres-meta-pill">${escapeHtml(fmMeta.date)}</span>`);
            slideHtml += `<div class="pres-cover-meta">${pills.join("")}</div>`;
          }

          if (firstHeading) firstHeading.remove();
          const previewText = (tmp.textContent || "").replace(/\s+/g, " ").trim().slice(0, 100);

          return {
            html: slideHtml,
            title: title,
            preview: previewText,
            isCover: isCover
          };
        });

        return { effectiveMode, slides };
      }

      function mountCurrentPresentationSlide(direction) {
        const container = document.getElementById("content");
        if (!container || _presSlides.length === 0) return;
        const slide = _presSlides[_presIndex] || _presSlides[0];
        const coverCls = slide.isCover ? " pres-cover" : "";
        const dirCls = direction < 0 ? " pres-from-prev" : "";
        container.innerHTML = `<div class="pres-stage"><div class="pres-slide${coverCls}${dirCls}">${slide.html}</div></div>`;
        const stage = container.querySelector(".pres-stage");
        if (stage) stage.scrollTop = 0;
      }

      function postPresentationState() {
        if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.presentationState) {
          window.webkit.messageHandlers.presentationState.postMessage({
            index: _presIndex,
            total: Math.max(1, _presSlides.length),
            effectiveMode: _presEffectiveMode,
            slides: _presSlides.map(s => ({ title: s.title, preview: s.preview, isCover: !!s.isCover }))
          });
        }
      }

      window.setPresentationFontScale = function(scale) {
        const s = Math.min(1.6, Math.max(0.75, Number(scale || 1.0)));
        document.documentElement.style.setProperty("--pres-scale", String(s));
      };

      window.renderPresentation = function(base64, mode, lang, splitMode, fontScale, preferredIndex) {
        try {
          const text = decodeB64UTF8(base64);
          const container = document.getElementById("content");
          const lowerLang = (lang || "").toLowerCase();
          document.documentElement.classList.add("presentation-mode");
          window.setPresentationFontScale(fontScale);

          if (mode === "code" || splitMode === "continuous") {
            document.documentElement.classList.add("pres-continuous");
            _presEffectiveMode = "continuous";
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
            _presSlides = [{ title: mode === "code" ? "代码演示" : "连续滚屏", preview: "", isCover: false }];
            _presIndex = 0;
            postPresentationState();
            return;
          }

          document.documentElement.classList.remove("pres-continuous");
          const parsed = splitMarkdownForPresentation(text, splitMode || "auto");
          _presEffectiveMode = parsed.effectiveMode;
          _presSlides = parsed.slides;
          const targetIdx = Math.max(0, Math.min(_presSlides.length - 1, Number(preferredIndex || 0)));
          _presIndex = targetIdx;
          mountCurrentPresentationSlide(1);
          postPresentationState();
        } catch (e) {
          document.getElementById("content").textContent = "演示渲染失败: " + e.message;
        }
      };

      window.goToPresentationSlide = function(index, direction) {
        if (_presEffectiveMode === "continuous" || _presSlides.length === 0) return;
        const nextIdx = Math.max(0, Math.min(_presSlides.length - 1, Number(index || 0)));
        const dir = typeof direction === "number" ? direction : (nextIdx < _presIndex ? -1 : 1);
        _presIndex = nextIdx;
        mountCurrentPresentationSlide(dir);
        postPresentationState();
      };

      window.scrollPresentationBy = function(deltaY) {
        const stage = document.querySelector(".pres-stage");
        if (stage && !document.documentElement.classList.contains("pres-continuous")) {
          stage.scrollBy({ top: deltaY, behavior: "smooth" });
        } else {
          window.scrollBy({ top: deltaY, behavior: "smooth" });
        }
      };

      document.addEventListener("click", function(e) {
        if (!document.documentElement.classList.contains("presentation-mode")) return;
        if (document.documentElement.classList.contains("pres-continuous")) return;
        if (e.button !== 0 || e.metaKey || e.ctrlKey || e.altKey) return;
        if (e.target && e.target.closest("a, button, summary, details, input, .uml-zoom-bar, img, pre, code, .tree-toolbar")) return;
        const sel = window.getSelection();
        if (sel && sel.toString().trim().length > 0) return;
        const w = window.innerWidth || 1000;
        if (e.clientX <= w * 0.10) {
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.presentationAction) {
            window.webkit.messageHandlers.presentationAction.postMessage("prev");
          }
        } else if (e.clientX >= w * 0.90) {
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.presentationAction) {
            window.webkit.messageHandlers.presentationAction.postMessage("next");
          }
        }
      });
    </script>
    </body>
    </html>
    """#
}
