import AppKit
import SwiftUI

private struct SearchField: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var focusRequestID: UUID
    var shouldAutoFocus: Bool
    var theme: AppTheme
    var onFocusChange: (Bool) -> Void = { _ in }
    var onCommit: (Bool) -> Void // shiftPressed
    var onEscape: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.delegate = context.coordinator
        field.placeholderString = placeholder
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        field.textColor = theme.palette.nsEditorText
        field.stringValue = text
        context.coordinator.lastFocusID = focusRequestID
        if shouldAutoFocus {
            DispatchQueue.main.async {
                if field.window?.makeFirstResponder(field) == true {
                    onFocusChange(true)
                }
                field.currentEditor()?.selectAll(nil)
            }
        }
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text {
            field.stringValue = text
        }
        field.textColor = theme.palette.nsEditorText
        if shouldAutoFocus && context.coordinator.lastFocusID != focusRequestID {
            context.coordinator.lastFocusID = focusRequestID
            DispatchQueue.main.async {
                if field.window?.makeFirstResponder(field) == true {
                    onFocusChange(true)
                }
                field.currentEditor()?.selectAll(nil)
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: SearchField
        var lastFocusID: UUID?

        init(_ parent: SearchField) {
            self.parent = parent
        }

        func controlTextDidBeginEditing(_ obj: Notification) {
            parent.onFocusChange(true)
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            parent.onFocusChange(false)
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                let shift = NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false
                parent.onCommit(shift)
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                parent.onEscape()
                return true
            }
            return false
        }
    }
}

private final class FindBarFocusState: ObservableObject {
    @Published var isFindFocused: Bool = false
    @Published var isReplaceFocused: Bool = false
}

struct FindReplaceBarView: View {
    @ObservedObject var state: AppState
    @StateObject private var focusState = FindBarFocusState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var p: ThemePalette { state.theme.palette }

    private var matchSummary: String {
        if state.findQuery.isEmpty { return "" }
        if let err = state.findRegexError { return err }
        if state.findMatchRanges.isEmpty { return "无结果" }
        return "\(state.findCurrentIndex + 1)/\(state.findMatchRanges.count)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Find row
            HStack(spacing: 6) {
                Button {
                    if reduceMotion {
                        state.isReplaceVisible.toggle()
                    } else {
                        withAnimation(.easeInOut(duration: 0.14)) {
                            state.isReplaceVisible.toggle()
                        }
                    }
                } label: {
                    Image(systemName: state.isReplaceVisible ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(p.textMuted)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("展开/收起替换栏")
                .accessibilityLabel(Text("展开或收起替换栏"))

                HStack(spacing: 4) {
                    SearchField(
                        text: $state.findQuery,
                        placeholder: "查找...",
                        focusRequestID: state.findFocusRequestID,
                        shouldAutoFocus: true,
                        theme: state.theme,
                        onFocusChange: { focusState.isFindFocused = $0 },
                        onCommit: { shift in
                            if shift { state.findPrevious() } else { state.findNext() }
                        },
                        onEscape: {
                            state.closeFindBar()
                        }
                    )
                    .frame(width: 176, height: 18)

                    togglePill(title: "Aa", isActive: state.findCaseSensitive, help: "区分大小写") {
                        state.findCaseSensitive.toggle()
                    }
                    togglePill(title: ".*", isActive: state.findUseRegex, help: "正则表达式") {
                        state.findUseRegex.toggle()
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(p.editorBg)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(focusState.isFindFocused ? p.accent : p.hairline, lineWidth: focusState.isFindFocused ? 1.5 : 1)
                        )
                )

                Text(matchSummary)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(state.findQuery.isEmpty ? p.textMuted : (state.findMatchRanges.isEmpty ? p.dangerText : p.textSecondary))
                    .frame(minWidth: 44, alignment: .center)

                Button {
                    state.findPrevious()
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(state.findMatchRanges.isEmpty ? p.textMuted.opacity(0.4) : p.textSecondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(state.findMatchRanges.isEmpty)
                .help("上一个匹配 (⇧⌘G / ⇧↩)")
                .accessibilityLabel(Text("上一个匹配"))

                Button {
                    state.findNext()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(state.findMatchRanges.isEmpty ? p.textMuted.opacity(0.4) : p.textSecondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(state.findMatchRanges.isEmpty)
                .help("下一个匹配 (⌘G / ↩)")
                .accessibilityLabel(Text("下一个匹配"))

                Button {
                    state.closeFindBar()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(p.textMuted)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("关闭查找 (Esc)")
                .accessibilityLabel(Text("关闭查找"))
            }

            // Replace row
            if state.isReplaceVisible {
                HStack(spacing: 6) {
                    Spacer().frame(width: 24)

                    HStack(spacing: 4) {
                        SearchField(
                            text: $state.replaceQuery,
                            placeholder: "替换为...",
                            focusRequestID: state.findFocusRequestID,
                            shouldAutoFocus: false,
                            theme: state.theme,
                            onFocusChange: { focusState.isReplaceFocused = $0 },
                            onCommit: { _ in
                                state.replaceCurrentMatch()
                            },
                            onEscape: {
                                state.closeFindBar()
                            }
                        )
                        .frame(width: 222, height: 18)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(p.editorBg)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .strokeBorder(focusState.isReplaceFocused ? p.accent : p.hairline, lineWidth: focusState.isReplaceFocused ? 1.5 : 1)
                            )
                    )

                    Button("替换") {
                        state.replaceCurrentMatch()
                    }
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 5).fill(p.surfaceHover))
                    .foregroundStyle(state.findMatchRanges.isEmpty ? p.textMuted.opacity(0.45) : p.textPrimary)
                    .buttonStyle(.plain)
                    .disabled(state.findMatchRanges.isEmpty)
                    .help("替换当前匹配项")

                    Button("全部替换") {
                        state.replaceAllMatches()
                    }
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 5).fill(state.findMatchRanges.isEmpty ? p.surfaceHover : p.accentSoftBg))
                    .foregroundStyle(state.findMatchRanges.isEmpty ? p.textMuted.opacity(0.45) : p.accent)
                    .buttonStyle(.plain)
                    .disabled(state.findMatchRanges.isEmpty)
                    .help("批量替换全部匹配项（支持 ⌘Z 撤销）")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            AccessibleMaterialSurface(
                material: .popover,
                tintColor: p.headerBg,
                tintOpacity: state.theme.isDark ? 0.74 : 0.80
            )
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .shadow(color: Color.black.opacity(state.theme.isDark ? 0.44 : 0.16), radius: 14, y: 5)
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(p.hairline, lineWidth: 1)
            )
        )
    }

    private func togglePill(title: String, isActive: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .frame(minWidth: 22, minHeight: 20)
                .padding(.horizontal, 3)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(isActive ? p.accentSoftBg : Color.clear)
                )
                .foregroundStyle(isActive ? p.accent : p.textMuted)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(Text(help))
    }
}
