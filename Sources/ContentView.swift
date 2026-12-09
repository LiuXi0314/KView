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

private final class SidebarResizeState: ObservableObject {
    @Published var isHovered: Bool = false
    @Published var isDragging: Bool = false
    var dragStartWidth: Double? = nil
}

private struct SidebarResizeDivider: View {
    @Binding var width: Double
    let minWidth: Double
    let maxWidth: Double
    let hairlineColor: Color
    let accentColor: Color
    let onReset: () -> Void

    @StateObject private var resizeState = SidebarResizeState()

    var body: some View {
        ZStack {
            Rectangle()
                .fill((resizeState.isHovered || resizeState.isDragging) ? accentColor.opacity(0.65) : hairlineColor)
                .frame(width: (resizeState.isHovered || resizeState.isDragging) ? 2 : 1)
        }
        .frame(width: 7)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .padding(.horizontal, -3)
        .zIndex(5)
        .onHover { hovering in
            resizeState.isHovered = hovering
            if hovering {
                NSCursor.resizeLeftRight.push()
            } else {
                NSCursor.pop()
            }
        }
        .onTapGesture(count: 2) {
            withAnimation(.easeInOut(duration: 0.16)) {
                onReset()
            }
        }
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { value in
                    if resizeState.dragStartWidth == nil {
                        resizeState.dragStartWidth = width
                        resizeState.isDragging = true
                    }
                    let base = resizeState.dragStartWidth ?? width
                    let proposed = base + Double(value.translation.width)
                    width = min(max(proposed, minWidth), maxWidth)
                }
                .onEnded { _ in
                    resizeState.dragStartWidth = nil
                    resizeState.isDragging = false
                }
        )
        .help("拖拽调整侧边栏宽度，双击恢复默认宽度 (240px)")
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

                GeometryReader { geo in
                    let maxAllowed = max(
                        AppState.minSidebarWidth,
                        min(AppState.maxSidebarWidth, Double(geo.size.width) - 420)
                    )
                    let clampedSidebarWidth = min(max(state.sidebarWidth, AppState.minSidebarWidth), maxAllowed)

                    HStack(spacing: 0) {
                        if state.isSidebarVisible {
                            SidebarView(state: state, store: state.sidebarStore)
                                .frame(width: clampedSidebarWidth)
                                .frame(maxHeight: .infinity)

                            SidebarResizeDivider(
                                width: $state.sidebarWidth,
                                minWidth: AppState.minSidebarWidth,
                                maxWidth: maxAllowed,
                                hairlineColor: p.hairline,
                                accentColor: p.accent,
                                onReset: { state.resetSidebarWidth() }
                            )
                        }

                        workspaceArea
                            .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
                    }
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

            if state.isDropTargeted && !state.isSplitDropZoneTargeted {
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
                            Text("松开以在新标签页打开（拖至右侧边缘可组成分屏对照）")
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

                ToolbarIconButton(
                    systemName: "sidebar.left",
                    helpText: "显示/隐藏侧边栏 (⌘\\)",
                    isActive: state.isSidebarVisible,
                    palette: p
                ) {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        state.isSidebarVisible.toggle()
                    }
                }

                Rectangle()
                    .fill(p.hairline)
                    .frame(width: 1, height: 16)
                    .padding(.horizontal, 2)

                ScrollViewReader { tabProxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(state.tabs) { tab in
                                tabItemView(tab)
                                    .id(tab.id)
                            }

                            ToolbarIconButton(
                                systemName: "plus",
                                helpText: "新建空标签页 (⌘T)",
                                palette: p
                            ) {
                                state.newDocument()
                            }
                        }
                        .padding(.vertical, 6)
                    }
                    .onChange(of: state.activeTabID) { newID in
                        withAnimation(.easeInOut(duration: 0.16)) {
                            tabProxy.scrollTo(newID, anchor: .center)
                        }
                    }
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
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(p.textMuted)
                        .frame(width: 24, height: 28)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 24)
                .help("标签页列表与批量关闭")
                .accessibilityLabel(Text("标签页列表与批量关闭"))

                Spacer(minLength: 8)

                HStack(spacing: 4) {
                    ToolbarIconButton(
                        systemName: state.activeTab.isSplit ? "square.split.2x1.fill" : "square.split.2x1",
                        helpText: state.activeTab.isPairedSplit
                            ? "拆分为两个独立标签页 (⇧⌘D)"
                            : (state.activeTab.isSplitPickerPresented ? "取消分屏选择 (⇧⌘D)" : "应用内分屏对照展示 (⇧⌘D，或按住 ⌥ 点击文件/标签)"),
                        isActive: state.activeTab.isSplit,
                        palette: p
                    ) {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            state.toggleSplitForActiveTab()
                        }
                    }

                    if state.currentFileKind.supportsSplitPreview {
                        HStack(spacing: 2) {
                            ForEach(ViewMode.allCases) { mode in
                                let modeHelpText: String = {
                                    if mode == .previewOnly {
                                        if state.currentFileKind.isStructuredTree { return "节点树预览 (⌘3)" }
                                        if state.currentFileKind.isCode { return "只读配对预览 (⌘3)" }
                                    }
                                    return mode.rawValue
                                }()
                                Button {
                                    withAnimation(.easeInOut(duration: 0.14)) {
                                        state.setUserViewMode(mode)
                                    }
                                } label: {
                                    Image(systemName: mode.symbolName)
                                        .font(.system(size: 12, weight: state.viewMode == mode ? .medium : .regular))
                                        .foregroundStyle(state.viewMode == mode ? p.textPrimary : p.textMuted)
                                        .frame(width: 28, height: 24)
                                        .background(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .fill(state.viewMode == mode ? p.activeTabBg : Color.clear)
                                                .shadow(color: state.viewMode == mode && !state.theme.isDark ? Color.black.opacity(0.08) : Color.clear, radius: 1.5, y: 0.5)
                                        )
                                }
                                .buttonStyle(.plain)
                                .help(modeHelpText)
                                .accessibilityLabel(Text(modeHelpText))
                            }
                        }
                        .padding(2)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(p.surfaceHover)
                        )

                        if state.viewMode != .editorOnly {
                            Button {
                                state.isZoomPopoverPresented.toggle()
                            } label: {
                                Text(state.previewZoomLabel)
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .foregroundStyle((state.isZoomPopoverPresented || abs(state.previewZoom - 1.0) > 0.01) ? p.accent : p.textSecondary)
                                    .padding(.horizontal, 7)
                                    .frame(height: 26)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(state.isZoomPopoverPresented ? p.accentSoftBg : Color.clear)
                                    )
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("调整预览缩放 (⌘+ / ⌘- / ⌥⌘0，支持 ⌘+滚轮与双指捏合)")
                            .accessibilityLabel(Text("调整预览缩放"))
                            .popover(isPresented: $state.isZoomPopoverPresented, arrowEdge: .bottom) {
                                zoomControlPopover
                            }
                        }

                        if state.currentFileKind.isMarkdown {
                            ToolbarIconButton(
                                systemName: "arrow.left.and.right",
                                helpText: "调整预览行宽 (⌘[ / ⌘] / ⌘0)",
                                isActive: state.isWidthPopoverPresented,
                                palette: p
                            ) {
                                state.isWidthPopoverPresented.toggle()
                            }
                            .popover(isPresented: $state.isWidthPopoverPresented, arrowEdge: .bottom) {
                                widthControlPopover
                            }
                        }

                        Menu {
                            if state.currentFileKind.isMarkdown {
                                Button("复制为富文本（公众号 / 飞书白底排版）") {
                                    state.copyPreviewAsRichText(forceLightPublishTheme: true)
                                }
                                Button("复制为富文本（按当前主题配色）") {
                                    state.copyPreviewAsRichText(forceLightPublishTheme: false)
                                }
                                Divider()
                            }
                            if !state.currentFileKind.isBinaryMedia {
                                Button("复制 AI 路径行号 (⇧⌘C)") {
                                    state.copyAICitation(includeSnippet: false)
                                }
                                Button("复制 AI 引用（含选中原文）") {
                                    state.copyAICitation(includeSnippet: true)
                                }
                                Divider()
                            }
                            Button("导出为 PDF… (⇧⌘E)") { state.exportPreviewAsPDF() }
                            Button("导出为独立 HTML…") { state.exportPreviewAsHTML() }
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 13))
                                .foregroundStyle(p.textSecondary)
                                .frame(width: 28, height: 28)
                                .contentShape(Rectangle())
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .frame(width: 28)
                        .help("分享、复制富文本与导出 (PDF / HTML)")
                        .accessibilityLabel(Text("分享、复制富文本与导出"))

                        Rectangle()
                            .fill(p.hairline)
                            .frame(width: 1, height: 16)
                            .padding(.horizontal, 2)
                    }

                    if !state.currentFileKind.isBinaryMedia {
                        ToolbarIconButton(
                            systemName: "magnifyingglass",
                            helpText: "当前文档查找 (⌘F) · 全目录正文检索 (⇧⌘F)",
                            isActive: state.isFindBarVisible,
                            palette: p
                        ) {
                            state.openFindBar(showReplace: false)
                        }

                        if state.viewMode != .previewOnly {
                            ToolbarIconButton(
                                systemName: "wand.and.stars",
                                helpText: "格式化代码 / 文档 (⇧⌥F)",
                                palette: p
                            ) {
                                state.formatCurrentCode()
                            }
                        }
                    }

                    Menu {
                        ForEach(AppTheme.allCases) { item in
                            Button {
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    state.setTheme(item)
                                }
                            } label: {
                                if state.theme == item {
                                    Label(item.label, systemImage: "checkmark")
                                } else {
                                    Label(item.label, systemImage: item.iconName)
                                }
                            }
                        }
                    } label: {
                        Image(systemName: state.theme.iconName)
                            .font(.system(size: 13))
                            .foregroundStyle(p.textSecondary)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .frame(width: 28)
                    .help(state.theme.toggleHelp)
                    .accessibilityLabel(Text(state.theme.toggleHelp))

                    if state.isDirty && !state.currentFileKind.isImage {
                        ToolbarIconButton(
                            systemName: "square.and.arrow.down",
                            helpText: "保存更改 (⌘S)",
                            isActive: true,
                            palette: p
                        ) {
                            state.saveDocument()
                        }
                    }
                }
            }
            .padding(.trailing, 10)
        }
        .frame(height: 42)
        .background(p.headerBg)
    }

    private func tabItemView(_ tab: DocumentTab) -> some View {
        let isActive = (tab.id == state.activeTabID)
        let mergeCandidates = state.tabs.filter { $0.id != tab.id && !$0.isPairedSplit }

        return HStack(spacing: 5) {
            if tab.isSplit {
                // Coupled Split-Tab Capsule: [Primary ┃ Secondary]
                let priFocused = isActive && (tab.effectiveFocusedSlot == .primary)
                let secFocused = isActive && (tab.effectiveFocusedSlot == .secondary)

                HStack(spacing: 4) {
                    Image(systemName: tabIconName(for: tab.primary.fileKind))
                        .font(.system(size: 10))
                        .foregroundStyle(tabIconColor(for: tab.primary.fileKind, active: priFocused || isActive))

                    Text(tab.primary.displayName)
                        .font(.system(size: 12, weight: priFocused ? .semibold : (isActive ? .medium : .regular)))
                        .foregroundStyle(priFocused ? p.textPrimary : (isActive ? p.textSecondary : p.textMuted))
                        .lineLimit(1)
                        .frame(maxWidth: 120)

                    if tab.primary.isDirty && !tab.primary.fileKind.isImage {
                        Circle()
                            .fill(p.accent)
                            .frame(width: 4.5, height: 4.5)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    state.selectTab(tab.id)
                    state.focusSplitPane(.primary)
                }

                Rectangle()
                    .fill(isActive ? p.accent.opacity(0.45) : p.hairline)
                    .frame(width: 1, height: 13)
                    .padding(.horizontal, 2)

                HStack(spacing: 4) {
                    if let sec = tab.secondary {
                        Image(systemName: tabIconName(for: sec.fileKind))
                            .font(.system(size: 10))
                            .foregroundStyle(tabIconColor(for: sec.fileKind, active: secFocused || isActive))

                        Text(sec.displayName)
                            .font(.system(size: 12, weight: secFocused ? .semibold : (isActive ? .medium : .regular)))
                            .foregroundStyle(secFocused ? p.textPrimary : (isActive ? p.textSecondary : p.textMuted))
                            .lineLimit(1)
                            .frame(maxWidth: 120)

                        if sec.isDirty && !sec.fileKind.isImage {
                            Circle()
                                .fill(p.accent)
                                .frame(width: 4.5, height: 4.5)
                        }
                    } else {
                        Image(systemName: "plus.square.on.square")
                            .font(.system(size: 9.5))
                            .foregroundStyle(p.accent)
                        Text("选择对照…")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(p.accent)
                            .lineLimit(1)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    state.selectTab(tab.id)
                    if tab.secondary != nil {
                        state.focusSplitPane(.secondary)
                    }
                }
            } else {
                HStack(spacing: 5) {
                    Image(systemName: tabIconName(for: tab.primary.fileKind))
                        .font(.system(size: 10))
                        .foregroundStyle(tabIconColor(for: tab.primary.fileKind, active: isActive))

                    Text(tab.primary.displayName)
                        .font(.system(size: 12, weight: isActive ? .medium : .regular))
                        .foregroundStyle(isActive ? p.textPrimary : p.textMuted)
                        .lineLimit(1)

                    if tab.primary.isDirty && !tab.primary.fileKind.isImage {
                        Circle()
                            .fill(p.accent)
                            .frame(width: 5, height: 5)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    if NSEvent.modifierFlags.contains(.option) && tab.id != state.activeTabID {
                        state.mergeTabIntoSplit(tab.id)
                    } else {
                        state.selectTab(tab.id)
                    }
                }
            }

            Button {
                state.closeTab(tab.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(isActive ? p.textSecondary : p.textMuted.opacity(0.75))
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(tab.isPairedSplit ? "整组关闭此分屏标签（按 ⌘W 可仅关闭单侧分屏）" : "关闭标签页 (⌘W)")
            .accessibilityLabel(Text("关闭标签页"))
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .frame(height: 28)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isActive ? p.activeTabBg : Color.clear)
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(tab.isSplit && isActive ? p.accent.opacity(0.28) : Color.clear, lineWidth: 0.8)
                )
                .shadow(color: isActive && !state.theme.isDark ? Color.black.opacity(0.06) : Color.clear, radius: 2, y: 1)
        )
        .help(tab.isSplit ? "耦合分屏标签：\(tab.displayName)" : "\(tab.displayName)（按住 ⌥ 点击其他标签可合并分屏）")
        .contextMenu {
            if tab.isPairedSplit {
                Button("互换左右/上下分屏位置") {
                    state.selectTab(tab.id)
                    state.swapSplitPanes()
                }
                Button("切换为\(tab.splitOrientation.toggled.rawValue)") {
                    state.selectTab(tab.id)
                    state.toggleSplitOrientation()
                }
                Button(tab.isLinkedScrollEnabled ? "关闭双屏同步滚动锁" : "开启双屏同步滚动锁") {
                    state.selectTab(tab.id)
                    state.toggleLinkedScroll()
                }
                Button("拆分为两个独立标签页") {
                    state.unsplitTab(tab.id)
                }
                Divider()
                Button("仅关闭左/上窗格（\(tab.primary.displayName)）") {
                    state.closeSplitPane(slot: .primary, in: tab.id)
                }
                if let sec = tab.secondary {
                    Button("仅关闭右/下窗格（\(sec.displayName)）") {
                        state.closeSplitPane(slot: .secondary, in: tab.id)
                    }
                }
                Divider()
            } else {
                Button("开启右侧分屏对照… (⇧⌘D)") {
                    state.selectTab(tab.id)
                    if !state.activeTab.isSplit {
                        state.toggleSplitForActiveTab()
                    }
                }
                Button("镜像此文档双屏对照") {
                    state.mirrorCurrentPaneIntoSplit(in: tab.id)
                }
                if tab.id != state.activeTabID && !state.activeTab.isPairedSplit {
                    Button("并入当前激活标签右侧分屏") {
                        state.mergeTabIntoSplit(tab.id)
                    }
                }
                if !mergeCandidates.isEmpty {
                    Menu("与已打开标签合并分屏") {
                        ForEach(mergeCandidates) { other in
                            Button(other.primary.displayName) {
                                state.mergeTabIntoSplit(other.id, into: tab.id)
                            }
                        }
                    }
                }
                Divider()
            }

            Button(tab.isPairedSplit ? "整组关闭此分屏标签" : "关闭标签页") { state.closeTab(tab.id) }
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
        case .pdf: return "doc.text.fill"
        case .code: return "chevron.left.forwardslash.chevron.right"
        }
    }

    private func tabIconColor(for kind: FileKind, active: Bool) -> Color {
        if active { return p.accent }
        switch kind {
        case .markdown: return p.textMuted
        case .image: return p.imageIconTint.opacity(0.80)
        case .pdf: return Color(red: 0.92, green: 0.36, blue: 0.34).opacity(0.90)
        case .code: return p.codeIconTint.opacity(0.80)
        }
    }

    // MARK: - Workspace Area

    private var workspaceArea: some View {
        GeometryReader { areaGeo in
            ZStack(alignment: .topTrailing) {
                workspaceContent

                // Right-edge drop target zone for direct split-pane pairing
                HStack(spacing: 0) {
                    Spacer()
                    Color.clear
                        .frame(width: max(140, areaGeo.size.width * 0.28))
                        .onDrop(of: [.fileURL], isTargeted: $state.isSplitDropZoneTargeted) { providers in
                            handleSplitDropProviders(providers)
                        }
                }
                .allowsHitTesting(state.isDropTargeted || state.isSplitDropZoneTargeted)

                if state.isSplitDropZoneTargeted {
                    HStack(spacing: 0) {
                        Spacer()
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(p.accent, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                            .background(
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(p.accentSoftBg.opacity(state.theme.isDark ? 0.85 : 0.92))
                            )
                            .overlay(
                                VStack(spacing: 8) {
                                    Image(systemName: "square.split.2x1.fill")
                                        .font(.system(size: 28, weight: .light))
                                        .foregroundStyle(p.accent)
                                    Text("松开以在右侧分屏对照打开")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(p.textPrimary)
                                }
                            )
                            .frame(width: max(220, areaGeo.size.width * 0.46))
                            .padding(12)
                    }
                    .allowsHitTesting(false)
                    .zIndex(18)
                }

                if state.isFindBarVisible && !state.currentFileKind.isBinaryMedia {
                    FindReplaceBarView(state: state)
                        .padding(.top, state.activeTab.isSplit ? 38 : 10)
                        .padding(.trailing, 14)
                        .zIndex(12)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .overlay(alignment: .trailing) {
                FloatingOutlineView(state: state)
                    .padding(.vertical, 48)
            }
        }
    }

    @ViewBuilder
    private var workspaceContent: some View {
        if state.activeTab.isSplit {
            SplitWorkspaceView(state: state)
        } else {
            PaneWorkspaceBodyView(state: state, slot: .primary)
        }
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

    private var statusBar: some View {
        HStack(spacing: 10) {
            Text(state.currentFileURL?.path ?? "未保存草稿")
                .font(.system(size: 10.5))
                .foregroundStyle(p.textMuted)
                .lineLimit(1)
                .truncationMode(.middle)
                .layoutPriority(0)

            if let diffHint = state.externalDiffHint, diffHint.paneID == state.activeTab.focusedPane.id {
                Button {
                    state.jumpToExternalDiff()
                } label: {
                    HStack(spacing: 3) {
                        Text(diffHint.isAboveViewport ? "↑" : "↓")
                            .font(.system(size: 10.5, weight: .bold))
                        Text("跳到最新修改 (第\(diffHint.line)行)")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(p.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(p.accentSoftBg))
                    .overlay(Capsule().strokeBorder(p.accent.opacity(0.35), lineWidth: 0.75))
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(2)
                .help("外部文件已更新 \(diffHint.changedCount) 处，点击平滑定位到修改位置")
            }

            if let toast = state.statusMessage {
                Text(toast)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(p.accent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(p.accentSoftBg))
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(2)
                    .transition(.opacity)
            }

            Spacer(minLength: 8)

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

            if !state.currentFileKind.isBinaryMedia {
                Text("\(state.lineCount) 行")
                Text("\(state.wordCount) 字")
            }
        }
        .font(.system(size: 11, design: .monospaced))
        .foregroundStyle(p.textMuted)
        .padding(.horizontal, 12)
        .frame(height: 24)
        .background(p.statusBarBg)
    }

    private func handleDropProviders(_ providers: [NSItemProvider]) -> Bool {
        let matching = providers.filter { $0.canLoadObject(ofClass: URL.self) }
        guard !matching.isEmpty else { return false }
        let optionHeld = NSEvent.modifierFlags.contains(.option)
        for provider in matching {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url = url {
                    DispatchQueue.main.async {
                        if optionHeld {
                            state.openInSplit(url: url)
                        } else {
                            state.handleOpen(url: url)
                        }
                    }
                }
            }
        }
        return true
    }

    private func handleSplitDropProviders(_ providers: [NSItemProvider]) -> Bool {
        let matching = providers.filter { $0.canLoadObject(ofClass: URL.self) }
        guard !matching.isEmpty else { return false }
        if let first = matching.first {
            _ = first.loadObject(ofClass: URL.self) { url, _ in
                if let url = url {
                    DispatchQueue.main.async {
                        state.openInSplit(url: url, targetSlot: .secondary)
                    }
                }
            }
        }
        return true
    }
}
