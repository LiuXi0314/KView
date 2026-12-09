import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Single Pane Content Renderer (Shared by Single-Tab & Split-Tab)

struct PaneWorkspaceBodyView: View {
    @ObservedObject var state: AppState
    let slot: SplitPaneSlot

    private var pane: PaneDocument { state.pane(for: slot) }
    private var isFocused: Bool { state.activeTab.effectiveFocusedSlot == slot }

    var body: some View {
        Group {
            if pane.fileKind.isPDF, let url = pane.fileURL {
                PDFPreviewView(tabID: pane.id, url: url, state: state, slot: slot)
            } else if pane.fileKind.isImage, let url = pane.fileURL {
                ImagePreviewView(url: url, state: state, slot: slot)
            } else {
                switch pane.viewMode {
                case .editorOnly:
                    editorView
                case .previewOnly:
                    previewView
                case .split:
                    HSplitView {
                        editorView
                            .frame(minWidth: 220, maxWidth: .infinity, maxHeight: .infinity)
                        previewView
                            .frame(minWidth: 220, maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
    }

    private var editorView: some View {
        let pDoc = pane
        let focused = isFocused
        let linkedSync: Double? = (state.activeTab.isLinkedScrollEnabled && !focused) ? pDoc.scrollFraction : nil

        return DarkTextEditor(
            text: Binding(
                get: { state.pane(for: slot).text },
                set: { state.updateText($0, in: slot) }
            ),
            textVersion: pDoc.textVersion,
            tabID: pDoc.id,
            fileKind: pDoc.fileKind,
            theme: state.theme,
            formatAction: focused ? state.pendingFormatAction : nil,
            formatRequestID: state.formatRequestID,
            findMatchRanges: (focused && state.isFindBarVisible) ? state.findMatchRanges : [],
            findActiveRange: focused ? state.activeFindRange : nil,
            findJumpRequestID: state.findJumpRequestID,
            outlineJumpRange: focused ? state.outlineJumpTargetRange : nil,
            outlineJumpRequestID: state.outlineJumpRequestID,
            showLineNumbers: state.showLineNumbers,
            syncScrollFraction: linkedSync,
            onToggleLineNumbers: {
                state.focusSplitPane(slot)
                state.toggleLineNumbers()
            },
            onScroll: { fraction in
                state.updatePaneScroll(slot: slot, fraction: fraction)
            },
            onFocus: {
                state.focusSplitPane(slot)
            },
            onVisibleCharOffset: { offset in
                if state.activeTab.effectiveFocusedSlot == slot {
                    state.updateActiveHeadingFromEditor(charOffset: offset)
                }
            },
            onFileDrop: { urls in
                for url in urls {
                    if NSEvent.modifierFlags.contains(.option) {
                        state.openInSplit(url: url, targetSlot: slot)
                    } else {
                        state.handleOpen(url: url)
                    }
                }
            },
            onFormat: {
                state.focusSplitPane(slot)
                state.formatCurrentCode()
            },
            onFormatSortedJSON: {
                state.focusSplitPane(slot)
                state.formatCurrentCode(sortKeysOverride: true)
            }
        )
    }

    private var previewView: some View {
        let pDoc = pane
        let focused = isFocused

        return MarkdownPreviewView(
            tabID: pDoc.id,
            markdown: pDoc.text,
            externalReloadVersion: pDoc.externalReloadVersion,
            fileKind: pDoc.fileKind,
            theme: state.theme,
            documentBaseURL: pDoc.fileURL?.deletingLastPathComponent(),
            scrollFraction: pDoc.scrollFraction,
            maxWidth: state.effectivePreviewMaxWidth,
            previewZoom: state.previewZoom,
            findQuery: (focused && state.isFindBarVisible) ? state.findQuery : "",
            findCurrentIndex: focused ? state.findCurrentIndex : 0,
            findCaseSensitive: state.findCaseSensitive,
            findJumpRequestID: state.findJumpRequestID,
            outlineJumpHeadingIndex: state.outlineJumpHeadingIndex,
            outlineJumpRequestID: focused ? state.outlineJumpRequestID : UUID(uuidString: "00000000-0000-0000-0000-000000000000")!,
            previewJumpLine: focused ? state.previewJumpLine : nil,
            previewJumpAnchor: focused ? state.previewJumpAnchor : nil,
            previewJumpHighlightTerm: focused ? state.previewJumpHighlightTerm : nil,
            previewJumpRequestID: focused ? state.previewJumpRequestID : UUID(uuidString: "00000000-0000-0000-0000-000000000000")!,
            exportPDFRequestID: focused ? state.exportPDFRequestID : nil,
            exportHTMLRequestID: focused ? state.exportHTMLRequestID : nil,
            copyRichTextRequest: focused ? state.copyRichTextRequest : nil,
            copyAICitationRequest: focused ? state.copyAICitationRequest : nil,
            documentTitle: pDoc.displayName,
            onZoomStep: { delta in
                state.focusSplitPane(slot)
                state.stepPreviewZoom(by: delta)
            },
            onToast: { msg in
                state.showToast(msg)
            },
            onConsumeExport: {
                if state.activeTab.effectiveFocusedSlot == slot {
                    state.exportPDFRequestID = nil
                    state.exportHTMLRequestID = nil
                }
            },
            onConsumeRichCopy: {
                if state.activeTab.effectiveFocusedSlot == slot {
                    state.copyRichTextRequest = nil
                }
            },
            onConsumeAICitation: {
                if state.activeTab.effectiveFocusedSlot == slot {
                    state.copyAICitationRequest = nil
                }
            },
            onActiveHeadingChange: { idx in
                if state.activeTab.effectiveFocusedSlot == slot {
                    state.updateActiveHeadingFromPreview(index: idx)
                }
            },
            onOpenRelativeLink: { href, inSplit in
                state.focusSplitPane(slot)
                state.openRelativeLink(href, inSplit: inSplit)
            },
            onReceiveAICitationSelection: { startLine, endLine, snippet, includeSnippet in
                state.focusSplitPane(slot)
                let payload = state.formatAICitationPayload(
                    startLine: startLine,
                    endLine: endLine,
                    snippet: snippet,
                    includeSnippet: includeSnippet
                )
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(payload, forType: .string)
                let head = payload.components(separatedBy: .newlines).first ?? payload
                state.showToast("已复制 AI 引用：\(head)")
            },
            onExternalDiffHint: { line, isAbove, changedCount in
                guard state.activeTab.effectiveFocusedSlot == slot else { return }
                if let line = line, changedCount > 0 {
                    state.externalDiffHint = ExternalDiffHint(
                        tabID: state.activeTabID,
                        paneID: pDoc.id,
                        line: line,
                        isAboveViewport: isAbove,
                        changedCount: changedCount
                    )
                } else if state.externalDiffHint?.paneID == pDoc.id {
                    state.externalDiffHint = nil
                }
            },
            onUserScroll: { fraction in
                state.updatePaneScroll(slot: slot, fraction: fraction)
            },
            onFocus: {
                state.focusSplitPane(slot)
            }
        )
    }
}

// MARK: - Coupled Split-Tab Workspace Container

private final class SplitDividerDragState: ObservableObject {
    @Published var isHovered: Bool = false
    @Published var isDragging: Bool = false
    var startRatio: Double? = nil
}

private struct SplitResizeDivider: View {
    let orientation: SplitOrientation
    let totalSpan: CGFloat
    let currentRatio: Double
    let hairlineColor: Color
    let accentColor: Color
    let onChangeRatio: (Double) -> Void
    let onReset: () -> Void

    @StateObject private var dragState = SplitDividerDragState()

    var body: some View {
        let active = dragState.isHovered || dragState.isDragging
        ZStack {
            Rectangle()
                .fill(active ? accentColor.opacity(0.75) : hairlineColor)
                .frame(
                    width: orientation == .horizontal ? (active ? 2 : 1) : nil,
                    height: orientation == .vertical ? (active ? 2 : 1) : nil
                )
        }
        .frame(
            width: orientation == .horizontal ? 7 : nil,
            height: orientation == .vertical ? 7 : nil
        )
        .frame(
            maxWidth: orientation == .vertical ? .infinity : nil,
            maxHeight: orientation == .horizontal ? .infinity : nil
        )
        .contentShape(Rectangle())
        .padding(.horizontal, orientation == .horizontal ? -3 : 0)
        .padding(.vertical, orientation == .vertical ? -3 : 0)
        .zIndex(8)
        .onHover { hovering in
            dragState.isHovered = hovering
            if hovering {
                if orientation == .horizontal {
                    NSCursor.resizeLeftRight.push()
                } else {
                    NSCursor.resizeUpDown.push()
                }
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
                .onChanged { val in
                    if dragState.startRatio == nil {
                        dragState.startRatio = currentRatio
                        dragState.isDragging = true
                    }
                    let base = dragState.startRatio ?? currentRatio
                    let delta = orientation == .horizontal ? val.translation.width : val.translation.height
                    let safeSpan = max(totalSpan, 300)
                    onChangeRatio(base + Double(delta / safeSpan))
                }
                .onEnded { _ in
                    dragState.startRatio = nil
                    dragState.isDragging = false
                }
        )
        .help("拖拽调节分屏比例，双击恢复 50:50 等分")
    }
}

struct SplitWorkspaceView: View {
    @ObservedObject var state: AppState

    private var p: ThemePalette { state.theme.palette }
    private var tab: DocumentTab { state.activeTab }

    var body: some View {
        GeometryReader { geo in
            let isHorizontal = (tab.splitOrientation == .horizontal)
            let totalSpan = isHorizontal ? geo.size.width : geo.size.height
            let clampedRatio = min(max(tab.splitRatio, 0.22), 0.78)
            let firstSpan = max(180, floor(totalSpan * CGFloat(clampedRatio)))
            let secondSpan = max(180, totalSpan - firstSpan - 1)

            if isHorizontal {
                HStack(spacing: 0) {
                    paneColumn(for: .primary)
                        .frame(width: firstSpan, height: geo.size.height)

                    SplitResizeDivider(
                        orientation: .horizontal,
                        totalSpan: totalSpan,
                        currentRatio: clampedRatio,
                        hairlineColor: p.hairline,
                        accentColor: p.accent,
                        onChangeRatio: { state.setSplitRatio($0) },
                        onReset: { state.resetSplitRatio() }
                    )

                    paneColumn(for: .secondary)
                        .frame(width: secondSpan, height: geo.size.height)
                }
            } else {
                VStack(spacing: 0) {
                    paneColumn(for: .primary)
                        .frame(width: geo.size.width, height: firstSpan)

                    SplitResizeDivider(
                        orientation: .vertical,
                        totalSpan: totalSpan,
                        currentRatio: clampedRatio,
                        hairlineColor: p.hairline,
                        accentColor: p.accent,
                        onChangeRatio: { state.setSplitRatio($0) },
                        onReset: { state.resetSplitRatio() }
                    )

                    paneColumn(for: .secondary)
                        .frame(width: geo.size.width, height: secondSpan)
                }
            }
        }
    }

    @ViewBuilder
    private func paneColumn(for slot: SplitPaneSlot) -> some View {
        let showPicker = (tab.isSplitPickerPresented && tab.pickerTargetSlot == slot)
            || (slot == .secondary && tab.secondary == nil)

        if showPicker {
            SplitDocumentPickerView(state: state, targetSlot: slot)
        } else {
            let pane = state.pane(for: slot)
            let isFocused = (tab.effectiveFocusedSlot == slot)

            VStack(spacing: 0) {
                SplitPaneHeaderBar(
                    state: state,
                    slot: slot,
                    pane: pane,
                    isFocused: isFocused
                )

                Rectangle()
                    .fill(p.hairline)
                    .frame(height: 1)

                PaneWorkspaceBodyView(state: state, slot: slot)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(p.editorBg)
        }
    }
}

// MARK: - 28px Ultra-Slim Split Pane Header Bar

private struct SplitPaneHeaderBar: View {
    @ObservedObject var state: AppState
    let slot: SplitPaneSlot
    let pane: PaneDocument
    let isFocused: Bool

    private var p: ThemePalette { state.theme.palette }
    private var tab: DocumentTab { state.activeTab }

    private func iconName(for kind: FileKind) -> String {
        switch kind {
        case .markdown: return "doc.richtext"
        case .image: return "photo"
        case .pdf: return "doc.text.fill"
        case .code: return "chevron.left.forwardslash.chevron.right"
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            HStack(spacing: 6) {
                Circle()
                    .fill(isFocused ? p.accent : p.textMuted.opacity(0.35))
                    .frame(width: 6, height: 6)
                    .help(isFocused ? "当前激活焦点分屏" : "点击激活此分屏")

                Button {
                    state.focusSplitPane(slot)
                    state.presentPaneDocumentPicker(for: slot)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: iconName(for: pane.fileKind))
                            .font(.system(size: 10.5))
                            .foregroundStyle(isFocused ? p.accent : p.textMuted)

                        Text(pane.displayName)
                            .font(.system(size: 11.5, weight: isFocused ? .semibold : .regular))
                            .foregroundStyle(isFocused ? p.textPrimary : p.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        if pane.isDirty && !pane.fileKind.isImage {
                            Circle()
                                .fill(p.accent)
                                .frame(width: 5, height: 5)
                        }

                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(p.textMuted.opacity(0.75))
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(isFocused ? p.activeTabBg.opacity(0.75) : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("点击更换此分屏展示的文档")

                if pane.fileKind.supportsSplitPreview {
                    Menu {
                        ForEach(ViewMode.allCases) { mode in
                            Button {
                                state.focusSplitPane(slot)
                                state.updatePane(slot) { $0.viewMode = mode }
                            } label: {
                                if pane.viewMode == mode {
                                    Label(mode.rawValue, systemImage: "checkmark")
                                } else {
                                    Text(mode.rawValue)
                                }
                            }
                        }
                    } label: {
                        Text(pane.viewMode.rawValue)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(p.textMuted)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(RoundedRectangle(cornerRadius: 4).fill(p.surfaceHover))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("单独切换此分屏的视图模式 (预览 / 分栏 / 编辑)")
                }

                Spacer(minLength: 4)

                HStack(spacing: 2) {
                    if tab.isPairedSplit {
                        MiniPaneIconButton(
                            systemName: "link",
                            helpText: tab.isLinkedScrollEnabled ? "关闭双屏同步滚动锁" : "开启双屏同步滚动锁（双屏按比例联动滚动）",
                            isActive: tab.isLinkedScrollEnabled,
                            palette: p
                        ) {
                            state.toggleLinkedScroll()
                        }

                        MiniPaneIconButton(
                            systemName: tab.splitOrientation == .horizontal ? "arrow.left.arrow.right" : "arrow.up.arrow.down",
                            helpText: "互换主副分屏位置",
                            palette: p
                        ) {
                            withAnimation(.easeInOut(duration: 0.14)) {
                                state.swapSplitPanes()
                            }
                        }

                        MiniPaneIconButton(
                            systemName: tab.splitOrientation.toggled.symbolName,
                            helpText: "切换为\(tab.splitOrientation.toggled.rawValue)",
                            palette: p
                        ) {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                state.toggleSplitOrientation()
                            }
                        }

                        MiniPaneIconButton(
                            systemName: "square.on.square",
                            helpText: "拆分为顶栏两个独立标签页 (⇧⌘D)",
                            palette: p
                        ) {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                state.unsplitTab()
                            }
                        }
                    }

                    MiniPaneIconButton(
                        systemName: "xmark",
                        helpText: "关闭此侧分屏（保留另一侧为单标签，⌘W）",
                        palette: p
                    ) {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            state.closeSplitPane(slot: slot)
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(isFocused ? p.headerBg : p.sidebarBg.opacity(0.65))
            .contentShape(Rectangle())
            .onTapGesture {
                state.focusSplitPane(slot)
            }

            if isFocused {
                Rectangle()
                    .fill(p.accent.opacity(0.82))
                    .frame(height: 1.5)
                    .allowsHitTesting(false)
            }
        }
    }
}

private struct MiniPaneIconButton: View {
    let systemName: String
    let helpText: String
    var isActive: Bool = false
    let palette: ThemePalette
    let action: () -> Void

    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10.5, weight: isActive ? .semibold : .regular))
                .foregroundStyle(isActive ? palette.accent : (hover.isHovered ? palette.textPrimary : palette.textMuted))
                .frame(width: 21, height: 21)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isActive ? palette.accentSoftBg : (hover.isHovered ? palette.surfaceHover : Color.clear))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovered = $0 }
        .help(helpText)
        .accessibilityLabel(Text(helpText))
    }
}

// MARK: - Split Document Picker (Empty Secondary Slot / Document Replacement)

private final class SplitPickerQueryModel: ObservableObject {
    @Published var query: String = ""
}

struct SplitDocumentPickerView: View {
    @ObservedObject var state: AppState
    let targetSlot: SplitPaneSlot

    @StateObject private var pickerModel = SplitPickerQueryModel()

    private var p: ThemePalette { state.theme.palette }

    private var mergeableTabs: [DocumentTab] {
        let q = pickerModel.query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return state.tabs.filter { t in
            guard t.id != state.activeTabID && !t.isPairedSplit else { return false }
            if q.isEmpty { return true }
            return t.primary.displayName.lowercased().contains(q)
                || (t.primary.fileURL?.path.lowercased().contains(q) ?? false)
        }
    }

    private var candidateFiles: [FileNode] {
        let q = pickerModel.query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let pool = state.allSidebarFiles
        let filtered: [FileNode]
        if q.isEmpty {
            filtered = pool
        } else {
            filtered = pool.filter { node in
                node.name.lowercased().contains(q)
                    || state.relativePath(for: node.url).lowercased().contains(q)
            }
        }
        let sorted = filtered.sorted { a, b in
            if a.isMarkdown != b.isMarkdown { return a.isMarkdown }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        return Array(sorted.prefix(60))
    }

    private func iconName(for kind: FileKind) -> String {
        switch kind {
        case .markdown: return "doc.richtext"
        case .image: return "photo"
        case .pdf: return "doc.text.fill"
        case .code: return "chevron.left.forwardslash.chevron.right"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "square.split.2x1")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(p.accent)

                Text(targetSlot == .secondary && state.activeTab.secondary == nil ? "选择右侧分屏对照文档" : "更换此分屏展示的文档")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(p.textPrimary)

                Spacer()

                Button("取消") {
                    state.cancelSplitPicker()
                }
                .font(.system(size: 11.5))
                .foregroundStyle(p.textSecondary)
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .frame(height: 28)
            .background(p.headerBg)

            Rectangle()
                .fill(p.hairline)
                .frame(height: 1)

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundStyle(p.textMuted)

                    TextField("搜索已打开标签或目录内文件（也可直接点左侧目录）…", text: $pickerModel.query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .foregroundStyle(p.textPrimary)

                    if !pickerModel.query.isEmpty {
                        Button {
                            pickerModel.query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(p.textMuted)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(p.surfaceHover))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(p.hairline, lineWidth: 1))

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if targetSlot == .secondary {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("快捷对照")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(p.textMuted)

                                Button {
                                    state.mirrorCurrentPaneIntoSplit()
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "doc.on.doc")
                                            .font(.system(size: 13))
                                            .foregroundStyle(p.accent)
                                            .frame(width: 22)

                                        VStack(alignment: .leading, spacing: 1.5) {
                                            Text("镜像当前文档「\(state.activeTab.primary.displayName)」")
                                                .font(.system(size: 12.5, weight: .medium))
                                                .foregroundStyle(p.textPrimary)
                                            Text("适合长文跨章节上下参照，或左屏预览、右屏源码对比")
                                                .font(.system(size: 11))
                                                .foregroundStyle(p.textMuted)
                                        }
                                        Spacer()
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(p.accentSoftBg.opacity(0.65)))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if !mergeableTabs.isEmpty {
                            VStack(alignment: .leading, spacing: 5) {
                                Text("合并已打开的标签页 (\(mergeableTabs.count))")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(p.textMuted)

                                ForEach(mergeableTabs) { other in
                                    PickerRowButton(
                                        icon: iconName(for: other.primary.fileKind),
                                        title: other.primary.displayName,
                                        subtitle: other.primary.fileURL.map { state.relativePath(for: $0) } ?? "未保存草稿",
                                        badge: "合并标签",
                                        palette: p
                                    ) {
                                        state.mergeTabIntoSplit(other.id, targetSlot: targetSlot)
                                    }
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text("当前目录文件")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(p.textMuted)
                                Spacer()
                                Button("从访达选择文件…") {
                                    chooseFileFromFinder()
                                }
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(p.accent)
                                .buttonStyle(.plain)
                            }

                            if candidateFiles.isEmpty {
                                Text(state.allSidebarFiles.isEmpty
                                     ? "当前未打开目录，可点击右上角「从访达选择文件…」或直接拖入文件"
                                     : "没有匹配「\(pickerModel.query)」的文件")
                                    .font(.system(size: 12))
                                    .foregroundStyle(p.textMuted)
                                    .padding(.vertical, 16)
                            } else {
                                LazyVStack(alignment: .leading, spacing: 2) {
                                    ForEach(candidateFiles) { node in
                                        let rel = state.relativePath(for: node.url)
                                        PickerRowButton(
                                            icon: iconName(for: node.fileKind),
                                            title: node.name,
                                            subtitle: rel == node.name ? "" : rel,
                                            badge: node.fileKind.displayLabel,
                                            palette: p
                                        ) {
                                            state.openInSplit(url: node.url, targetSlot: targetSlot)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.bottom, 16)
                }
            }
            .padding(16)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .background(p.editorBg)
    }

    private func chooseFileFromFinder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "选择要在分屏中对照预览的文件"
        if let root = state.rootFolderURL {
            panel.directoryURL = root
        }
        if panel.runModal() == .OK, let url = panel.url {
            state.openInSplit(url: url, targetSlot: targetSlot)
        }
    }
}

private struct PickerRowButton: View {
    let icon: String
    let title: String
    let subtitle: String
    let badge: String
    let palette: ThemePalette
    let action: () -> Void

    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .foregroundStyle(hover.isHovered ? palette.accent : palette.textMuted)
                    .frame(width: 16)

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 10.5))
                            .foregroundStyle(palette.textMuted)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }

                Spacer()

                Text(badge)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(hover.isHovered ? palette.accent : palette.textMuted)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 4).fill(palette.surfaceHover))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(hover.isHovered ? palette.surfaceHover : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovered = $0 }
    }
}
