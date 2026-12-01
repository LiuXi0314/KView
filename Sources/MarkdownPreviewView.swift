import AppKit
import SwiftUI
import WebKit

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?
    init(_ delegate: WKScriptMessageHandler) { self.delegate = delegate }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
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
    let findQuery: String
    let findCurrentIndex: Int
    let findCaseSensitive: Bool
    let findJumpRequestID: UUID

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.preferences.setValue(true, forKey: "developerExtrasEnabled")
        config.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
        config.userContentController.add(WeakScriptMessageHandler(context.coordinator), name: "copyText")

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")

        context.coordinator.webView = webView
        context.coordinator.lastTabID = tabID
        context.coordinator.pendingMarkdown = markdown
        context.coordinator.pendingFileKind = fileKind
        context.coordinator.pendingTheme = theme
        context.coordinator.pendingMaxWidth = maxWidth
        context.coordinator.currentBaseURL = documentBaseURL
        webView.loadHTMLString(Self.htmlTemplate, baseURL: documentBaseURL)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.updateBaseURLIfNeeded(documentBaseURL, template: Self.htmlTemplate)
        context.coordinator.updateTheme(theme)
        context.coordinator.updateContent(markdown, kind: fileKind, tabID: tabID)
        context.coordinator.updateScroll(scrollFraction)
        context.coordinator.updateMaxWidth(maxWidth)
        context.coordinator.updateFind(query: findQuery, index: findCurrentIndex, caseSensitive: findCaseSensitive, jumpID: findJumpRequestID)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        weak var webView: WKWebView?
        var isLoaded = false
        var currentBaseURL: URL?
        var lastTabID: UUID?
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

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "copyText", let text = message.body as? String {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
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
            case .image:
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
    }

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
      }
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
        overflow-x: auto;
        padding: 12px 0;
        font-family: "SF Mono", Menlo, Monaco, Consolas, monospace;
        font-size: 13px;
        line-height: 1.65;
      }
      .code-line { display: flex; padding: 0 16px 0 0; }
      .code-line:hover { background: var(--table-stripe); }
      .line-num {
        width: 52px; min-width: 52px; padding-right: 14px;
        text-align: right; color: var(--muted); opacity: 0.65; user-select: none;
      }
      .line-code { white-space: pre; color: var(--code-text); }
      .uml-box {
        background: var(--uml-bg);
        border: 1px solid var(--border);
        border-radius: 12px;
        padding: 18px;
        margin: 1.2em 0;
        overflow-x: auto;
        text-align: center;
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
        margin-bottom: 10px;
        letter-spacing: 0.04em;
      }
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
      }
      .tree-node.collapsed > .tree-children { display: none; }
      .tree-node.collapsed > .tree-row .tree-ellipsis { display: inline; }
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
          return `\u0000TOK${id}\u0000`;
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
          return code.replace(/\u0000TOK(\d+)\u0000/g, (_, idx) => tokens[Number(idx)]);
        }

        if (["yaml", "yml", "toml", "ini", "conf", "env"].includes(l)) {
          code = code.replace(/^(\s*)([A-Za-z0-9_.-]+)(\s*[:=])/gm, '$1<span class="tok-prop">$2</span>$3');
          code = code.replace(/\b(true|false|null|yes|no)\b/gi, '<span class="tok-kw">$1</span>');
          code = code.replace(/\b(\d+(?:\.\d+)?)\b/g, '<span class="tok-num">$1</span>');
          return code.replace(/\u0000TOK(\d+)\u0000/g, (_, idx) => tokens[Number(idx)]);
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
          code = code.replace(/(\u0000TOK\d+\u0000)(\s*:)/g, (m, tok, colon) => {
            const idx = Number(tok.replace(/\u0000TOK|\u0000/g, ""));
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

        return code.replace(/\u0000TOK(\d+)\u0000/g, (_, idx) => tokens[Number(idx)]);
      }

      // ===== Offline Diagram Router: Mermaid Flowchart + Mermaid UML + PlantUML =====
      function detectDiagramKind(lang, rawCode) {
        const l = (lang || "").toLowerCase().trim();
        if (["mermaid", "mermaiduml", "mermaid-uml"].includes(l)) {
          if (/^\s*(?:graph|flowchart)\b/m.test(rawCode)) return { type: "flowchart", badge: "MERMAID FLOWCHART" };
          if (/^\s*classDiagram\b/m.test(rawCode)) return { type: "uml", badge: "MERMAID UML" };
        }
        if (["plantuml", "puml", "uml", "classdiagram", "class-diagram"].includes(l)) {
          return { type: "uml", badge: "PLANTUML" };
        }
        if (/^\s*@startuml\b/m.test(rawCode)) return { type: "uml", badge: "PLANTUML" };
        if (/^\s*classDiagram\b/m.test(rawCode)) return { type: "uml", badge: "MERMAID UML" };
        if (/^\s*(?:graph|flowchart)\s+(?:TB|TD|LR|RL|BT)\b/m.test(rawCode)) return { type: "flowchart", badge: "MERMAID FLOWCHART" };
        return null;
      }

      // ===== 1. Offline Mermaid Flowchart Renderer (graph / flowchart + subgraph) =====
      function renderMermaidFlowchart(rawCode, badgeLabel) {
        const lines = rawCode.replace(/\r\n/g, "\n").split("\n");
        let dir = "TB";
        const nodes = new Map();
        const edges = [];
        const subgraphs = [];
        const sgStack = [];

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
          const t = tok.trim();
          let m;
          if ((m = t.match(/^([A-Za-z0-9_.\u4e00-\u9fff-]+)\s*\(\[([\s\S]+?)\]\)$/))) {
            return ensureNode(m[1], m[2].trim().replace(/^"|"$/g, ""), "pill");
          }
          if ((m = t.match(/^([A-Za-z0-9_.\u4e00-\u9fff-]+)\s*\(\(([\s\S]+?)\)\)$/))) {
            return ensureNode(m[1], m[2].trim().replace(/^"|"$/g, ""), "circle");
          }
          if ((m = t.match(/^([A-Za-z0-9_.\u4e00-\u9fff-]+)\s*\[([\s\S]+?)\]$/))) {
            return ensureNode(m[1], m[2].trim().replace(/^"|"$/g, ""), "rect");
          }
          if ((m = t.match(/^([A-Za-z0-9_.\u4e00-\u9fff-]+)\s*\(([\s\S]+?)\)$/))) {
            return ensureNode(m[1], m[2].trim().replace(/^"|"$/g, ""), "round");
          }
          if ((m = t.match(/^([A-Za-z0-9_.\u4e00-\u9fff-]+)\s*\{([\s\S]+?)\}$/))) {
            return ensureNode(m[1], m[2].trim().replace(/^"|"$/g, ""), "diamond");
          }
          if ((m = t.match(/^([A-Za-z0-9_.\u4e00-\u9fff-]+)$/))) {
            return ensureNode(m[1], null, null);
          }
          return null;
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
          if (/^(?:style|classDef|class|linkStyle|click)\b/.test(line)) continue;

          const sgMatch = line.match(/^subgraph\s+(.+)$/i);
          if (sgMatch) {
            let sgTitle = sgMatch[1].trim();
            const bracketTitle = sgTitle.match(/^[A-Za-z0-9_-]+\s*\[([^\]]+)\]$/);
            if (bracketTitle) sgTitle = bracketTitle[1].trim();
            sgTitle = sgTitle.replace(/^"|"$/g, "");
            const sgObj = { id: "sg_" + subgraphs.length, title: sgTitle };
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

        // Render subgraph containers behind nodes
        for (const sg of subgraphs) {
          const members = nodeList.filter(n => n.subgraph === sg.id);
          if (members.length === 0) continue;
          const minX = Math.min(...members.map(n => n.x)) - 16;
          const minY = Math.min(...members.map(n => n.y)) - 30;
          const maxX = Math.max(...members.map(n => n.x + n.w)) + 16;
          const maxY = Math.max(...members.map(n => n.y + n.h)) + 14;
          svgParts.push(`<rect x="${minX}" y="${minY}" width="${maxX - minX}" height="${maxY - minY}" rx="12" fill="#7AA2F7" fill-opacity="0.045" stroke="#363B52" stroke-width="1.2" stroke-dasharray="5 4"/>`);
          svgParts.push(`<text x="${minX + 12}" y="${minY + 18}" fill="#8B96B8" font-family="-apple-system, BlinkMacSystemFont, sans-serif" font-size="11.5" font-weight="600">${escapeHtml(sg.title)}</text>`);
        }

        // Render edges
        for (const e of edges) {
          const from = nodes.get(e.from);
          const to = nodes.get(e.to);
          if (!from || !to) continue;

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

          const stroke = e.dashed ? "#7AA2F7" : "#8E96B0";
          const sw = e.thick ? "2.4" : "1.4";
          const dashAttr = e.dashed ? ` stroke-dasharray="5 4"` : "";
          const markerAttr = e.noArrow ? "" : ` marker-end="url(#${uid}-${e.dashed ? "arrow-accent" : "arrow"})"`;
          svgParts.push(`<path d="${pathD}" fill="none" stroke="${stroke}" stroke-width="${sw}"${dashAttr}${markerAttr}/>`);

          if (e.label) {
            const lx = (x1 + x2) / 2;
            const ly = (y1 + y2) / 2;
            const pillW = Math.max(38, Math.ceil(measureTextUnits(e.label) * 7.0) + 16);
            svgParts.push(`<rect x="${lx - pillW / 2}" y="${ly - 10}" width="${pillW}" height="20" rx="10" fill="#1B1D27" stroke="#31364A" stroke-width="1"/>`);
            svgParts.push(`<text x="${lx}" y="${ly + 4}" text-anchor="middle" fill="#B6C2E8" font-family="-apple-system, BlinkMacSystemFont, sans-serif" font-size="11">${escapeHtml(e.label)}</text>`);
          }
        }

        // Render nodes
        for (const n of nodeList) {
          svgParts.push(`<g transform="translate(${n.x}, ${n.y})">`);
          if (n.shape === "diamond") {
            const mx = n.w / 2, my = n.h / 2;
            svgParts.push(`<polygon points="${mx},0 ${n.w},${my} ${mx},${n.h} 0,${my}" fill="#1E212E" stroke="#454C66" stroke-width="1.25"/>`);
          } else if (n.shape === "pill" || n.shape === "circle") {
            svgParts.push(`<rect x="0" y="0" width="${n.w}" height="${n.h}" rx="${n.h / 2}" fill="#1E212E" stroke="#454C66" stroke-width="1.25"/>`);
          } else {
            const rx = n.shape === "round" ? 14 : 9;
            svgParts.push(`<rect x="0" y="0" width="${n.w}" height="${n.h}" rx="${rx}" fill="#1C1F2B" stroke="#3A4056" stroke-width="1.2"/>`);
          }

          const lineH = 19;
          const startY = (n.h - (n.lines.length - 1) * lineH) / 2 + 4;
          n.lines.forEach((txt, idx) => {
            const y = startY + idx * lineH;
            svgParts.push(`<text x="${n.w / 2}" y="${y}" text-anchor="middle" fill="#E6E9F4" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="12.5">${escapeHtml(txt)}</text>`);
          });
          svgParts.push(`</g>`);
        }

        svgParts.push(`</svg>`);
        return `<div class="uml-box"><div class="uml-badge">${escapeHtml(badgeLabel || "MERMAID FLOWCHART")}</div>${svgParts.join("")}</div>`;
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
        let layoutDir = "TB";

        function resolveId(rawName) {
          const key = rawName.trim().replace(/^["`]|["`]$/g, "");
          return aliasMap.get(key) || key;
        }

        function ensureClass(rawId, displayName) {
          const id = resolveId(rawId);
          if (!id) return null;
          if (!classes.has(id)) {
            classes.set(id, {
              id,
              name: normalizeGenerics(displayName || id),
              stereotype: "",
              attrs: [],
              methods: []
            });
          } else if (displayName && classes.get(id).name === id) {
            classes.get(id).name = normalizeGenerics(displayName);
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

          const aliasDecl = line.match(/^(abstract\s+class|abstract|interface|enum|struct|record|entity|class)\s+"([^"]+)"\s+as\s+([A-Za-z0-9_.\u4e00-\u9fff]+)(?:\s*<<([^>]+)>>)?(?:\s+extends\s+([A-Za-z0-9_.,\s\u4e00-\u9fff]+?))?(?:\s+implements\s+([A-Za-z0-9_.,\s\u4e00-\u9fff]+?))?\s*(\{)?\s*$/i);
          if (aliasDecl) {
            const kind = aliasDecl[1].toLowerCase();
            const display = aliasDecl[2];
            const alias = aliasDecl[3];
            aliasMap.set(alias, alias);
            const cls = ensureClass(alias, display);
            if (aliasDecl[4]) cls.stereotype = aliasDecl[4].trim();
            else if (kind === "interface") cls.stereotype = "interface";
            else if (kind.startsWith("abstract")) cls.stereotype = "abstract";
            else if (kind === "enum") cls.stereotype = "enum";
            else if (kind === "struct") cls.stereotype = "struct";
            if (aliasDecl[5]) {
              for (const p of aliasDecl[5].split(",")) {
                const pt = p.trim(); if (pt) { ensureClass(pt); edges.push({ left: pt, right: alias, op: "<|--", label: "", cardLeft: "", cardRight: "" }); }
              }
            }
            if (aliasDecl[6]) {
              for (const iface of aliasDecl[6].split(",")) {
                const it = iface.trim(); if (it) { ensureClass(it); edges.push({ left: it, right: alias, op: "<|..", label: "", cardLeft: "", cardRight: "" }); }
              }
            }
            if (aliasDecl[7] === "{") currentClass = cls;
            continue;
          }

          const blockMatch = line.match(/^(abstract\s+class|abstract|interface|enum|struct|record|entity|class)\s+([A-Za-z0-9_.~<>\u4e00-\u9fff]+)(?:\s*<<([^>]+)>>)?(?:\s+extends\s+([A-Za-z0-9_.,\s\u4e00-\u9fff]+?))?(?:\s+implements\s+([A-Za-z0-9_.,\s\u4e00-\u9fff]+?))?\s*(\{)?\s*$/i);
          if (blockMatch) {
            const kind = blockMatch[1].toLowerCase();
            const rawName = blockMatch[2];
            const baseId = rawName.replace(/[~<].*$/, "");
            const cls = ensureClass(baseId, rawName);
            if (blockMatch[3]) cls.stereotype = blockMatch[3].trim();
            else if (kind === "interface") cls.stereotype = "interface";
            else if (kind.startsWith("abstract")) cls.stereotype = "abstract";
            else if (kind === "enum") cls.stereotype = "enum";
            else if (kind === "struct") cls.stereotype = "struct";
            if (blockMatch[4]) {
              for (const p of blockMatch[4].split(",")) {
                const pt = p.trim(); if (pt) { ensureClass(pt); edges.push({ left: pt, right: baseId, op: "<|--", label: "", cardLeft: "", cardRight: "" }); }
              }
            }
            if (blockMatch[5]) {
              for (const iface of blockMatch[5].split(",")) {
                const it = iface.trim(); if (it) { ensureClass(it); edges.push({ left: it, right: baseId, op: "<|..", label: "", cardLeft: "", cardRight: "" }); }
              }
            }
            if (blockMatch[6] === "{") currentClass = cls;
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

        for (const n of nodes) {
          svgParts.push(`<g transform="translate(${n.x}, ${n.y})">`);
          svgParts.push(`<rect x="0" y="0" width="${n.w}" height="${n.h}" rx="10" fill="#1B1D26" stroke="#34384A" stroke-width="1.2"/>`);
          svgParts.push(`<path d="M 10 0 H ${n.w - 10} Q ${n.w} 0 ${n.w} 10 V ${n.headerH} H 0 V 10 Q 0 0 10 0 Z" fill="#232736"/>`);

          if (n.stereotype) {
            svgParts.push(`<text x="${n.w / 2}" y="18" text-anchor="middle" fill="#7AA2F7" font-family="SF Mono, Menlo, monospace" font-size="11">«${escapeHtml(n.stereotype)}»</text>`);
            svgParts.push(`<text x="${n.w / 2}" y="38" text-anchor="middle" fill="#EEF0F8" font-family="-apple-system, BlinkMacSystemFont, sans-serif" font-size="13.5" font-weight="600">${escapeHtml(n.name)}</text>`);
          } else {
            svgParts.push(`<text x="${n.w / 2}" y="23" text-anchor="middle" fill="#EEF0F8" font-family="-apple-system, BlinkMacSystemFont, sans-serif" font-size="13.5" font-weight="600">${escapeHtml(n.name)}</text>`);
          }

          svgParts.push(`<line x1="0" y1="${n.headerH}" x2="${n.w}" y2="${n.headerH}" stroke="#34384A" stroke-width="1"/>`);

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
        return `<div class="uml-box"><div class="uml-badge">${escapeHtml(dialectLabel || "UML CLASS DIAGRAM")}</div>${svgParts.join("")}</div>`;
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

          const fenceMatch = line.match(/^```([^\s`]*)\s*$/);
          if (fenceMatch) {
            const lang = fenceMatch[1] || "";
            const codeLines = [];
            i++;
            while (i < lines.length && !/^```\s*$/.test(lines[i])) {
              codeLines.push(lines[i]);
              i++;
            }
            if (i < lines.length) i++;
            const rawBlock = codeLines.join("\n");
            const diagram = detectDiagramKind(lang, rawBlock);
            if (diagram) {
              if (diagram.type === "flowchart") {
                html.push(renderMermaidFlowchart(rawBlock, diagram.badge));
              } else {
                html.push(renderUMLClassDiagram(rawBlock, diagram.badge));
              }
            } else {
              const badge = lang ? `<span class="lang-badge">${escapeHtml(lang)}</span>` : "";
              const highlighted = highlightCode(rawBlock, lang);
              html.push(`<pre>${badge}<code>${highlighted}</code></pre>`);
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
            !/^```/.test(lines[i]) &&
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
          return `
            <div class="tree-node${collapsedClass}">
              <div class="tree-row" data-search="${escapeHtml(String(key ?? ""))}">
                <span class="tree-toggle" onclick="window.toggleTreeNode(this)">▾</span>
                ${keyHtml}<span>${open}</span>
                <span class="tree-ellipsis"><span class="tree-count">… ${countLabel}</span><span>${close}</span></span>
                <span class="tree-count">${countLabel}</span>
                ${copyBtn}
              </div>
              <div class="tree-children">${childrenHtml}<div class="tree-row"><span class="tree-leaf-spacer"></span><span>${close}</span></div></div>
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
            <div class="tree-row" data-search="${escapeHtml(tag + " " + attrSearch)}">
              <span class="tree-toggle" onclick="window.toggleTreeNode(this)">▾</span>
              <span>&lt;</span><span class="tok-tag">${escapeHtml(tag)}</span>${attrs}<span>&gt;</span>
              <span class="tree-ellipsis"><span class="tree-count">… ${countLabel}</span><span>&lt;/</span><span class="tok-tag">${escapeHtml(tag)}</span><span>&gt;</span></span>
              <span class="tree-count">${countLabel}</span>
              ${copyBtn}
            </div>
            <div class="tree-children">${childrenHtml}<div class="tree-row"><span class="tree-leaf-spacer"></span><span>&lt;/</span><span class="tok-tag">${escapeHtml(tag)}</span><span>&gt;</span></div></div>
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

      function renderCodeLines(rawCode, lang) {
        const highlighted = highlightCode(rawCode, lang);
        const lines = highlighted.replace(/\r\n/g, "\n").split("\n");
        return lines.map((lineHtml, idx) =>
          `<div class="code-line"><span class="line-num">${idx + 1}</span><span class="line-code">${lineHtml || " "}</span></div>`
        ).join("");
      }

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
    </script>
    </body>
    </html>
    """#
}
