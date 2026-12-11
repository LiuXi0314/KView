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
                .onOpenURL { url in
                    state.handleOpen(url: url)
                }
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
                    processLaunchCLIArguments()
                }
        }
        .handlesExternalEvents(matching: Set(arrayLiteral: "*"))
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 740)
        .commands {
            CommandGroup(after: .appInfo) {
                Divider()
                Button("安装 'kview' 命令行工具…") {
                    installKViewCLITool()
                }
            }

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

                Button("复制为富文本（公众号 / 飞书白底排版）") { state.copyPreviewAsRichText(forceLightPublishTheme: true) }
                    .disabled(!state.currentFileKind.isMarkdown)

                Button("复制为富文本（按当前主题配色）") { state.copyPreviewAsRichText(forceLightPublishTheme: false) }
                    .disabled(!state.currentFileKind.isMarkdown)

                Divider()

                Button(state.activeTab.isSplit ? "关闭当前焦点分屏" : "关闭当前标签页") { state.closeActiveTab() }
                    .keyboardShortcut("w", modifiers: .command)

                if state.activeTab.isPairedSplit {
                    Button("整组关闭当前分屏标签") { state.closeTab(state.activeTabID) }
                }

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

                Button("当前文档查找...") { state.openFindBar(showReplace: false) }
                    .keyboardShortcut("f", modifiers: .command)

                Button("跨文档全文搜索...") { state.activateFullTextSearch() }
                    .keyboardShortcut("f", modifiers: [.command, .shift])

                Button("查找与替换...") { state.openFindBar(showReplace: true) }
                    .keyboardShortcut("f", modifiers: [.command, .option])

                Button("查找下一个") { state.findNext() }
                    .keyboardShortcut("g", modifiers: .command)

                Button("查找上一个") { state.findPrevious() }
                    .keyboardShortcut("g", modifiers: [.command, .shift])

                Divider()

                Button("复制 AI 路径行号 (@path#L起-L止)") { state.copyAICitation(includeSnippet: false) }
                    .keyboardShortcut("c", modifiers: [.command, .shift])
                    .disabled(state.currentFileKind.isBinaryMedia)

                Button("复制 AI 引用（含选中原文）") { state.copyAICitation(includeSnippet: true) }
                    .keyboardShortcut("c", modifiers: [.command, .option, .shift])
                    .disabled(state.currentFileKind.isBinaryMedia)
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

            CommandMenu("视图") {
                Button(state.isPresenting ? "退出演示模式" : "演示模式") {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        state.togglePresentationMode()
                    }
                }
                .keyboardShortcut("p", modifiers: [.command, .option])

                Menu("演示控制") {
                    Button("幻灯片总览 (G)") { state.sendPresentationCommand(.toggleOverview) }
                        .disabled(!state.isPresenting)
                    Button("激光笔红点 (L)") { state.sendPresentationCommand(.toggleLaser) }
                        .disabled(!state.isPresenting)
                    Button("黑屏暂停 (B)") { state.sendPresentationCommand(.toggleBlackout) }
                        .disabled(!state.isPresenting)
                    Button("锁定演示控制栏") { state.sendPresentationCommand(.toggleHUDLock) }
                        .disabled(!state.isPresenting)
                }

                Divider()

                Button(state.isSidebarVisible ? "隐藏侧边栏" : "显示侧边栏") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        state.isSidebarVisible.toggle()
                    }
                }
                .keyboardShortcut("\\", modifiers: .command)

                Button("重置侧边栏宽度") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        state.resetSidebarWidth()
                    }
                }

                Button(state.isOutlinePinned ? "收起右侧大纲" : "固定右侧大纲") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        state.toggleOutlineTab()
                    }
                }
                .keyboardShortcut("o", modifiers: [.command, .option])

                Button(state.showLineNumbers ? "隐藏行号" : "显示行号") {
                    state.toggleLineNumbers()
                }
                .keyboardShortcut("l", modifiers: [.command, .option])

                Menu("外观主题") {
                    Toggle("跟随系统自动切换深浅", isOn: Binding(
                        get: { state.followSystemAppearance },
                        set: { state.setFollowSystemAppearance($0) }
                    ))
                    Divider()
                    Section("深色主题") {
                        ForEach(AppTheme.darkThemes) { item in
                            Button {
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    state.setTheme(item)
                                }
                            } label: {
                                if state.theme == item {
                                    Label("\(item.label) (\(item.subtitle))", systemImage: "checkmark")
                                } else {
                                    Label("\(item.label) (\(item.subtitle))", systemImage: item.iconName)
                                }
                            }
                        }
                    }
                    Section("浅色主题") {
                        ForEach(AppTheme.lightThemes) { item in
                            Button {
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    state.setTheme(item)
                                }
                            } label: {
                                if state.theme == item {
                                    Label("\(item.label) (\(item.subtitle))", systemImage: "checkmark")
                                } else {
                                    Label("\(item.label) (\(item.subtitle))", systemImage: item.iconName)
                                }
                            }
                        }
                    }
                }

                Button("循环切换外观主题") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        state.toggleTheme()
                    }
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])

                Divider()

                Button(
                    state.activeTab.isPairedSplit
                        ? "拆分为两个独立标签页"
                        : (state.activeTab.isSplitPickerPresented ? "取消分屏选择" : "应用内分屏对照展示…")
                ) {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        state.toggleSplitForActiveTab()
                    }
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])

                Button("镜像当前文档双屏对照") {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        state.mirrorCurrentPaneIntoSplit()
                    }
                }

                Button("切换左右 / 上下分屏方向") {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        state.toggleSplitOrientation()
                    }
                }
                .disabled(!state.activeTab.isSplit)

                Button("互换主副分屏位置") {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        state.swapSplitPanes()
                    }
                }
                .disabled(!state.activeTab.isPairedSplit)

                Button(state.activeTab.isLinkedScrollEnabled ? "关闭双屏同步滚动锁" : "开启双屏同步滚动锁") {
                    state.toggleLinkedScroll()
                }
                .disabled(!state.activeTab.isPairedSplit)

                Button("重置分屏比例 (50:50)") {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        state.resetSplitRatio()
                    }
                }
                .disabled(!state.activeTab.isSplit)

                Divider()

                Button("上一个标签页") { state.selectPreviousTab() }
                    .keyboardShortcut("[", modifiers: [.command, .shift])

                Button("下一个标签页") { state.selectNextTab() }
                    .keyboardShortcut("]", modifiers: [.command, .shift])

                Divider()

                Button("仅编辑模式") { state.setUserViewMode(.editorOnly) }
                    .keyboardShortcut("1", modifiers: .command)

                Button("双栏预览模式") { state.setUserViewMode(.split) }
                    .keyboardShortcut("2", modifiers: .command)

                Button("纯预览模式") { state.setUserViewMode(.previewOnly) }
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

                Divider()

                Button(state.isMainWindowFullscreen ? "退出全屏" : "进入全屏") {
                    state.toggleNativeFullscreen()
                }
                .keyboardShortcut("f", modifiers: [.command, .control])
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

    private func processLaunchCLIArguments() {
        let args = Array(CommandLine.arguments.dropFirst())
        guard !args.isEmpty else { return }
        var skipNext = false
        for arg in args {
            if skipNext {
                skipNext = false
                continue
            }
            if arg == "-NSDocumentRevisionsDebugMode" || arg == "-AppleLanguages" {
                skipNext = true
                continue
            }
            if arg.hasPrefix("-") { continue }
            if arg.lowercased().hasPrefix("kview://"), let schemeURL = URL(string: arg) {
                state.handleOpen(url: schemeURL)
                continue
            }
            let expanded = (arg as NSString).expandingTildeInPath
            let url: URL
            if expanded.hasPrefix("/") {
                url = URL(fileURLWithPath: expanded)
            } else {
                let cwd = FileManager.default.currentDirectoryPath
                url = URL(fileURLWithPath: expanded, relativeTo: URL(fileURLWithPath: cwd)).standardizedFileURL
            }
            state.handleOpen(url: url)
        }
    }

    private func installKViewCLITool() {
        let scriptContent: String
        if let bundledURL = Bundle.main.url(forResource: "kview", withExtension: nil),
           let bundled = try? String(contentsOf: bundledURL, encoding: .utf8) {
            scriptContent = bundled
        } else {
            scriptContent = Self.fallbackCLIScript
        }

        let fm = FileManager.default
        let primaryDir = "/usr/local/bin"
        let primaryTarget = "\(primaryDir)/kview"

        if fm.isWritableFile(atPath: primaryDir) || (fm.fileExists(atPath: primaryTarget) && fm.isWritableFile(atPath: primaryTarget)) {
            do {
                try? fm.removeItem(atPath: primaryTarget)
                try scriptContent.write(toFile: primaryTarget, atomically: true, encoding: .utf8)
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: primaryTarget)
                state.showToast("已安装终端命令：/usr/local/bin/kview")
                return
            } catch {
                // Fall through to ~/.local/bin
            }
        }

        let homeLocalBin = (NSHomeDirectory() as NSString).appendingPathComponent(".local/bin")
        let fallbackTarget = (homeLocalBin as NSString).appendingPathComponent("kview")
        do {
            try fm.createDirectory(atPath: homeLocalBin, withIntermediateDirectories: true)
            try? fm.removeItem(atPath: fallbackTarget)
            try scriptContent.write(toFile: fallbackTarget, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fallbackTarget)

            let alert = NSAlert()
            alert.messageText = "已安装 'kview' 命令行工具"
            alert.informativeText = """
            已写入：\(fallbackTarget)

            若终端提示找不到 kview，请确保 ~/.zshrc 中包含：
            export PATH="$HOME/.local/bin:$PATH"

            用法示例：
              kview .
              kview README.md
              kview Sources/Models.swift:42
            """
            alert.addButton(withTitle: "好")
            alert.runModal()
            state.showToast("已安装终端命令：~/.local/bin/kview")
        } catch {
            state.showToast("安装 kview 命令失败：\(error.localizedDescription)")
        }
    }

    private static let fallbackCLIScript = #"""
    #!/bin/bash
    set -euo pipefail
    APP_PATH="/Applications/KView.app"
    if [ ! -d "$APP_PATH" ]; then
        echo "未找到 /Applications/KView.app，请先将 KView 安装到应用程序目录。" >&2
        exit 1
    fi
    if [ "$#" -eq 0 ]; then
        open "$APP_PATH"
        exit 0
    fi
    for raw in "$@"; do
        python3 - "$raw" "$PWD" "$APP_PATH" << 'PY'
    import os, sys, subprocess, urllib.parse
    raw, cwd, app_path = sys.argv[1], sys.argv[2], sys.argv[3]
    anchor = ""
    line = ""
    path_part = raw
    if "#" in path_part and not os.path.exists(os.path.join(cwd, path_part)):
        path_part, anchor = path_part.split("#", 1)
    if ":" in path_part and not os.path.exists(os.path.join(cwd, path_part)):
        base, tail = path_part.rsplit(":", 1)
        if tail.isdigit():
            path_part, line = base, tail
    abs_path = os.path.abspath(os.path.expanduser(path_part) if path_part.startswith("~") else os.path.join(cwd, path_part))
    params = {"path": abs_path}
    if line:
        params["line"] = line
    if anchor:
        params["anchor"] = anchor
    url = "kview://open?" + urllib.parse.urlencode(params)
    subprocess.run(["open", url], check=False)
    PY
    done
    """#
}
