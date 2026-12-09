import AppKit
import SwiftUI

enum AppTheme: String, CaseIterable, Identifiable {
    case dark
    case light
    case sepia

    var id: String { rawValue }

    var isDark: Bool { self == .dark }

    var label: String {
        switch self {
        case .dark: return "柔灰深色"
        case .light: return "柔白浅色"
        case .sepia: return "护眼暖纸"
        }
    }

    var iconName: String {
        switch self {
        case .dark: return "moon.stars"
        case .light: return "sun.max"
        case .sepia: return "book"
        }
    }

    var next: AppTheme {
        switch self {
        case .dark: return .light
        case .light: return .sepia
        case .sepia: return .dark
        }
    }

    var toggleHelp: String {
        "切换外观主题（当前：\(label)，快捷键 ⇧⌘L）"
    }

    var colorScheme: ColorScheme {
        isDark ? .dark : .light
    }

    var nsAppearance: NSAppearance? {
        NSAppearance(named: isDark ? .darkAqua : .aqua)
    }

    var palette: ThemePalette {
        switch self {
        case .dark: return .dark
        case .light: return .light
        case .sepia: return .sepia
        }
    }
}

/// Native macOS NSVisualEffectView wrapper for functional chrome layers (Sidebar, floating Quick Open / Find bars)
struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var blendingMode: NSVisualEffectView.BlendingMode = .withinWindow
    var state: NSVisualEffectView.State = .followsWindowActiveState

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = state
    }
}

/// Lightweight ObservableObject for hover states (avoids SwiftUIMacros @State dependency in CommandLineTools)
final class HoverState: ObservableObject {
    @Published var isHovered: Bool = false
}

/// macOS HIG-compliant toolbar icon button (28x28 pt hit target, pointer hover pill, VoiceOver label)
struct ToolbarIconButton: View {
    let systemName: String
    let helpText: String
    var isActive: Bool = false
    var tint: Color? = nil
    let palette: ThemePalette
    let action: () -> Void

    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(isActive ? palette.accent : (tint ?? (hover.isHovered ? palette.textPrimary : palette.textSecondary)))
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isActive ? palette.accentSoftBg : (hover.isHovered ? palette.surfaceHover : Color.clear))
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                hover.isHovered = hovering
            }
        }
        .help(helpText)
        .accessibilityLabel(Text(helpText))
    }
}

struct ThemePalette {
    // SwiftUI Colors
    let headerBg: Color
    let sidebarBg: Color
    let editorBg: Color
    let previewBg: Color
    let statusBarBg: Color
    let surfaceHover: Color
    let activeTabBg: Color
    let hairline: Color
    let textPrimary: Color
    let textSecondary: Color
    let textMuted: Color
    let accent: Color
    let accentSoftBg: Color
    let codeIconTint: Color
    let imageIconTint: Color

    // AppKit NSColors
    let nsWindowBg: NSColor
    let nsEditorBg: NSColor
    let nsEditorText: NSColor
    let nsEditorSelection: NSColor
    let nsEditorCursor: NSColor
    let nsGutterBg: NSColor
    let nsGutterBorder: NSColor
    let nsGutterNumber: NSColor
    let nsGutterActiveNumber: NSColor
    let nsPDFBg: NSColor
    let svgPreviewBgHex: String

    // Syntax NSColors
    let synKw: NSColor
    let synStr: NSColor
    let synCom: NSColor
    let synNum: NSColor
    let synType: NSColor
    let synFn: NSColor
    let synProp: NSColor
    let synTag: NSColor

    /// Softened Graphite Dark (inspired by Catppuccin Frappé / Nord — lifted from deep black for long reading comfort)
    static let dark = ThemePalette(
        headerBg: Color(red: 0.145, green: 0.161, blue: 0.200),      // #252933
        sidebarBg: Color(red: 0.153, green: 0.173, blue: 0.212),     // #272C36
        editorBg: Color(red: 0.173, green: 0.192, blue: 0.235),      // #2C313C
        previewBg: Color(red: 0.165, green: 0.184, blue: 0.227),     // #2A2F3A
        statusBarBg: Color(red: 0.137, green: 0.157, blue: 0.192),   // #232831
        surfaceHover: Color.white.opacity(0.08),
        activeTabBg: Color(red: 0.212, green: 0.235, blue: 0.290),   // #363C4A
        hairline: Color.white.opacity(0.10),
        textPrimary: Color(red: 0.875, green: 0.898, blue: 0.941),   // #DFE5F0
        textSecondary: Color(red: 0.706, green: 0.741, blue: 0.808), // #B4BDCE
        textMuted: Color(red: 0.580, green: 0.620, blue: 0.694),     // #949EB1
        accent: Color(red: 0.467, green: 0.678, blue: 1.000),        // #77ADFF
        accentSoftBg: Color(red: 0.467, green: 0.678, blue: 1.000).opacity(0.20),
        codeIconTint: Color(red: 0.898, green: 0.753, blue: 0.482),
        imageIconTint: Color(red: 0.596, green: 0.765, blue: 0.475),

        nsWindowBg: NSColor(red: 0.145, green: 0.161, blue: 0.200, alpha: 1.0),
        nsEditorBg: NSColor(red: 0.173, green: 0.192, blue: 0.235, alpha: 1.0),
        nsEditorText: NSColor(red: 0.867, green: 0.890, blue: 0.933, alpha: 1.0),
        nsEditorSelection: NSColor(red: 0.259, green: 0.322, blue: 0.439, alpha: 1.0),
        nsEditorCursor: NSColor(red: 0.467, green: 0.678, blue: 1.000, alpha: 1.0),
        nsGutterBg: NSColor(red: 0.157, green: 0.176, blue: 0.216, alpha: 1.0),
        nsGutterBorder: NSColor(white: 1.0, alpha: 0.07),
        nsGutterNumber: NSColor(red: 0.48, green: 0.52, blue: 0.60, alpha: 1.0),
        nsGutterActiveNumber: NSColor(red: 0.80, green: 0.85, blue: 0.94, alpha: 1.0),
        nsPDFBg: NSColor(red: 0.165, green: 0.184, blue: 0.227, alpha: 1.0),
        svgPreviewBgHex: "#2A2F3A",

        synKw: NSColor(red: 0.788, green: 0.510, blue: 0.878, alpha: 1.0),   // #C982E0
        synStr: NSColor(red: 0.620, green: 0.784, blue: 0.506, alpha: 1.0),  // #9EC881
        synCom: NSColor(red: 0.541, green: 0.580, blue: 0.655, alpha: 1.0),  // #8A94A7
        synNum: NSColor(red: 0.843, green: 0.631, blue: 0.431, alpha: 1.0),  // #D7A16E
        synType: NSColor(red: 0.910, green: 0.773, blue: 0.510, alpha: 1.0), // #E8C582
        synFn: NSColor(red: 0.416, green: 0.710, blue: 0.953, alpha: 1.0),   // #6AB5F3
        synProp: NSColor(red: 0.373, green: 0.737, blue: 0.784, alpha: 1.0), // #5FBCC8
        synTag: NSColor(red: 0.894, green: 0.455, blue: 0.490, alpha: 1.0)   // #E4747D
    )

    /// Soft Matte Light (non-glare off-white paper — removes harsh #FFFFFF glare)
    static let light = ThemePalette(
        headerBg: Color(red: 0.925, green: 0.937, blue: 0.953),      // #ECEFF3
        sidebarBg: Color(red: 0.937, green: 0.945, blue: 0.961),     // #EFF1F5
        editorBg: Color(red: 0.969, green: 0.973, blue: 0.980),      // #F7F8FA
        previewBg: Color(red: 0.961, green: 0.965, blue: 0.976),     // #F5F6F9
        statusBarBg: Color(red: 0.925, green: 0.937, blue: 0.953),   // #ECEFF3
        surfaceHover: Color.black.opacity(0.055),
        activeTabBg: Color(red: 0.984, green: 0.988, blue: 0.992),   // #FBFCFD
        hairline: Color.black.opacity(0.09),
        textPrimary: Color(red: 0.145, green: 0.165, blue: 0.208),   // #252A35
        textSecondary: Color(red: 0.298, green: 0.337, blue: 0.408), // #4C5668
        textMuted: Color(red: 0.400, green: 0.439, blue: 0.506),     // #667081
        accent: Color(red: 0.133, green: 0.384, blue: 0.847),        // #2262D8
        accentSoftBg: Color(red: 0.133, green: 0.384, blue: 0.847).opacity(0.13),
        codeIconTint: Color(red: 0.678, green: 0.412, blue: 0.055),
        imageIconTint: Color(red: 0.125, green: 0.502, blue: 0.255),

        nsWindowBg: NSColor(red: 0.925, green: 0.937, blue: 0.953, alpha: 1.0),
        nsEditorBg: NSColor(red: 0.969, green: 0.973, blue: 0.980, alpha: 1.0),
        nsEditorText: NSColor(red: 0.145, green: 0.165, blue: 0.208, alpha: 1.0),
        nsEditorSelection: NSColor(red: 0.796, green: 0.875, blue: 0.988, alpha: 1.0),
        nsEditorCursor: NSColor(red: 0.133, green: 0.384, blue: 0.847, alpha: 1.0),
        nsGutterBg: NSColor(red: 0.945, green: 0.953, blue: 0.965, alpha: 1.0),
        nsGutterBorder: NSColor(white: 0.0, alpha: 0.07),
        nsGutterNumber: NSColor(red: 0.54, green: 0.58, blue: 0.65, alpha: 1.0),
        nsGutterActiveNumber: NSColor(red: 0.20, green: 0.24, blue: 0.32, alpha: 1.0),
        nsPDFBg: NSColor(red: 0.910, green: 0.922, blue: 0.941, alpha: 1.0),
        svgPreviewBgHex: "#F5F6F9",

        synKw: NSColor(red: 0.588, green: 0.212, blue: 0.643, alpha: 1.0),   // #9636A4
        synStr: NSColor(red: 0.114, green: 0.486, blue: 0.220, alpha: 1.0),  // #1D7C38
        synCom: NSColor(red: 0.455, green: 0.494, blue: 0.565, alpha: 1.0),  // #747E90
        synNum: NSColor(red: 0.690, green: 0.329, blue: 0.047, alpha: 1.0),  // #B0540C
        synType: NSColor(red: 0.588, green: 0.400, blue: 0.020, alpha: 1.0), // #966605
        synFn: NSColor(red: 0.125, green: 0.392, blue: 0.808, alpha: 1.0),   // #2064CE
        synProp: NSColor(red: 0.067, green: 0.455, blue: 0.561, alpha: 1.0), // #11748F
        synTag: NSColor(red: 0.792, green: 0.153, blue: 0.200, alpha: 1.0)   // #CA2733
    )

    /// Warm Paper / Sepia (inspired by Apple Books Sepia + Typora Newsprint + Readwise Reader)
    static let sepia = ThemePalette(
        headerBg: Color(red: 0.918, green: 0.886, blue: 0.824),      // #EAE2D2
        sidebarBg: Color(red: 0.937, green: 0.910, blue: 0.851),     // #EFE8D9
        editorBg: Color(red: 0.961, green: 0.937, blue: 0.886),      // #F5EFE2
        previewBg: Color(red: 0.957, green: 0.933, blue: 0.882),     // #F4EEE1
        statusBarBg: Color(red: 0.918, green: 0.886, blue: 0.824),   // #EAE2D2
        surfaceHover: Color(red: 0.25, green: 0.18, blue: 0.10).opacity(0.065),
        activeTabBg: Color(red: 0.976, green: 0.961, blue: 0.922),   // #F9F5EB
        hairline: Color(red: 0.28, green: 0.21, blue: 0.12).opacity(0.12),
        textPrimary: Color(red: 0.200, green: 0.169, blue: 0.137),   // #332B23 (~11.4:1)
        textSecondary: Color(red: 0.357, green: 0.306, blue: 0.251), // #5B4E40 (~6.7:1)
        textMuted: Color(red: 0.471, green: 0.408, blue: 0.341),     // #786857 (~4.7:1)
        accent: Color(red: 0.643, green: 0.325, blue: 0.141),        // #A45324 (warm terracotta-amber)
        accentSoftBg: Color(red: 0.643, green: 0.325, blue: 0.141).opacity(0.14),
        codeIconTint: Color(red: 0.643, green: 0.369, blue: 0.086),
        imageIconTint: Color(red: 0.220, green: 0.478, blue: 0.275),

        nsWindowBg: NSColor(red: 0.918, green: 0.886, blue: 0.824, alpha: 1.0),
        nsEditorBg: NSColor(red: 0.961, green: 0.937, blue: 0.886, alpha: 1.0),
        nsEditorText: NSColor(red: 0.200, green: 0.169, blue: 0.137, alpha: 1.0),
        nsEditorSelection: NSColor(red: 0.898, green: 0.824, blue: 0.698, alpha: 1.0),
        nsEditorCursor: NSColor(red: 0.643, green: 0.325, blue: 0.141, alpha: 1.0),
        nsGutterBg: NSColor(red: 0.937, green: 0.910, blue: 0.851, alpha: 1.0),
        nsGutterBorder: NSColor(red: 0.28, green: 0.21, blue: 0.12, alpha: 0.10),
        nsGutterNumber: NSColor(red: 0.56, green: 0.49, blue: 0.41, alpha: 1.0),
        nsGutterActiveNumber: NSColor(red: 0.24, green: 0.19, blue: 0.14, alpha: 1.0),
        nsPDFBg: NSColor(red: 0.898, green: 0.863, blue: 0.796, alpha: 1.0),
        svgPreviewBgHex: "#F4EEE1",

        synKw: NSColor(red: 0.533, green: 0.235, blue: 0.486, alpha: 1.0),   // #883C7C
        synStr: NSColor(red: 0.227, green: 0.467, blue: 0.235, alpha: 1.0),  // #3A773C
        synCom: NSColor(red: 0.545, green: 0.486, blue: 0.420, alpha: 1.0),  // #8B7C6B
        synNum: NSColor(red: 0.682, green: 0.341, blue: 0.114, alpha: 1.0),  // #AE571D
        synType: NSColor(red: 0.584, green: 0.400, blue: 0.082, alpha: 1.0), // #956615
        synFn: NSColor(red: 0.176, green: 0.392, blue: 0.588, alpha: 1.0),   // #2D6496
        synProp: NSColor(red: 0.145, green: 0.455, blue: 0.455, alpha: 1.0), // #257474
        synTag: NSColor(red: 0.706, green: 0.216, blue: 0.196, alpha: 1.0)   // #B43732
    )
}
