import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

struct PresentationSlideInfo: Identifiable, Equatable {
    let id: Int
    let title: String
    let preview: String
    let isCover: Bool
}

@MainActor
final class PresentationSessionModel: ObservableObject {
    @Published var currentIndex: Int = 0
    @Published var totalSlides: Int = 1
    @Published var slides: [PresentationSlideInfo] = []
    @Published var effectiveMode: String = "hr"
    @Published var isOverviewVisible: Bool = false
    @Published var isBlackout: Bool = false
    @Published var isLaserEnabled: Bool = false
    @Published var laserPoint: CGPoint = .zero
    @Published var isLaserVisible: Bool = false
    @Published var isHUDVisible: Bool = true
    @Published var isHUDHovered: Bool = false
    @Published var isHUDLocked: Bool = false
    @Published var isThemePopoverVisible: Bool = false
    @Published var isShortcutsHelpVisible: Bool = false
    @Published var isFullscreen: Bool = false
    @Published var didEnterFullscreenHere: Bool = false
    @Published var elapsedSeconds: Int = 0
    @Published var isTimerPaused: Bool = false
    @Published var slideCommandNonce: Int = 0
    @Published var slideDirection: Int = 1
    @Published var scrollDeltaNonce: Int = 0
    @Published var scrollDeltaAmount: Double = 0

    weak var appState: AppState?
    private weak var managedWindow: NSWindow?
    private var keyMonitor: Any?
    private var mouseMonitor: Any?
    private var hudHideTask: Task<Void, Never>?
    private var timerTask: Task<Void, Never>?
    private var fsEnterObserver: NSObjectProtocol?
    private var fsExitObserver: NSObjectProtocol?
    private var appResignObserver: NSObjectProtocol?
    private var appActiveObserver: NSObjectProtocol?
    private var autoPausedOnResign: Bool = false
    private var isSetUp: Bool = false

    deinit {
        if let km = keyMonitor { NSEvent.removeMonitor(km) }
        if let mm = mouseMonitor { NSEvent.removeMonitor(mm) }
        if let obs = fsEnterObserver { NotificationCenter.default.removeObserver(obs) }
        if let obs = fsExitObserver { NotificationCenter.default.removeObserver(obs) }
        if let obs = appResignObserver { NotificationCenter.default.removeObserver(obs) }
        if let obs = appActiveObserver { NotificationCenter.default.removeObserver(obs) }
        hudHideTask?.cancel()
        timerTask?.cancel()
    }

    func setup(appState: AppState) {
        guard !isSetUp else { return }
        isSetUp = true
        self.appState = appState

        let window = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible }) ?? NSApp.windows.first
        self.managedWindow = window
        if let window = window {
            self.isFullscreen = window.styleMask.contains(.fullScreen)
            syncTrafficLightsWithHUD()

            fsEnterObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didEnterFullScreenNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.isFullscreen = true
                    self?.syncTrafficLightsWithHUD()
                }
            }
            fsExitObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didExitFullScreenNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.isFullscreen = false
                    self?.didEnterFullscreenHere = false
                    if self?.isSetUp == true {
                        self?.syncTrafficLightsWithHUD()
                    }
                }
            }
        }

        appResignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                if !self.isTimerPaused {
                    self.isTimerPaused = true
                    self.autoPausedOnResign = true
                }
            }
        }
        appActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                if self.autoPausedOnResign {
                    self.isTimerPaused = false
                    self.autoPausedOnResign = false
                }
            }
        }

        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let self = self else { break }
                if !self.isTimerPaused && !self.isBlackout {
                    self.elapsedSeconds += 1
                }
            }
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self else { return event }
            return self.handleKeyDown(event)
        }

        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            guard let self = self else { return event }
            self.handleMouseMoved(event)
            return event
        }

        scheduleHUDAutoHide()
    }

    func teardown() {
        guard isSetUp else { return }
        isSetUp = false

        if let km = keyMonitor {
            NSEvent.removeMonitor(km)
            keyMonitor = nil
        }
        if let mm = mouseMonitor {
            NSEvent.removeMonitor(mm)
            mouseMonitor = nil
        }
        if let obs = fsEnterObserver {
            NotificationCenter.default.removeObserver(obs)
            fsEnterObserver = nil
        }
        if let obs = fsExitObserver {
            NotificationCenter.default.removeObserver(obs)
            fsExitObserver = nil
        }
        if let obs = appResignObserver {
            NotificationCenter.default.removeObserver(obs)
            appResignObserver = nil
        }
        if let obs = appActiveObserver {
            NotificationCenter.default.removeObserver(obs)
            appActiveObserver = nil
        }
        hudHideTask?.cancel()
        hudHideTask = nil
        timerTask?.cancel()
        timerTask = nil

        if let window = managedWindow {
            setTrafficLightsHidden(false, on: window)
            if didEnterFullscreenHere && window.styleMask.contains(.fullScreen) {
                window.toggleFullScreen(nil)
            }
        }
        for w in NSApp.windows {
            setTrafficLightsHidden(false, on: w)
        }
        didEnterFullscreenHere = false
    }

    private func setTrafficLightsHidden(_ hidden: Bool, on window: NSWindow?) {
        guard let window = window else { return }
        let buttons: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        for type in buttons {
            window.standardWindowButton(type)?.isHidden = hidden
        }
    }

    private func syncTrafficLightsWithHUD() {
        guard isSetUp else { return }
        if isFullscreen {
            // macOS manages titlebar/traffic lights natively in Full Screen
            setTrafficLightsHidden(false, on: managedWindow)
        } else {
            setTrafficLightsHidden(!isHUDVisible || isBlackout, on: managedWindow)
        }
    }

    func bumpHUD() {
        if !isHUDVisible {
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                isHUDVisible = true
            } else {
                withAnimation(.easeOut(duration: 0.16)) {
                    isHUDVisible = true
                }
            }
            syncTrafficLightsWithHUD()
        }
        scheduleHUDAutoHide()
    }

    func scheduleHUDAutoHide() {
        hudHideTask?.cancel()
        if isHUDLocked || NSWorkspace.shared.isVoiceOverEnabled {
            return
        }
        hudHideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            guard !Task.isCancelled, let self = self else { return }
            if !self.isHUDLocked && !NSWorkspace.shared.isVoiceOverEnabled && !self.isHUDHovered && !self.isThemePopoverVisible && !self.isOverviewVisible && !self.isShortcutsHelpVisible {
                if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                    self.isHUDVisible = false
                } else {
                    withAnimation(.easeInOut(duration: 0.28)) {
                        self.isHUDVisible = false
                    }
                }
                self.syncTrafficLightsWithHUD()
            }
        }
    }

    func toggleHUDLock() {
        isHUDLocked.toggle()
        if isHUDLocked {
            hudHideTask?.cancel()
            bumpHUD()
        } else {
            scheduleHUDAutoHide()
        }
    }

    func goNext() {
        bumpHUD()
        if effectiveMode == "continuous" {
            scrollDeltaAmount = 420
            scrollDeltaNonce &+= 1
            return
        }
        guard currentIndex + 1 < totalSlides else { return }
        slideDirection = 1
        currentIndex += 1
        slideCommandNonce &+= 1
    }

    func goPrev() {
        bumpHUD()
        if effectiveMode == "continuous" {
            scrollDeltaAmount = -420
            scrollDeltaNonce &+= 1
            return
        }
        guard currentIndex > 0 else { return }
        slideDirection = -1
        currentIndex -= 1
        slideCommandNonce &+= 1
    }

    func jumpToSlide(_ index: Int) {
        bumpHUD()
        let clamped = max(0, min(totalSlides - 1, index))
        slideDirection = clamped < currentIndex ? -1 : 1
        currentIndex = clamped
        slideCommandNonce &+= 1
        isOverviewVisible = false
    }

    func toggleFullscreen() {
        bumpHUD()
        guard let w = managedWindow ?? NSApp.keyWindow else { return }
        if !w.styleMask.contains(.fullScreen) {
            didEnterFullscreenHere = true
        } else {
            didEnterFullscreenHere = false
        }
        w.toggleFullScreen(nil)
    }

    func resetTimer() {
        elapsedSeconds = 0
        isTimerPaused = false
        bumpHUD()
    }

    var formattedElapsedTime: String {
        let m = elapsedSeconds / 60
        let s = elapsedSeconds % 60
        return String(format: "%02d:%02d", m, s)
    }

    var isContinuousOrSingleMedia: Bool {
        effectiveMode == "continuous" || effectiveMode == "image"
    }

    private func handleMouseMoved(_ event: NSEvent) {
        bumpHUD()
        if isLaserEnabled {
            let win = event.window ?? managedWindow
            let loc = event.locationInWindow
            let h = win?.contentView?.bounds.height ?? win?.frame.height ?? 800
            laserPoint = CGPoint(x: loc.x, y: h - loc.y)
            if !isLaserVisible {
                isLaserVisible = true
            }
        }
    }

    private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
        if event.modifierFlags.contains(.command) || event.modifierFlags.contains(.control) {
            return event
        }

        let keyCode = event.keyCode
        let rawChars = event.characters ?? ""
        let chars = (event.charactersIgnoringModifiers ?? "").lowercased()

        if isBlackout {
            withAnimation(.easeInOut(duration: 0.18)) {
                isBlackout = false
            }
            bumpHUD()
            return nil
        }

        if isShortcutsHelpVisible {
            if keyCode == 53 || rawChars == "?" || chars == "?" {
                withAnimation(.easeOut(duration: 0.15)) {
                    isShortcutsHelpVisible = false
                }
                bumpHUD()
                return nil
            }
            return nil
        }

        if isOverviewVisible {
            if keyCode == 53 || chars == "g" {
                withAnimation(.easeOut(duration: 0.16)) {
                    isOverviewVisible = false
                }
                bumpHUD()
                return nil
            }
            if keyCode == 124 || keyCode == 125 || keyCode == 49 {
                let next = min(totalSlides - 1, currentIndex + 1)
                currentIndex = next
                return nil
            }
            if keyCode == 123 || keyCode == 126 {
                let prev = max(0, currentIndex - 1)
                currentIndex = prev
                return nil
            }
            if keyCode == 36 || keyCode == 76 {
                jumpToSlide(currentIndex)
                return nil
            }
            return nil
        }

        switch keyCode {
        case 53: // Esc
            appState?.exitPresentationMode()
            return nil
        case 124, 125, 49, 121, 36, 76: // Right, Down, Space, PageDown, Return, Enter
            goNext()
            return nil
        case 123, 126, 116, 51: // Left, Up, PageUp, Backspace
            goPrev()
            return nil
        case 115: // Home
            jumpToSlide(0)
            return nil
        case 119: // End
            jumpToSlide(max(0, totalSlides - 1))
            return nil
        default:
            break
        }

        if rawChars == "?" || (chars == "/" && event.modifierFlags.contains(.shift)) {
            withAnimation(.easeOut(duration: 0.15)) {
                isShortcutsHelpVisible.toggle()
            }
            bumpHUD()
            return nil
        }

        switch chars {
        case "g":
            if !isContinuousOrSingleMedia && effectiveMode != "pdf" && totalSlides > 0 {
                withAnimation(.easeOut(duration: 0.16)) {
                    isOverviewVisible.toggle()
                }
                bumpHUD()
            }
            return nil
        case "l":
            isLaserEnabled.toggle()
            if !isLaserEnabled { isLaserVisible = false }
            bumpHUD()
            return nil
        case "b":
            withAnimation(.easeInOut(duration: 0.18)) {
                isBlackout.toggle()
            }
            bumpHUD()
            return nil
        case "f":
            toggleFullscreen()
            return nil
        case "t":
            withAnimation(.easeInOut(duration: 0.16)) {
                appState?.toggleTheme()
            }
            bumpHUD()
            return nil
        case "+", "=":
            appState?.stepPresentationFontScale(by: 0.1)
            bumpHUD()
            return nil
        case "-":
            appState?.stepPresentationFontScale(by: -0.1)
            bumpHUD()
            return nil
        case "0":
            appState?.resetPresentationFontScale()
            bumpHUD()
            return nil
        default:
            return event
        }
    }
}

// MARK: - Presentation WebView (Markdown / Code / JSON / XML)

private final class PresentationWeakMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?
    init(_ delegate: WKScriptMessageHandler) { self.delegate = delegate }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

private struct PresentationWebView: NSViewRepresentable {
    let tabID: UUID
    let text: String
    let externalReloadVersion: Int
    let fileKind: FileKind
    let theme: AppTheme
    let documentBaseURL: URL?
    let splitMode: PresentationSplitMode
    let fontScale: Double
    let slideIndex: Int
    let slideCommandNonce: Int
    let slideDirection: Int
    let scrollDeltaNonce: Int
    let scrollDeltaAmount: Double
    @ObservedObject var session: PresentationSessionModel
    var onToast: ((String) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(session: session)
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
        let handler = PresentationWeakMessageHandler(context.coordinator)
        config.userContentController.add(handler, name: "presentationState")
        config.userContentController.add(handler, name: "presentationAction")
        config.userContentController.add(handler, name: "copyText")
        config.userContentController.add(handler, name: "copyImage")
        config.userContentController.add(handler, name: "saveSVG")

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")

        let c = context.coordinator
        c.webView = webView
        c.currentBaseURL = documentBaseURL
        c.pendingTheme = theme
        c.pendingText = text
        c.pendingFileKind = fileKind
        c.pendingTabID = tabID
        c.pendingReloadVersion = externalReloadVersion
        c.pendingSplitMode = splitMode
        c.pendingFontScale = fontScale
        c.pendingSlideIndex = slideIndex
        c.lastSlideCommandNonce = slideCommandNonce
        c.lastScrollDeltaNonce = scrollDeltaNonce
        c.onToast = onToast

        webView.loadHTMLString(MarkdownPreviewView.resolvedHTMLTemplate, baseURL: documentBaseURL)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        let c = context.coordinator
        c.session = session
        c.onToast = onToast
        c.updateBaseURLIfNeeded(documentBaseURL)
        c.updateTheme(theme)
        c.updatePresentation(
            text: text,
            kind: fileKind,
            tabID: tabID,
            reloadVersion: externalReloadVersion,
            splitMode: splitMode,
            fontScale: fontScale,
            preferredIndex: slideIndex
        )
        c.updateFontScale(fontScale)
        c.updateSlideCommand(index: slideIndex, direction: slideDirection, nonce: slideCommandNonce)
        c.updateScrollCommand(delta: scrollDeltaAmount, nonce: scrollDeltaNonce)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        weak var webView: WKWebView?
        weak var session: PresentationSessionModel?
        var onToast: ((String) -> Void)?
        var isLoaded = false
        var currentBaseURL: URL?

        var pendingTheme: AppTheme = .dark
        var pendingText: String = ""
        var pendingFileKind: FileKind = .markdown
        var pendingTabID: UUID?
        var pendingReloadVersion: Int = 0
        var pendingSplitMode: PresentationSplitMode = .auto
        var pendingFontScale: Double = 1.0
        var pendingSlideIndex: Int = 0

        private var lastAppliedTheme: AppTheme?
        private var lastRenderedText: String = ""
        private var lastRenderedKind: FileKind?
        private var lastRenderedTabID: UUID?
        private var lastRenderedReloadVersion: Int = -1
        private var lastRenderedSplitMode: PresentationSplitMode?
        private var lastAppliedFontScale: Double = -1
        var lastSlideCommandNonce: Int = 0
        var lastScrollDeltaNonce: Int = 0

        init(session: PresentationSessionModel) {
            self.session = session
        }

        func updateBaseURLIfNeeded(_ newBaseURL: URL?) {
            guard newBaseURL != currentBaseURL, let webView = webView else { return }
            currentBaseURL = newBaseURL
            isLoaded = false
            lastAppliedTheme = nil
            lastRenderedText = ""
            webView.loadHTMLString(MarkdownPreviewView.resolvedHTMLTemplate, baseURL: newBaseURL)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            applyThemeNow(pendingTheme)
            renderNow()
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url {
                if !url.isFileURL {
                    NSWorkspace.shared.open(url)
                }
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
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

        func updatePresentation(
            text: String,
            kind: FileKind,
            tabID: UUID,
            reloadVersion: Int,
            splitMode: PresentationSplitMode,
            fontScale: Double,
            preferredIndex: Int
        ) {
            pendingText = text
            pendingFileKind = kind
            pendingTabID = tabID
            pendingReloadVersion = reloadVersion
            pendingSplitMode = splitMode
            pendingFontScale = fontScale
            pendingSlideIndex = preferredIndex
            guard isLoaded else { return }
            let changed = (text != lastRenderedText)
                || (kind != lastRenderedKind)
                || (tabID != lastRenderedTabID)
                || (reloadVersion != lastRenderedReloadVersion)
                || (splitMode != lastRenderedSplitMode)
            guard changed else { return }
            renderNow()
        }

        private func renderNow() {
            guard isLoaded, let webView = webView else { return }
            let tabChanged = (lastRenderedTabID != nil && pendingTabID != lastRenderedTabID)
            lastRenderedText = pendingText
            lastRenderedKind = pendingFileKind
            lastRenderedTabID = pendingTabID
            lastRenderedReloadVersion = pendingReloadVersion
            lastRenderedSplitMode = pendingSplitMode
            lastAppliedFontScale = pendingFontScale

            let b64 = Data(pendingText.utf8).base64EncodedString()
            let modeStr: String
            let langStr: String
            switch pendingFileKind {
            case .markdown:
                modeStr = "markdown"
                langStr = ""
            case .code(let lang):
                modeStr = "code"
                langStr = lang.replacingOccurrences(of: "'", with: "")
            case .image, .pdf:
                return
            }
            let splitStr = pendingSplitMode.jsValue
            let idx = tabChanged ? 0 : pendingSlideIndex
            webView.evaluateJavaScript(
                "window.renderPresentation('\(b64)', '\(modeStr)', '\(langStr)', '\(splitStr)', \(pendingFontScale), \(idx));",
                completionHandler: nil
            )
        }

        func updateFontScale(_ scale: Double) {
            pendingFontScale = scale
            guard isLoaded, let webView = webView else { return }
            if abs(scale - lastAppliedFontScale) < 0.005 { return }
            lastAppliedFontScale = scale
            webView.evaluateJavaScript("window.setPresentationFontScale(\(scale));", completionHandler: nil)
        }

        func updateSlideCommand(index: Int, direction: Int, nonce: Int) {
            guard nonce != lastSlideCommandNonce else { return }
            lastSlideCommandNonce = nonce
            pendingSlideIndex = index
            guard isLoaded, let webView = webView else { return }
            webView.evaluateJavaScript("window.goToPresentationSlide(\(index), \(direction));", completionHandler: nil)
        }

        func updateScrollCommand(delta: Double, nonce: Int) {
            guard nonce != lastScrollDeltaNonce else { return }
            lastScrollDeltaNonce = nonce
            guard isLoaded, let webView = webView else { return }
            webView.evaluateJavaScript("window.scrollPresentationBy(\(delta));", completionHandler: nil)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "presentationState", let dict = message.body as? [String: Any] {
                let idx = (dict["index"] as? Int) ?? 0
                let total = max(1, (dict["total"] as? Int) ?? 1)
                let effMode = (dict["effectiveMode"] as? String) ?? "hr"
                let rawSlides = (dict["slides"] as? [[String: Any]]) ?? []
                let parsedSlides = rawSlides.enumerated().map { offset, item in
                    PresentationSlideInfo(
                        id: offset,
                        title: (item["title"] as? String) ?? "第 \(offset + 1) 页",
                        preview: (item["preview"] as? String) ?? "",
                        isCover: (item["isCover"] as? Bool) ?? false
                    )
                }
                DispatchQueue.main.async { [weak self] in
                    guard let s = self?.session else { return }
                    s.currentIndex = idx
                    s.totalSlides = total
                    s.effectiveMode = effMode
                    s.slides = parsedSlides
                }
                return
            }
            if message.name == "presentationAction", let action = message.body as? String {
                DispatchQueue.main.async { [weak self] in
                    if action == "next" {
                        self?.session?.goNext()
                    } else if action == "prev" {
                        self?.session?.goPrev()
                    }
                }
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
    }
}

// MARK: - Presentation PDF Stage

private struct PresentationPDFStageView: NSViewRepresentable {
    let tabID: UUID
    let url: URL
    let theme: AppTheme
    let slideIndex: Int
    let slideCommandNonce: Int
    @ObservedObject var state: AppState
    @ObservedObject var session: PresentationSessionModel

    func makeCoordinator() -> Coordinator {
        Coordinator(session: session)
    }

    func makeNSView(context: Context) -> PDFView {
        let pdfView = PDFView()
        pdfView.autoScales = true
        pdfView.displayMode = .singlePage
        pdfView.displayDirection = .horizontal
        pdfView.displaysPageBreaks = false
        pdfView.backgroundColor = theme.palette.nsPDFBg

        let c = context.coordinator
        c.pdfView = pdfView
        c.lastSlideCommandNonce = slideCommandNonce
        c.attachDocument(state.pdfDocument(for: tabID, url: url), tabID: tabID)
        return pdfView
    }

    func updateNSView(_ nsView: PDFView, context: Context) {
        let c = context.coordinator
        c.session = session
        nsView.backgroundColor = theme.palette.nsPDFBg
        if c.lastTabID != tabID {
            c.attachDocument(state.pdfDocument(for: tabID, url: url), tabID: tabID)
        }
        if slideCommandNonce != c.lastSlideCommandNonce {
            c.lastSlideCommandNonce = slideCommandNonce
            if let doc = nsView.document, let page = doc.page(at: max(0, min(doc.pageCount - 1, slideIndex))) {
                nsView.go(to: page)
            }
        }
    }

    final class Coordinator: NSObject {
        weak var pdfView: PDFView?
        weak var session: PresentationSessionModel?
        var lastTabID: UUID?
        var lastSlideCommandNonce: Int = 0
        private var pageObserver: NSObjectProtocol?

        init(session: PresentationSessionModel) {
            self.session = session
        }

        deinit {
            if let obs = pageObserver { NotificationCenter.default.removeObserver(obs) }
        }

        func attachDocument(_ doc: PDFDocument?, tabID: UUID) {
            lastTabID = tabID
            guard let pdfView = pdfView else { return }
            if let obs = pageObserver {
                NotificationCenter.default.removeObserver(obs)
                pageObserver = nil
            }
            pdfView.document = doc
            let count = max(1, doc?.pageCount ?? 1)
            let idx: Int
            if let cur = pdfView.currentPage, let doc = doc {
                idx = doc.index(for: cur)
            } else {
                idx = 0
            }
            DispatchQueue.main.async { [weak self] in
                self?.session?.effectiveMode = "pdf"
                self?.session?.totalSlides = count
                self?.session?.currentIndex = idx
                self?.session?.slides = []
            }
            pageObserver = NotificationCenter.default.addObserver(
                forName: .PDFViewPageChanged,
                object: pdfView,
                queue: .main
            ) { [weak self] _ in
                guard let self = self,
                      let pv = self.pdfView,
                      let doc = pv.document,
                      let page = pv.currentPage else { return }
                let pageIdx = doc.index(for: page)
                Task { @MainActor [weak self] in
                    self?.session?.currentIndex = pageIdx
                }
            }
        }
    }
}

// MARK: - Main Presentation View

struct PresentationView: View {
    @ObservedObject var state: AppState
    @StateObject private var session = PresentationSessionModel()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    private var p: ThemePalette { state.theme.palette }
    private var pane: PaneDocument { state.activeTab.focusedPane }

    private var progressFraction: Double {
        if session.isContinuousOrSingleMedia { return 1.0 }
        guard session.totalSlides > 1 else { return 1.0 }
        return Double(session.currentIndex + 1) / Double(session.totalSlides)
    }

    var body: some View {
        ZStack {
            p.previewBg
                .ignoresSafeArea()

            // Stage
            stageContent
                .ignoresSafeArea()

            // Bottom ultra-thin accent progress bar
            VStack {
                Spacer()
                GeometryReader { geo in
                    Rectangle()
                        .fill(p.accent.opacity(0.85))
                        .frame(width: max(4, geo.size.width * CGFloat(progressFraction)), height: 2.5)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: progressFraction)
                }
                .frame(height: 2.5)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            // Floating auto-hide HUD
            if session.isHUDVisible && !session.isBlackout && !session.isOverviewVisible {
                VStack {
                    Spacer()
                    floatingHUD
                        .padding(.bottom, 22)
                }
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
            }

            // Overview Grid (G)
            if session.isOverviewVisible {
                overviewGridOverlay
                    .transition(.opacity)
                    .zIndex(20)
            }

            // Shortcuts Help (?)
            if session.isShortcutsHelpVisible {
                shortcutsHelpOverlay
                    .transition(.opacity)
                    .zIndex(25)
            }

            // Blackout Curtain (B)
            if session.isBlackout {
                blackoutOverlay
                    .transition(.opacity)
                    .zIndex(30)
            }

            // Laser Pointer (L)
            if session.isLaserEnabled && session.isLaserVisible && !session.isBlackout {
                ZStack {
                    Circle()
                        .fill(Color.red.opacity(0.32))
                        .frame(width: 28, height: 28)
                        .blur(radius: 4)
                    Circle()
                        .fill(Color(red: 1.0, green: 0.24, blue: 0.24))
                        .frame(width: 11, height: 11)
                        .shadow(color: Color.red.opacity(0.9), radius: 6)
                }
                .position(session.laserPoint)
                .allowsHitTesting(false)
                .zIndex(40)
            }
        }
        .preferredColorScheme(state.theme.colorScheme)
        .onAppear {
            session.setup(appState: state)
            if pane.fileKind.isImage {
                session.effectiveMode = "image"
                session.totalSlides = 1
                session.currentIndex = 0
            }
        }
        .onDisappear {
            session.teardown()
        }
        .onChange(of: pane.id) { _ in
            if pane.fileKind.isImage {
                session.effectiveMode = "image"
                session.totalSlides = 1
                session.currentIndex = 0
            }
        }
        .onChange(of: state.presentationCommand) { cmd in
            guard let cmd = cmd else { return }
            switch cmd.action {
            case .toggleOverview:
                if !session.isContinuousOrSingleMedia && session.effectiveMode != "pdf" {
                    session.isOverviewVisible.toggle()
                    session.bumpHUD()
                }
            case .toggleLaser:
                session.isLaserEnabled.toggle()
                if !session.isLaserEnabled { session.isLaserVisible = false }
                session.bumpHUD()
            case .toggleBlackout:
                session.isBlackout.toggle()
                session.bumpHUD()
            case .toggleHUDLock:
                session.toggleHUDLock()
            }
        }
    }

    @ViewBuilder
    private var stageContent: some View {
        if pane.fileKind.isPDF, let url = pane.fileURL {
            PresentationPDFStageView(
                tabID: pane.id,
                url: url,
                theme: state.theme,
                slideIndex: session.currentIndex,
                slideCommandNonce: session.slideCommandNonce,
                state: state,
                session: session
            )
        } else if pane.fileKind.isImage, let url = pane.fileURL {
            ImagePreviewView(
                url: url,
                state: state,
                slot: state.activeTab.effectiveFocusedSlot,
                isPresentation: true
            )
        } else {
            PresentationWebView(
                tabID: pane.id,
                text: pane.text,
                externalReloadVersion: pane.externalReloadVersion,
                fileKind: pane.fileKind,
                theme: state.theme,
                documentBaseURL: pane.fileURL?.deletingLastPathComponent(),
                splitMode: state.presentationSplitMode,
                fontScale: state.presentationFontScale,
                slideIndex: session.currentIndex,
                slideCommandNonce: session.slideCommandNonce,
                slideDirection: session.slideDirection,
                scrollDeltaNonce: session.scrollDeltaNonce,
                scrollDeltaAmount: session.scrollDeltaAmount,
                session: session,
                onToast: { state.showToast($0) }
            )
        }
    }

    private var floatingHUD: some View {
        HStack(spacing: 6) {
            if !session.isContinuousOrSingleMedia {
                HUDIconButton(
                    systemName: "chevron.left",
                    helpText: "上一页 (←)",
                    disabled: session.currentIndex <= 0,
                    palette: p
                ) {
                    session.goPrev()
                }

                Button {
                    if session.effectiveMode != "pdf" {
                        withAnimation(.easeOut(duration: 0.16)) {
                            session.isOverviewVisible.toggle()
                        }
                    }
                    session.bumpHUD()
                } label: {
                    Text("\(session.currentIndex + 1) / \(session.totalSlides)")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(p.textPrimary)
                        .padding(.horizontal, 8)
                        .frame(height: 28)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(p.surfaceHover))
                }
                .buttonStyle(.plain)
                .help(session.effectiveMode == "pdf" ? "当前页码" : "打开幻灯片总览网格 (G)")

                HUDIconButton(
                    systemName: "chevron.right",
                    helpText: "下一页 (→ / 空格)",
                    disabled: session.currentIndex + 1 >= session.totalSlides,
                    palette: p
                ) {
                    session.goNext()
                }

                hudDivider
            }

            if pane.fileKind.isMarkdown {
                Menu {
                    Section("分页策略") {
                        ForEach(PresentationSplitMode.allCases) { mode in
                            Button {
                                state.presentationSplitMode = mode
                                session.bumpHUD()
                            } label: {
                                if state.presentationSplitMode == mode {
                                    Label("\(mode.rawValue) — \(mode.shortHint)", systemImage: "checkmark")
                                } else {
                                    Text("\(mode.rawValue) — \(mode.shortHint)")
                                }
                            }
                        }
                    }
                    if state.presentationSplitMode == .auto {
                        Divider()
                        Text("当前自动识别：\(session.effectiveMode == "hr" ? "按 --- 分隔符分页" : "按标题分页")")
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "rectangle.split.2x1")
                            .font(.system(size: 11))
                        Text(state.presentationSplitMode.rawValue)
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundStyle(p.textSecondary)
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(p.surfaceHover))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("切换幻灯片分页方式")

                if !session.isContinuousOrSingleMedia {
                    HUDIconButton(
                        systemName: "square.grid.2x2",
                        helpText: "幻灯片总览网格 (G)",
                        isActive: session.isOverviewVisible,
                        palette: p
                    ) {
                        withAnimation(.easeOut(duration: 0.16)) {
                            session.isOverviewVisible.toggle()
                        }
                        session.bumpHUD()
                    }
                }
            }

            if !pane.fileKind.isBinaryMedia {
                HStack(spacing: 2) {
                    HUDIconButton(
                        systemName: "textformat.size.smaller",
                        helpText: "减小演示字号 (-)",
                        palette: p
                    ) {
                        state.stepPresentationFontScale(by: -0.1)
                        session.bumpHUD()
                    }

                    Button {
                        state.resetPresentationFontScale()
                        session.bumpHUD()
                    } label: {
                        Text("\(Int(round(state.presentationFontScale * 100)))%")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(abs(state.presentationFontScale - 1.0) > 0.02 ? p.accent : p.textSecondary)
                            .frame(minWidth: 38, minHeight: 26)
                    }
                    .buttonStyle(.plain)
                    .help("重置演示字号为 100% (0)")

                    HUDIconButton(
                        systemName: "textformat.size.larger",
                        helpText: "增大演示字号 (+)",
                        palette: p
                    ) {
                        state.stepPresentationFontScale(by: 0.1)
                        session.bumpHUD()
                    }
                }

                hudDivider
            }

            HUDIconButton(
                systemName: "scope",
                helpText: "激光笔指示器 (L)",
                isActive: session.isLaserEnabled,
                tint: session.isLaserEnabled ? Color.red : nil,
                palette: p
            ) {
                session.isLaserEnabled.toggle()
                if !session.isLaserEnabled { session.isLaserVisible = false }
                session.bumpHUD()
            }

            HUDIconButton(
                systemName: "eye.slash",
                helpText: "黑屏暂停 (B)",
                isActive: session.isBlackout,
                palette: p
            ) {
                withAnimation(.easeInOut(duration: 0.18)) {
                    session.isBlackout.toggle()
                }
                session.bumpHUD()
            }

            Button {
                session.isTimerPaused.toggle()
                session.bumpHUD()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: session.isTimerPaused ? "pause.fill" : "timer")
                        .font(.system(size: 10.5))
                    Text(session.formattedElapsedTime)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                }
                .foregroundStyle(session.isTimerPaused ? p.accent : p.textSecondary)
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(p.surfaceHover))
            }
            .buttonStyle(.plain)
            .help("点击暂停/继续计时，右键可重置归零")
            .contextMenu {
                Button(session.isTimerPaused ? "继续计时" : "暂停计时") {
                    session.isTimerPaused.toggle()
                }
                Button("计时归零") {
                    session.resetTimer()
                }
            }

            hudDivider

            HUDIconButton(
                systemName: "paintpalette",
                helpText: "切换颜色主题 (T)",
                isActive: session.isThemePopoverVisible,
                palette: p
            ) {
                session.isThemePopoverVisible.toggle()
                session.bumpHUD()
            }
            .popover(isPresented: $session.isThemePopoverVisible, arrowEdge: .top) {
                ThemePickerPopoverView(state: state) {
                    session.bumpHUD()
                }
            }

            HUDIconButton(
                systemName: "questionmark.circle",
                helpText: "快捷键说明 (?)",
                isActive: session.isShortcutsHelpVisible,
                palette: p
            ) {
                withAnimation(.easeOut(duration: 0.15)) {
                    session.isShortcutsHelpVisible.toggle()
                }
                session.bumpHUD()
            }

            HUDIconButton(
                systemName: session.isHUDLocked ? "pin.fill" : "pin",
                helpText: session.isHUDLocked ? "取消锁定控制栏（恢复自动隐藏）" : "锁定控制栏常驻显示",
                isActive: session.isHUDLocked,
                palette: p
            ) {
                session.toggleHUDLock()
            }

            HUDIconButton(
                systemName: session.isFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                helpText: session.isFullscreen ? "退出全屏 (F)" : "进入全屏 (F)",
                isActive: session.isFullscreen,
                palette: p
            ) {
                session.toggleFullscreen()
            }

            Button {
                state.exitPresentationMode()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text("退出")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(p.textPrimary)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(p.accentSoftBg))
            }
            .buttonStyle(.plain)
            .help("退出演示模式 (Esc / ⌥⌘P)")
            .accessibilityLabel(Text("退出演示模式"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            AccessibleMaterialSurface(
                material: .hudWindow,
                tintColor: p.headerBg,
                tintOpacity: state.theme.isDark ? 0.72 : 0.78
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(p.hairline.opacity(contrast == .increased ? 1.8 : 1.2), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(state.theme.isDark ? 0.45 : 0.18), radius: 20, y: 8)
        .onHover { hovering in
            session.isHUDHovered = hovering
            if hovering {
                session.bumpHUD()
            } else {
                session.scheduleHUDAutoHide()
            }
        }
    }

    private var hudDivider: some View {
        Rectangle()
            .fill(p.hairline)
            .frame(width: 1, height: 16)
            .padding(.horizontal, 2)
    }

    private var overviewGridOverlay: some View {
        ZStack {
            AccessibleMaterialSurface(
                material: .hudWindow,
                tintColor: p.previewBg,
                tintOpacity: 0.86
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(p.accent)
                    Text("幻灯片总览")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(p.textPrimary)
                    Text("(\(session.slides.count) 页)")
                        .font(.system(size: 13))
                        .foregroundStyle(p.textMuted)
                    Spacer()
                    Button("关闭 (Esc / G)") {
                        withAnimation(.easeOut(duration: 0.15)) {
                            session.isOverviewVisible = false
                        }
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(p.textSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 7).fill(p.surfaceHover))
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 18)

                Rectangle()
                    .fill(p.hairline)
                    .frame(height: 1)

                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 280), spacing: 16)], spacing: 16) {
                        ForEach(session.slides) { slide in
                            OverviewSlideCard(
                                slide: slide,
                                isSelected: slide.id == session.currentIndex,
                                palette: p
                            ) {
                                session.jumpToSlide(slide.id)
                            }
                        }
                    }
                    .padding(28)
                }
            }
        }
    }

    private var shortcutsHelpOverlay: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.easeOut(duration: 0.15)) {
                        session.isShortcutsHelpVisible = false
                    }
                }

            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Image(systemName: "keyboard")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(p.accent)
                    Text("演示模式快捷键")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(p.textPrimary)
                    Spacer()
                    Button {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                            session.isShortcutsHelpVisible = false
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(p.textMuted)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("关闭快捷键说明"))
                }

                Divider()

                VStack(spacing: 8) {
                    shortcutRow(keys: "→  ↓  空格  Enter", desc: "下一页（连续模式下向下滚屏）")
                    shortcutRow(keys: "←  ↑  Backspace", desc: "上一页（连续模式下向上滚屏）")
                    shortcutRow(keys: "Home  /  End", desc: "跳至首页 / 末页")
                    shortcutRow(keys: "G", desc: "打开 / 关闭幻灯片总览网格")
                    shortcutRow(keys: "L", desc: "开启 / 关闭激光笔红点")
                    shortcutRow(keys: "B", desc: "黑屏暂停（再按任意键恢复）")
                    shortcutRow(keys: "F", desc: "切换原生 macOS 全屏")
                    shortcutRow(keys: "T", desc: "循环切换 8 套护眼颜色主题")
                    shortcutRow(keys: "+  /  -  /  0", desc: "增大 / 减小 / 重置演示字号")
                    shortcutRow(keys: "?  /  Esc", desc: "显示帮助 / 退出演示模式")
                }
            }
            .padding(22)
            .frame(width: 410)
            .background(
                AccessibleMaterialSurface(
                    material: .hudWindow,
                    tintColor: p.headerBg,
                    tintOpacity: state.theme.isDark ? 0.85 : 0.90
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(p.hairline.opacity(1.2), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.4), radius: 28, y: 12)
        }
    }

    private func shortcutRow(keys: String, desc: String) -> some View {
        HStack {
            Text(keys)
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .foregroundStyle(p.accent)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 5).fill(p.accentSoftBg))
                .frame(width: 158, alignment: .leading)
            Text(desc)
                .font(.system(size: 12))
                .foregroundStyle(p.textPrimary)
            Spacer()
        }
    }

    private var blackoutOverlay: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        session.isBlackout = false
                    }
                }
            VStack {
                Spacer()
                Text("演示已暂停 · 按 B、Esc 或点击画面恢复")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.35))
                    .padding(.bottom, 28)
            }
        }
    }
}

private struct HUDIconButton: View {
    let systemName: String
    let helpText: String
    var isActive: Bool = false
    var disabled: Bool = false
    var tint: Color? = nil
    let palette: ThemePalette
    let action: () -> Void

    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12.5, weight: isActive ? .semibold : .regular))
                .foregroundStyle(
                    disabled
                    ? palette.textMuted.opacity(0.35)
                    : (isActive ? (tint ?? palette.accent) : (hover.isHovered ? palette.textPrimary : palette.textSecondary))
                )
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isActive ? palette.accentSoftBg : (hover.isHovered && !disabled ? palette.surfaceHover : Color.clear))
                )
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { hovering in
            hover.isHovered = hovering
        }
        .help(helpText)
        .accessibilityLabel(Text(helpText))
    }
}

private struct OverviewSlideCard: View {
    let slide: PresentationSlideInfo
    let isSelected: Bool
    let palette: ThemePalette
    let action: () -> Void

    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("\(slide.id + 1)")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(isSelected ? palette.accent : palette.textMuted)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(isSelected ? palette.accentSoftBg : palette.surfaceHover))

                    if slide.isCover {
                        Text("封面")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().strokeBorder(palette.accent.opacity(0.45), lineWidth: 0.75))
                    }
                    Spacer()
                }

                Text(slide.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if !slide.preview.isEmpty {
                    Text(slide.preview)
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.textMuted)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(height: 146, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(palette.editorBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        isSelected ? palette.accent : (hover.isHovered ? palette.textMuted.opacity(0.5) : palette.hairline),
                        lineWidth: isSelected ? 2 : 1
                    )
            )
            .shadow(color: Color.black.opacity(isSelected ? 0.22 : 0.08), radius: isSelected ? 10 : 4, y: 3)
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hover.isHovered = hovering
        }
    }
}
