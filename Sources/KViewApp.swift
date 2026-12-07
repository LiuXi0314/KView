import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var openURLHandler: (([URL]) -> Void)?
    var confirmCloseHandler: (() -> Bool)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if !urls.isEmpty {
            openURLHandler?(urls)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if let confirm = confirmCloseHandler, !confirm() {
            return .terminateCancel
        }
        return .terminateNow
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if let confirm = confirmCloseHandler {
            return confirm()
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct KViewApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var state = AppState()

    var body: some Scene {
        WindowGroup {
            ContentView(state: state)
                .frame(minWidth: 760, minHeight: 500)
                .ignoresSafeArea(.all, edges: .top)
                .onAppear {
                    appDelegate.openURLHandler = { urls in
                        for url in urls {
                            state.handleOpen(url: url)
                        }
                    }
                    appDelegate.confirmCloseHandler = {
                        state.confirmCloseAllDirtyTabs()
                    }
                    configureWindowAppearance()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 740)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("新建空标签页") { state.newDocument() }
                    .keyboardShortcut("t", modifiers: .command)

                Button("新建空文件") { state.newDocument() }
                    .keyboardShortcut("n", modifiers: .command)

                Button("在目录中新建空文件...") { state.newEmptyFileInFolder() }
                    .keyboardShortcut("n", modifiers: [.command, .shift])

                Divider()

                Button("打开文件...") { state.openFilePanel() }
                    .keyboardShortcut("o", modifiers: .command)

                Button("打开文件夹...") { state.openFolderPanel() }
                    .keyboardShortcut("o", modifiers: [.command, .shift])

                Button("快速打开文件...") { state.openQuickOpen() }
                    .keyboardShortcut("p", modifiers: .command)

                Divider()

                Button("保存") { state.saveDocument() }
                    .keyboardShortcut("s", modifiers: .command)

                Button("另存为...") { state.saveDocumentAs() }
                    .keyboardShortcut("s", modifiers: [.command, .shift])

                Divider()

                Button("导出为 PDF...") { state.exportPreviewAsPDF() }
                    .keyboardShortcut("e", modifiers: [.command, .shift])

                Button("导出为 HTML...") { state.exportPreviewAsHTML() }

                Divider()

                Button("关闭当前标签页") { state.closeActiveTab() }
                    .keyboardShortcut("w", modifiers: .command)

                Button("关闭其他标签页") { state.closeOtherTabs(keeping: state.activeTabID) }
                    .disabled(state.tabs.count <= 1)

                Button("关闭左侧标签页") { state.closeTabsToLeft(of: state.activeTabID) }
                    .disabled(!state.canCloseLeft(of: state.activeTabID))

                Button("关闭右侧标签页") { state.closeTabsToRight(of: state.activeTabID) }
                    .disabled(!state.canCloseRight(of: state.activeTabID))

                Button("关闭全部标签页") { state.closeAllTabs() }
                    .keyboardShortcut("w", modifiers: [.command, .shift])
            }

            CommandGroup(after: .textEditing) {
                Divider()

                Button("查找...") { state.openFindBar(showReplace: false) }
                    .keyboardShortcut("f", modifiers: .command)

                Button("查找与替换...") { state.openFindBar(showReplace: true) }
                    .keyboardShortcut("f", modifiers: [.command, .option])

                Button("查找下一个") { state.findNext() }
                    .keyboardShortcut("g", modifiers: .command)

                Button("查找上一个") { state.findPrevious() }
                    .keyboardShortcut("g", modifiers: [.command, .shift])
            }

            CommandMenu("视图") {
                Button(state.isSidebarVisible ? "隐藏侧边栏" : "显示侧边栏") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        state.isSidebarVisible.toggle()
                    }
                }
                .keyboardShortcut("\\", modifiers: .command)

                Button("切换大纲视图") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        state.toggleOutlineTab()
                    }
                }
                .keyboardShortcut("o", modifiers: [.command, .option])

                Button(state.showLineNumbers ? "隐藏行号" : "显示行号") {
                    state.toggleLineNumbers()
                }
                .keyboardShortcut("l", modifiers: [.command, .option])

                Button("切换深色 / 浅色外观") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        state.toggleTheme()
                    }
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])

                Divider()

                Button("上一个标签页") { state.selectPreviousTab() }
                    .keyboardShortcut("[", modifiers: [.command, .shift])

                Button("下一个标签页") { state.selectNextTab() }
                    .keyboardShortcut("]", modifiers: [.command, .shift])

                Divider()

                Button("仅编辑模式") { state.viewMode = .editorOnly }
                    .keyboardShortcut("1", modifiers: .command)

                Button("双栏预览模式") { state.viewMode = .split }
                    .keyboardShortcut("2", modifiers: .command)

                Button("仅预览模式") { state.viewMode = .previewOnly }
                    .keyboardShortcut("3", modifiers: .command)

                Divider()

                Button("加宽预览行宽") { state.widenPreview() }
                    .keyboardShortcut("]", modifiers: .command)

                Button("收窄预览行宽") { state.narrowPreview() }
                    .keyboardShortcut("[", modifiers: .command)

                Button("切换满宽预览") { state.toggleFullPreviewWidth() }
                    .keyboardShortcut("0", modifiers: .command)

                Divider()

                Button("放大预览") { state.zoomInPreview() }
                    .keyboardShortcut("=", modifiers: .command)

                Button("缩小预览") { state.zoomOutPreview() }
                    .keyboardShortcut("-", modifiers: .command)

                Button("重置预览缩放 (100%)") { state.resetPreviewZoom() }
                    .keyboardShortcut("0", modifiers: [.command, .option])
            }

            CommandMenu("格式") {
                Button("格式化代码 / 文档（保持原顺序）") { state.formatCurrentCode(sortKeysOverride: false) }
                    .keyboardShortcut("f", modifiers: [.shift, .option])

                Button("格式化 JSON（按键名排序）") { state.formatCurrentCode(sortKeysOverride: true) }

                Toggle("JSON 格式化默认按键名排序", isOn: $state.sortJSONKeysOnFormat)

                Divider()

                Button("加粗") { state.triggerFormat(.bold) }
                    .keyboardShortcut("b", modifiers: .command)

                Button("斜体") { state.triggerFormat(.italic) }
                    .keyboardShortcut("i", modifiers: .command)

                Button("行内代码") { state.triggerFormat(.inlineCode) }
                    .keyboardShortcut("e", modifiers: .command)

                Button("插入链接") { state.triggerFormat(.link) }
                    .keyboardShortcut("k", modifiers: .command)

                Button("二级标题") { state.triggerFormat(.heading) }
                    .keyboardShortcut("h", modifiers: [.command, .shift])
            }
        }
    }

    private func configureWindowAppearance() {
        DispatchQueue.main.async {
            NSApp.appearance = state.theme.nsAppearance
            if let window = NSApp.windows.first {
                window.delegate = appDelegate
                window.appearance = state.theme.nsAppearance
                window.styleMask.insert(.fullSizeContentView)
                window.titlebarAppearsTransparent = true
                window.titleVisibility = .hidden
                window.isMovableByWindowBackground = false
                window.backgroundColor = state.theme.palette.nsWindowBg
            }
        }
    }
}
