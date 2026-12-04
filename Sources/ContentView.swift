import AppKit
import SwiftUI
import UniformTypeIdentifiers

private struct WindowDragHandle: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        DraggableView()
    }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DraggableView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
    }
}

struct ContentView: View {
    @ObservedObject var state: AppState

    private var p: ThemePalette { state.theme.palette }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                unifiedHeaderBar

                Rectangle()
                    .fill(p.hairline)
                    .frame(height: 1)

                HSplitView {
                    if state.isSidebarVisible {
                        SidebarView(state: state)
                            .frame(minWidth: 180, idealWidth: 280, maxWidth: 640)
                    }

                    workspaceArea
                        .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
                }

                Rectangle()
                    .fill(p.hairline)
                    .frame(height: 1)

                statusBar
            }
            .background(p.editorBg)

            if state.isQuickOpenVisible {
                QuickOpenView(state: state)
                    .zIndex(20)
            }

            if state.isDropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(p.accent, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(state.theme.isDark ? Color.black.opacity(0.55) : Color.white.opacity(0.82))
                    )
                    .overlay(
                        VStack(spacing: 8) {
                            Image(systemName: "arrow.down.doc")
                                .font(.system(size: 30, weight: .light))
                                .foregroundStyle(p.accent)
                            Text("松开以在新标签页打开文件或文件夹")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(p.textPrimary)
                        }
                    )
                    .padding(14)
                    .allowsHitTesting(false)
            }
        }
        .preferredColorScheme(state.theme.colorScheme)
        .onDrop(of: [.fileURL], isTargeted: $state.isDropTargeted) { providers in
            handleDropProviders(providers)
        }
    }

    // MARK: - Single Unified Minimalist Top Bar

    private var unifiedHeaderBar: some View {
        ZStack {
            WindowDragHandle()

            HStack(spacing: 6) {
                Spacer().frame(width: 72)

                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        state.isSidebarVisible.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 12.5))
                        .foregroundStyle(state.isSidebarVisible ? p.textPrimary : p.textMuted)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("显示/隐藏目录 (⌘\\)")

                Rectangle()
                    .fill(p.hairline)
                    .frame(width: 1, height: 14)
                    .padding(.horizontal, 2)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 3) {
                        ForEach(state.tabs) { tab in
                            tabItemView(tab)
                        }

                        Button {
                            state.newDocument()
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(p.textMuted)
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("新建空标签页 (⌘T)")
                    }
                    .padding(.vertical, 6)
                }

                Menu {
                    Section("已打开的标签页 (\(state.tabs.count))") {
                        ForEach(state.tabs) { tab in
                            Button {
                                state.selectTab(tab.id)
                            } label: {
                                if tab.id == state.activeTabID {
                                    Label(tab.displayName, systemImage: "checkmark")
                                } else {
                                    Text(tab.displayName)
                                }
                            }
                        }
                    }

                    Divider()

                    Button("新建空标签页") { state.newDocument() }
                    Button("关闭当前标签页") { state.closeActiveTab() }
                    Button("关闭左侧标签页") { state.closeTabsToLeft(of: state.activeTabID) }
                        .disabled(!state.canCloseLeft(of: state.activeTabID))
                    Button("关闭右侧标签页") { state.closeTabsToRight(of: state.activeTabID) }
                        .disabled(!state.canCloseRight(of: state.activeTabID))
                    Button("关闭其他标签页") { state.closeOtherTabs(keeping: state.activeTabID) }
                        .disabled(state.tabs.count <= 1)
                    Divider()
                    Button("关闭全部标签页") { state.closeAllTabs() }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(p.textMuted)
                        .frame(width: 22, height: 24)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 22)
                .help("标签页列表与批量关闭")

                Spacer(minLength: 8)

                HStack(spacing: 4) {
                    if state.currentFileKind.supportsSplitPreview {
                        HStack(spacing: 1) {
                            ForEach(ViewMode.allCases) { mode in
                                Button {
                                    withAnimation(.easeInOut(duration: 0.14)) {
                                        state.viewMode = mode
                                    }
                                } label: {
                                    Image(systemName: mode.symbolName)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(state.viewMode == mode ? p.textPrimary : p.textMuted)
                                        .frame(width: 26, height: 22)
                                        .background(
                                            RoundedRectangle(cornerRadius: 5)
                                                .fill(state.viewMode == mode ? p.activeTabBg : Color.clear)
                                        )
                                }
                                .buttonStyle(.plain)
                                .help(state.currentFileKind.isStructuredTree && mode == .previewOnly ? "节点树" : mode.rawValue)
                            }
                        }
                        .padding(2)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(p.surfaceHover)
                        )

                        if state.viewMode != .editorOnly {
                            Button {
                                state.isZoomPopoverPresented.toggle()
                            } label: {
                                Text(state.previewZoomLabel)
                                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle((state.isZoomPopoverPresented || abs(state.previewZoom - 1.0) > 0.01) ? p.accent : p.textSecondary)
                                    .padding(.horizontal, 6)
                                    .frame(height: 22)
                                    .background(
                                        RoundedRectangle(cornerRadius: 5)
                                            .fill(state.isZoomPopoverPresented ? p.accentSoftBg : Color.clear)
                                    )
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("调整预览缩放 (⌘+ / ⌘- / ⌥⌘0，支持 ⌘+滚轮与双指捏合)")
                            .popover(isPresented: $state.isZoomPopoverPresented, arrowEdge: .bottom) {
                                zoomControlPopover
                            }
                        }

                        if state.currentFileKind.isMarkdown {
                            Button {
                                state.isWidthPopoverPresented.toggle()
                            } label: {
                                Image(systemName: "arrow.left.and.right")
                                    .font(.system(size: 11))
                                    .foregroundStyle(state.isWidthPopoverPresented ? p.accent : p.textSecondary)
                                    .frame(width: 24, height: 24)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("调整预览行宽 (⌘[ / ⌘] / ⌘0)")
                            .popover(isPresented: $state.isWidthPopoverPresented, arrowEdge: .bottom) {
                                widthControlPopover
                            }
                        }

                        Menu {
                            Button("导出为 PDF… (⇧⌘E)") { state.exportPreviewAsPDF() }
                            Button("导出为独立 HTML…") { state.exportPreviewAsHTML() }
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 11.5))
                                .foregroundStyle(p.textSecondary)
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .frame(width: 24)
                        .help("导出文档 (PDF / HTML)")
                    }

                    if !state.currentFileKind.isImage {
                        Button {
                            state.openFindBar(showReplace: false)
                        } label: {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 11.5))
                                .foregroundStyle(state.isFindBarVisible ? p.accent : p.textSecondary)
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("查找与替换 (⌘F / ⌥⌘F)")

                        Button {
                            state.formatCurrentCode()
                        } label: {
                            Image(systemName: "wand.and.stars")
                                .font(.system(size: 11.5))
                                .foregroundStyle(p.textSecondary)
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("格式化代码 / 文档 (⇧⌥F)")
                    }

                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            state.toggleTheme()
                        }
                    } label: {
                        Image(systemName: state.theme.toggleIcon)
                            .font(.system(size: 11.5))
                            .foregroundStyle(p.textSecondary)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(state.theme.toggleHelp)

                    if state.isDirty && !state.currentFileKind.isImage {
                        Button {
                            state.saveDocument()
                        } label: {
                            Image(systemName: "square.and.arrow.down")
                                .font(.system(size: 11.5))
                                .foregroundStyle(p.accent)
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("保存更改 (⌘S)")
                    }
                }
            }
            .padding(.trailing, 10)
        }
        .frame(height: 38)
        .background(p.headerBg)
    }

    private func tabItemView(_ tab: DocumentTab) -> some View {
        let isActive = (tab.id == state.activeTabID)
        return HStack(spacing: 5) {
            Image(systemName: tabIconName(for: tab.fileKind))
                .font(.system(size: 10))
                .foregroundStyle(tabIconColor(for: tab.fileKind, active: isActive))

            Text(tab.displayName)
                .font(.system(size: 11.5, weight: isActive ? .medium : .regular))
                .foregroundStyle(isActive ? p.textPrimary : p.textMuted)
                .lineLimit(1)

            if tab.isDirty && !tab.fileKind.isImage {
                Circle()
                    .fill(p.accent)
                    .frame(width: 5, height: 5)
            }

            Button {
                state.closeTab(tab.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(isActive ? p.textSecondary : p.textMuted.opacity(0.75))
                    .frame(width: 14, height: 14)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("关闭标签页 (⌘W)")
        }
        .padding(.leading, 9)
        .padding(.trailing, 5)
        .frame(height: 26)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isActive ? p.activeTabBg : Color.clear)
                .shadow(color: isActive && !state.theme.isDark ? Color.black.opacity(0.06) : Color.clear, radius: 2, y: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            state.selectTab(tab.id)
        }
        .contextMenu {
            Button("关闭标签页") { state.closeTab(tab.id) }
            Button("关闭其他标签页") { state.closeOtherTabs(keeping: tab.id) }
                .disabled(state.tabs.count <= 1)
            Button("关闭左侧标签页") { state.closeTabsToLeft(of: tab.id) }
                .disabled(!state.canCloseLeft(of: tab.id))
            Button("关闭右侧标签页") { state.closeTabsToRight(of: tab.id) }
                .disabled(!state.canCloseRight(of: tab.id))
            Divider()
            Button("关闭全部标签页") { state.closeAllTabs() }
            if let url = tab.fileURL {
                Divider()
                Button("在访达中显示") { state.revealInFinder(url) }
                Button("复制文件路径") { state.copyFilePath(url) }
            }
        }
    }

    private func tabIconName(for kind: FileKind) -> String {
        switch kind {
        case .markdown: return "doc.richtext"
        case .image: return "photo"
        case .code: return "chevron.left.forwardslash.chevron.right"
        }
    }

    private func tabIconColor(for kind: FileKind, active: Bool) -> Color {
        if active { return p.accent }
        switch kind {
        case .markdown: return p.textMuted
        case .image: return p.imageIconTint.opacity(0.80)
        case .code: return p.codeIconTint.opacity(0.80)
        }
    }

    // MARK: - Workspace Area

    private var workspaceArea: some View {
        ZStack(alignment: .topTrailing) {
            workspaceContent

            if state.isFindBarVisible && !state.currentFileKind.isImage {
                FindReplaceBarView(state: state)
                    .padding(.top, 10)
                    .padding(.trailing, 14)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    @ViewBuilder
    private var workspaceContent: some View {
        if state.currentFileKind.isImage, let url = state.currentFileURL {
            ImagePreviewView(url: url, state: state)
        } else if state.currentFileKind.isCode && !state.currentFileKind.isStructuredTree {
            editorPane
        } else {
            switch state.viewMode {
            case .editorOnly:
                editorPane
            case .previewOnly:
                previewPane
            case .split:
                HSplitView {
                    editorPane
                        .frame(minWidth: 260, maxWidth: .infinity, maxHeight: .infinity)
                    previewPane
                        .frame(minWidth: 260, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    private var editorPane: some View {
        DarkTextEditor(
            text: Binding(
                get: { state.text },
                set: { state.updateText($0) }
            ),
            tabID: state.activeTabID,
            fileKind: state.currentFileKind,
            theme: state.theme,
            formatAction: state.pendingFormatAction,
            formatRequestID: state.formatRequestID,
            findMatchRanges: state.isFindBarVisible ? state.findMatchRanges : [],
            findActiveRange: state.activeFindRange,
            findJumpRequestID: state.findJumpRequestID,
            outlineJumpRange: state.outlineJumpTargetRange,
            outlineJumpRequestID: state.outlineJumpRequestID,
            onScroll: { fraction in
                state.scrollFraction = fraction
            },
            onFileDrop: { urls in
                for url in urls {
                    state.handleOpen(url: url)
                }
            },
            onFormat: {
                state.formatCurrentCode()
            },
            onFormatSortedJSON: {
                state.formatCurrentCode(sortKeysOverride: true)
            }
        )
    }

    private var widthControlPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("预览行宽")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(p.textPrimary)
                Spacer()
                Text(state.previewWidthLabel)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(p.accent)
            }

            Toggle("充满剩余空间", isOn: Binding(
                get: { state.isFullPreviewWidth },
                set: { state.setFullPreviewWidth($0) }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)
            .font(.system(size: 12))

            VStack(spacing: 4) {
                Slider(
                    value: Binding(
                        get: { state.previewMaxWidth },
                        set: { state.setPreviewWidth($0) }
                    ),
                    in: 600...2000,
                    step: 20
                )
                .tint(p.accent)

                HStack {
                    Text("600px")
                    Spacer()
                    Text("2000px")
                }
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(p.textMuted)
            }
            .opacity(state.isFullPreviewWidth ? 0.45 : 1.0)

            HStack(spacing: 6) {
                presetWidthButton(label: "窄", px: 760)
                presetWidthButton(label: "标准", px: 960)
                presetWidthButton(label: "宽", px: 1280)
                Button {
                    state.setFullPreviewWidth(true)
                } label: {
                    Text("满宽")
                        .font(.system(size: 11, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(state.isFullPreviewWidth ? p.accentSoftBg : p.surfaceHover)
                        )
                        .foregroundStyle(state.isFullPreviewWidth ? p.accent : p.textSecondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(width: 248)
        .preferredColorScheme(state.theme.colorScheme)
    }

    private func presetWidthButton(label: String, px: Double) -> some View {
        let active = !state.isFullPreviewWidth && abs(state.previewMaxWidth - px) < 1
        return Button {
            state.setPreviewWidth(px)
        } label: {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(active ? p.accentSoftBg : p.surfaceHover)
                )
                .foregroundStyle(active ? p.accent : p.textSecondary)
        }
        .buttonStyle(.plain)
    }

    private var zoomControlPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("预览缩放")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(p.textPrimary)
                Spacer()
                Text(state.previewZoomLabel)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(p.accent)
            }

            HStack(spacing: 8) {
                Button {
                    state.zoomOutPreview()
                } label: {
                    Image(systemName: "minus.magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundStyle(p.textSecondary)
                }
                .buttonStyle(.plain)

                Slider(
                    value: Binding(
                        get: { state.previewZoom },
                        set: { state.setPreviewZoom($0) }
                    ),
                    in: 0.5...3.0,
                    step: 0.05
                )
                .tint(p.accent)

                Button {
                    state.zoomInPreview()
                } label: {
                    Image(systemName: "plus.magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundStyle(p.textSecondary)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 6) {
                presetZoomButton(label: "75%", zoom: 0.75)
                presetZoomButton(label: "100%", zoom: 1.0)
                presetZoomButton(label: "125%", zoom: 1.25)
                presetZoomButton(label: "150%", zoom: 1.5)
            }

            Text("支持 ⌘+ / ⌘-、⌘+滚轮或触控板双指捏合")
                .font(.system(size: 10.5))
                .foregroundStyle(p.textMuted)
        }
        .padding(14)
        .frame(width: 248)
        .preferredColorScheme(state.theme.colorScheme)
    }

    private func presetZoomButton(label: String, zoom: Double) -> some View {
        let active = abs(state.previewZoom - zoom) < 0.02
        return Button {
            state.setPreviewZoom(zoom, showFeedback: true)
        } label: {
            Text(label)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(active ? p.accentSoftBg : p.surfaceHover)
                )
                .foregroundStyle(active ? p.accent : p.textSecondary)
        }
        .buttonStyle(.plain)
    }

    private var previewPane: some View {
        MarkdownPreviewView(
            tabID: state.activeTabID,
            markdown: state.text,
            fileKind: state.currentFileKind,
            theme: state.theme,
            documentBaseURL: state.currentFileURL?.deletingLastPathComponent(),
            scrollFraction: state.scrollFraction,
            maxWidth: state.effectivePreviewMaxWidth,
            previewZoom: state.previewZoom,
            findQuery: state.isFindBarVisible ? state.findQuery : "",
            findCurrentIndex: state.findCurrentIndex,
            findCaseSensitive: state.findCaseSensitive,
            findJumpRequestID: state.findJumpRequestID,
            outlineJumpHeadingIndex: state.outlineJumpHeadingIndex,
            outlineJumpRequestID: state.outlineJumpRequestID,
            exportPDFRequestID: state.exportPDFRequestID,
            exportHTMLRequestID: state.exportHTMLRequestID,
            documentTitle: state.displayFileName,
            onZoomStep: { delta in
                state.stepPreviewZoom(by: delta)
            },
            onToast: { msg in
                state.showToast(msg)
            }
        )
    }

    private var statusBar: some View {
        HStack(spacing: 12) {
            Text(state.currentFileURL?.path ?? "未保存草稿")
                .font(.system(size: 10.5))
                .foregroundStyle(p.textMuted)
                .lineLimit(1)
                .truncationMode(.middle)

            if let toast = state.statusMessage {
                Text("· \(toast)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(p.accent)
                    .transition(.opacity)
            }

            Spacer()

            Text(state.currentFileKind.displayLabel)
                .foregroundStyle(p.accent.opacity(0.90))

            if state.currentFileKind.supportsSplitPreview && state.viewMode != .editorOnly {
                Button {
                    state.isZoomPopoverPresented.toggle()
                } label: {
                    Text("缩放 \(state.previewZoomLabel)")
                        .foregroundStyle(abs(state.previewZoom - 1.0) > 0.01 ? p.accent : p.textSecondary)
                }
                .buttonStyle(.plain)
                .help("点击调整预览缩放 (⌘+ / ⌘- / ⌥⌘0)")
            }

            if state.currentFileKind.isMarkdown {
                Button {
                    state.isWidthPopoverPresented.toggle()
                } label: {
                    Text("宽 \(state.previewWidthLabel)")
                        .foregroundStyle(p.textSecondary)
                }
                .buttonStyle(.plain)
                .help("点击调整预览行宽")
            }

            if !state.currentFileKind.isImage {
                Text("\(state.lineCount) 行")
                Text("\(state.wordCount) 字")
            }
        }
        .font(.system(size: 10.5, design: .monospaced))
        .foregroundStyle(p.textMuted)
        .padding(.horizontal, 12)
        .frame(height: 22)
        .background(p.statusBarBg)
    }

    private func handleDropProviders(_ providers: [NSItemProvider]) -> Bool {
        let matching = providers.filter { $0.canLoadObject(ofClass: URL.self) }
        guard !matching.isEmpty else { return false }
        for provider in matching {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url = url {
                    DispatchQueue.main.async {
                        state.handleOpen(url: url)
                    }
                }
            }
        }
        return true
    }
}
