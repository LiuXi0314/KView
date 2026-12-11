import AppKit
import SwiftUI

enum AppTheme: String, CaseIterable, Identifiable {
    // 深色主题（4 套）
    case dark
    case nord
    case forest
    case midnight
    // 浅色主题（4 套）
    case light
    case sepia
    case sage
    case rose

    static let darkThemes: [AppTheme] = [.dark, .nord, .forest, .midnight]
    static let lightThemes: [AppTheme] = [.light, .sepia, .sage, .rose]

    var id: String { rawValue }

    var isDark: Bool {
        switch self {
        case .dark, .nord, .forest, .midnight:
            return true
        case .light, .sepia, .sage, .rose:
            return false
        }
    }

    var label: String {
        switch self {
        case .dark: return "柔灰深色"
        case .nord: return "北欧极光"
        case .forest: return "松林暗夜"
        case .midnight: return "曜石深蓝"
        case .light: return "柔白浅色"
        case .sepia: return "护眼暖纸"
        case .sage: return "青瓷护眼"
        case .rose: return "暮樱柔粉"
        }
    }

    var subtitle: String {
        switch self {
        case .dark: return "Soft Dark"
        case .nord: return "Nord"
        case .forest: return "Everforest"
        case .midnight: return "Tokyo Night"
        case .light: return "Soft Light"
        case .sepia: return "Warm Paper"
        case .sage: return "Celadon"
        case .rose: return "Rosé Dawn"
        }
    }

    var iconName: String {
        switch self {
        case .dark: return "moon.stars"
        case .nord: return "snowflake"
        case .forest: return "leaf"
        case .midnight: return "sparkles"
        case .light: return "sun.max"
        case .sepia: return "book"
        case .sage: return "leaf.fill"
        case .rose: return "sun.haze"
        }
    }

    var next: AppTheme {
        let all = AppTheme.allCases
        guard let idx = all.firstIndex(of: self) else { return .dark }
        return all[(idx + 1) % all.count]
    }

    var toggleHelp: String {
        "切换颜色主题（当前：\(label)，快捷键 ⇧⌘L）"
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
        case .nord: return .nord
        case .forest: return .forest
        case .midnight: return .midnight
        case .light: return .light
        case .sepia: return .sepia
        case .sage: return .sage
        case .rose: return .rose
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

/// Accessibility-aware frosted material surface (falls back to opaque tint when Reduce Transparency or Increase Contrast is enabled)
struct AccessibleMaterialSurface: View {
    var material: NSVisualEffectView.Material
    var tintColor: Color
    var tintOpacity: Double
    var blendingMode: NSVisualEffectView.BlendingMode = .withinWindow

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if reduceTransparency || contrast == .increased {
            tintColor
        } else {
            ZStack {
                VisualEffectBackground(material: material, blendingMode: blendingMode)
                tintColor.opacity(tintOpacity)
            }
        }
    }
}

/// Lightweight ObservableObject for hover states (avoids SwiftUIMacros @State dependency in CommandLineTools)
final class HoverState: ObservableObject {
    @Published var isHovered: Bool = false
}

/// macOS HIG-compliant toolbar icon button (28x28 pt hit target, pointer hover pill, VoiceOver label, Reduce Motion / Increase Contrast aware)
struct ToolbarIconButton: View {
    let systemName: String
    let helpText: String
    var isActive: Bool = false
    var tint: Color? = nil
    let palette: ThemePalette
    let action: () -> Void

    @StateObject private var hover = HoverState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: isActive ? .medium : .regular))
                .foregroundStyle(isActive ? palette.accent : (tint ?? (hover.isHovered ? palette.textPrimary : palette.textSecondary)))
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isActive ? palette.accentSoftBg : (hover.isHovered ? palette.surfaceHover : Color.clear))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(
                            (contrast == .increased && (isActive || hover.isHovered)) ? palette.accent.opacity(0.65) : Color.clear,
                            lineWidth: 1
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if reduceMotion {
                hover.isHovered = hovering
            } else {
                withAnimation(.easeOut(duration: 0.12)) {
                    hover.isHovered = hovering
                }
            }
        }
        .help(helpText)
        .accessibilityLabel(Text(helpText))
    }
}

/// Matching 28x28 hover-pill label for toolbar Menu controls
struct ToolbarMenuLabel: View {
    let systemName: String
    var size: CGFloat = 13
    var width: CGFloat = 28
    var foreground: Color? = nil
    let palette: ThemePalette

    @StateObject private var hover = HoverState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size, weight: systemName == "chevron.down" ? .semibold : .regular))
            .foregroundStyle(foreground ?? (hover.isHovered ? palette.textPrimary : palette.textSecondary))
            .frame(width: width, height: 28)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(hover.isHovered ? palette.surfaceHover : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .onHover { hovering in
                if reduceMotion {
                    hover.isHovered = hovering
                } else {
                    withAnimation(.easeOut(duration: 0.12)) {
                        hover.isHovered = hovering
                    }
                }
            }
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
    let pdfIconTint: Color
    let dangerText: Color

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
        textMuted: Color(red: 0.627, green: 0.667, blue: 0.749),     // #A0AABF (>= 4.95:1 WCAG AA)
        accent: Color(red: 0.467, green: 0.678, blue: 1.000),        // #77ADFF
        accentSoftBg: Color(red: 0.467, green: 0.678, blue: 1.000).opacity(0.20),
        codeIconTint: Color(red: 0.898, green: 0.753, blue: 0.482),
        imageIconTint: Color(red: 0.596, green: 0.765, blue: 0.475),
        pdfIconTint: Color(red: 0.949, green: 0.482, blue: 0.471),   // #F27B78
        dangerText: Color(red: 0.957, green: 0.529, blue: 0.549),    // #F4878C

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
        synCom: NSColor(red: 0.557, green: 0.596, blue: 0.675, alpha: 1.0),  // #8E98AC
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
        textMuted: Color(red: 0.345, green: 0.384, blue: 0.451),     // #586273 (>= 5.2:1 WCAG AA)
        accent: Color(red: 0.118, green: 0.345, blue: 0.784),        // #1E58C8
        accentSoftBg: Color(red: 0.118, green: 0.345, blue: 0.784).opacity(0.13),
        codeIconTint: Color(red: 0.678, green: 0.412, blue: 0.055),
        imageIconTint: Color(red: 0.125, green: 0.502, blue: 0.255),
        pdfIconTint: Color(red: 0.769, green: 0.169, blue: 0.157),   // #C42B28
        dangerText: Color(red: 0.761, green: 0.161, blue: 0.192),    // #C22931

        nsWindowBg: NSColor(red: 0.925, green: 0.937, blue: 0.953, alpha: 1.0),
        nsEditorBg: NSColor(red: 0.969, green: 0.973, blue: 0.980, alpha: 1.0),
        nsEditorText: NSColor(red: 0.145, green: 0.165, blue: 0.208, alpha: 1.0),
        nsEditorSelection: NSColor(red: 0.796, green: 0.875, blue: 0.988, alpha: 1.0),
        nsEditorCursor: NSColor(red: 0.118, green: 0.345, blue: 0.784, alpha: 1.0),
        nsGutterBg: NSColor(red: 0.945, green: 0.953, blue: 0.965, alpha: 1.0),
        nsGutterBorder: NSColor(white: 0.0, alpha: 0.07),
        nsGutterNumber: NSColor(red: 0.54, green: 0.58, blue: 0.65, alpha: 1.0),
        nsGutterActiveNumber: NSColor(red: 0.20, green: 0.24, blue: 0.32, alpha: 1.0),
        nsPDFBg: NSColor(red: 0.910, green: 0.922, blue: 0.941, alpha: 1.0),
        svgPreviewBgHex: "#F5F6F9",

        synKw: NSColor(red: 0.588, green: 0.212, blue: 0.643, alpha: 1.0),   // #9636A4
        synStr: NSColor(red: 0.114, green: 0.486, blue: 0.220, alpha: 1.0),  // #1D7C38
        synCom: NSColor(red: 0.357, green: 0.396, blue: 0.471, alpha: 1.0),  // #5B6578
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
        textMuted: Color(red: 0.388, green: 0.329, blue: 0.271),     // #635445 (>= 5.5:1 WCAG AA)
        accent: Color(red: 0.580, green: 0.278, blue: 0.110),        // #94471C (warm terracotta-amber)
        accentSoftBg: Color(red: 0.580, green: 0.278, blue: 0.110).opacity(0.14),
        codeIconTint: Color(red: 0.643, green: 0.369, blue: 0.086),
        imageIconTint: Color(red: 0.220, green: 0.478, blue: 0.275),
        pdfIconTint: Color(red: 0.710, green: 0.196, blue: 0.173),   // #B5322C
        dangerText: Color(red: 0.710, green: 0.196, blue: 0.173),    // #B5322C

        nsWindowBg: NSColor(red: 0.918, green: 0.886, blue: 0.824, alpha: 1.0),
        nsEditorBg: NSColor(red: 0.961, green: 0.937, blue: 0.886, alpha: 1.0),
        nsEditorText: NSColor(red: 0.200, green: 0.169, blue: 0.137, alpha: 1.0),
        nsEditorSelection: NSColor(red: 0.898, green: 0.824, blue: 0.698, alpha: 1.0),
        nsEditorCursor: NSColor(red: 0.580, green: 0.278, blue: 0.110, alpha: 1.0),
        nsGutterBg: NSColor(red: 0.937, green: 0.910, blue: 0.851, alpha: 1.0),
        nsGutterBorder: NSColor(red: 0.28, green: 0.21, blue: 0.12, alpha: 0.10),
        nsGutterNumber: NSColor(red: 0.56, green: 0.49, blue: 0.41, alpha: 1.0),
        nsGutterActiveNumber: NSColor(red: 0.24, green: 0.19, blue: 0.14, alpha: 1.0),
        nsPDFBg: NSColor(red: 0.898, green: 0.863, blue: 0.796, alpha: 1.0),
        svgPreviewBgHex: "#F4EEE1",

        synKw: NSColor(red: 0.533, green: 0.235, blue: 0.486, alpha: 1.0),   // #883C7C
        synStr: NSColor(red: 0.227, green: 0.467, blue: 0.235, alpha: 1.0),  // #3A773C
        synCom: NSColor(red: 0.420, green: 0.365, blue: 0.306, alpha: 1.0),  // #6B5D4E
        synNum: NSColor(red: 0.682, green: 0.341, blue: 0.114, alpha: 1.0),  // #AE571D
        synType: NSColor(red: 0.584, green: 0.400, blue: 0.082, alpha: 1.0), // #956615
        synFn: NSColor(red: 0.176, green: 0.392, blue: 0.588, alpha: 1.0),   // #2D6496
        synProp: NSColor(red: 0.145, green: 0.455, blue: 0.455, alpha: 1.0), // #257474
        synTag: NSColor(red: 0.706, green: 0.216, blue: 0.196, alpha: 1.0)   // #B43732
    )

    /// Arctic Frost / Nord (#2E3440 polar slate + ice cyan accent)
    static let nord = ThemePalette(
        headerBg: Color(red: 0.145, green: 0.165, blue: 0.204),      // #252A34
        sidebarBg: Color(red: 0.161, green: 0.180, blue: 0.224),     // #292E39
        editorBg: Color(red: 0.180, green: 0.204, blue: 0.251),      // #2E3440
        previewBg: Color(red: 0.180, green: 0.204, blue: 0.251),     // #2E3440
        statusBarBg: Color(red: 0.141, green: 0.161, blue: 0.200),   // #242933
        surfaceHover: Color.white.opacity(0.08),
        activeTabBg: Color(red: 0.231, green: 0.259, blue: 0.322),   // #3B4252
        hairline: Color(red: 0.847, green: 0.871, blue: 0.914).opacity(0.11),
        textPrimary: Color(red: 0.925, green: 0.937, blue: 0.957),   // #ECEFF4
        textSecondary: Color(red: 0.847, green: 0.871, blue: 0.914), // #D8DEE9
        textMuted: Color(red: 0.659, green: 0.706, blue: 0.792),     // #A8B4CA (>= 4.81:1 WCAG AA)
        accent: Color(red: 0.533, green: 0.753, blue: 0.816),        // #88C0D0
        accentSoftBg: Color(red: 0.533, green: 0.753, blue: 0.816).opacity(0.20),
        codeIconTint: Color(red: 0.922, green: 0.796, blue: 0.545),  // #EBCB8B
        imageIconTint: Color(red: 0.639, green: 0.745, blue: 0.549), // #A3BE8C
        pdfIconTint: Color(red: 0.941, green: 0.494, blue: 0.525),   // #F07E86
        dangerText: Color(red: 0.949, green: 0.545, blue: 0.576),    // #F28B93

        nsWindowBg: NSColor(red: 0.145, green: 0.165, blue: 0.204, alpha: 1.0),
        nsEditorBg: NSColor(red: 0.180, green: 0.204, blue: 0.251, alpha: 1.0),
        nsEditorText: NSColor(red: 0.925, green: 0.937, blue: 0.957, alpha: 1.0),
        nsEditorSelection: NSColor(red: 0.263, green: 0.298, blue: 0.369, alpha: 1.0),
        nsEditorCursor: NSColor(red: 0.533, green: 0.753, blue: 0.816, alpha: 1.0),
        nsGutterBg: NSColor(red: 0.165, green: 0.188, blue: 0.231, alpha: 1.0),
        nsGutterBorder: NSColor(white: 1.0, alpha: 0.07),
        nsGutterNumber: NSColor(red: 0.46, green: 0.51, blue: 0.60, alpha: 1.0),
        nsGutterActiveNumber: NSColor(red: 0.85, green: 0.88, blue: 0.93, alpha: 1.0),
        nsPDFBg: NSColor(red: 0.180, green: 0.204, blue: 0.251, alpha: 1.0),
        svgPreviewBgHex: "#2E3440",

        synKw: NSColor(red: 0.706, green: 0.557, blue: 0.678, alpha: 1.0),   // #B48EAD
        synStr: NSColor(red: 0.639, green: 0.745, blue: 0.549, alpha: 1.0),  // #A3BE8C
        synCom: NSColor(red: 0.549, green: 0.608, blue: 0.714, alpha: 1.0),  // #8C9BB6
        synNum: NSColor(red: 0.816, green: 0.529, blue: 0.439, alpha: 1.0),  // #D08770
        synType: NSColor(red: 0.922, green: 0.796, blue: 0.545, alpha: 1.0), // #EBCB8B
        synFn: NSColor(red: 0.533, green: 0.753, blue: 0.816, alpha: 1.0),   // #88C0D0
        synProp: NSColor(red: 0.561, green: 0.737, blue: 0.733, alpha: 1.0), // #8FBCBB
        synTag: NSColor(red: 0.749, green: 0.380, blue: 0.416, alpha: 1.0)   // #BF616A
    )

    /// Forest Night / Everforest (warm pine moss dark for ultra-low eye strain)
    static let forest = ThemePalette(
        headerBg: Color(red: 0.137, green: 0.165, blue: 0.153),      // #232A27
        sidebarBg: Color(red: 0.149, green: 0.176, blue: 0.165),     // #262D2A
        editorBg: Color(red: 0.169, green: 0.200, blue: 0.184),      // #2B332F
        previewBg: Color(red: 0.161, green: 0.192, blue: 0.176),     // #29312D
        statusBarBg: Color(red: 0.133, green: 0.157, blue: 0.145),   // #222825
        surfaceHover: Color(red: 0.890, green: 0.859, blue: 0.784).opacity(0.08),
        activeTabBg: Color(red: 0.212, green: 0.251, blue: 0.231),   // #36403B
        hairline: Color(red: 0.890, green: 0.859, blue: 0.784).opacity(0.11),
        textPrimary: Color(red: 0.890, green: 0.859, blue: 0.784),   // #E3DBC8
        textSecondary: Color(red: 0.769, green: 0.737, blue: 0.667), // #C4BCAA
        textMuted: Color(red: 0.627, green: 0.682, blue: 0.635),     // #A0AEA2 (>= 4.79:1 WCAG AA)
        accent: Color(red: 0.655, green: 0.753, blue: 0.502),        // #A7C080
        accentSoftBg: Color(red: 0.655, green: 0.753, blue: 0.502).opacity(0.20),
        codeIconTint: Color(red: 0.859, green: 0.737, blue: 0.498),  // #DBBC7F
        imageIconTint: Color(red: 0.514, green: 0.753, blue: 0.573), // #83C092
        pdfIconTint: Color(red: 0.941, green: 0.533, blue: 0.541),   // #F0888A
        dangerText: Color(red: 0.949, green: 0.557, blue: 0.565),    // #F28E90

        nsWindowBg: NSColor(red: 0.137, green: 0.165, blue: 0.153, alpha: 1.0),
        nsEditorBg: NSColor(red: 0.169, green: 0.200, blue: 0.184, alpha: 1.0),
        nsEditorText: NSColor(red: 0.890, green: 0.859, blue: 0.784, alpha: 1.0),
        nsEditorSelection: NSColor(red: 0.259, green: 0.314, blue: 0.278, alpha: 1.0),
        nsEditorCursor: NSColor(red: 0.655, green: 0.753, blue: 0.502, alpha: 1.0),
        nsGutterBg: NSColor(red: 0.153, green: 0.184, blue: 0.169, alpha: 1.0),
        nsGutterBorder: NSColor(red: 0.890, green: 0.859, blue: 0.784, alpha: 0.08),
        nsGutterNumber: NSColor(red: 0.49, green: 0.54, blue: 0.50, alpha: 1.0),
        nsGutterActiveNumber: NSColor(red: 0.84, green: 0.81, blue: 0.73, alpha: 1.0),
        nsPDFBg: NSColor(red: 0.161, green: 0.192, blue: 0.176, alpha: 1.0),
        svgPreviewBgHex: "#29312D",

        synKw: NSColor(red: 0.839, green: 0.600, blue: 0.714, alpha: 1.0),   // #D699B6
        synStr: NSColor(red: 0.655, green: 0.753, blue: 0.502, alpha: 1.0),  // #A7C080
        synCom: NSColor(red: 0.553, green: 0.608, blue: 0.569, alpha: 1.0),  // #8D9B91
        synNum: NSColor(red: 0.902, green: 0.596, blue: 0.459, alpha: 1.0),  // #E69875
        synType: NSColor(red: 0.859, green: 0.737, blue: 0.498, alpha: 1.0), // #DBBC7F
        synFn: NSColor(red: 0.498, green: 0.733, blue: 0.702, alpha: 1.0),   // #7FBBB3
        synProp: NSColor(red: 0.514, green: 0.753, blue: 0.573, alpha: 1.0), // #83C092
        synTag: NSColor(red: 0.902, green: 0.494, blue: 0.502, alpha: 1.0)   // #E67E80
    )

    /// Midnight / Tokyo Night (deep indigo obsidian with luminous sapphire & cyan)
    static let midnight = ThemePalette(
        headerBg: Color(red: 0.082, green: 0.094, blue: 0.133),      // #151822
        sidebarBg: Color(red: 0.094, green: 0.106, blue: 0.153),     // #181B27
        editorBg: Color(red: 0.102, green: 0.114, blue: 0.169),      // #1A1D2B
        previewBg: Color(red: 0.102, green: 0.114, blue: 0.165),     // #1A1D2A
        statusBarBg: Color(red: 0.078, green: 0.090, blue: 0.129),   // #141721
        surfaceHover: Color(red: 0.478, green: 0.635, blue: 0.969).opacity(0.10),
        activeTabBg: Color(red: 0.145, green: 0.165, blue: 0.243),   // #252A3E
        hairline: Color(red: 0.663, green: 0.706, blue: 0.839).opacity(0.12),
        textPrimary: Color(red: 0.863, green: 0.890, blue: 0.973),   // #DCE3F8
        textSecondary: Color(red: 0.663, green: 0.706, blue: 0.839), // #A9B4D6
        textMuted: Color(red: 0.557, green: 0.604, blue: 0.753),     // #8E9AC0 (>= 5.11:1 WCAG AA)
        accent: Color(red: 0.478, green: 0.635, blue: 0.969),        // #7AA2F7
        accentSoftBg: Color(red: 0.478, green: 0.635, blue: 0.969).opacity(0.20),
        codeIconTint: Color(red: 0.878, green: 0.686, blue: 0.408),  // #E0AF68
        imageIconTint: Color(red: 0.620, green: 0.808, blue: 0.416), // #9ECE6A
        pdfIconTint: Color(red: 0.969, green: 0.463, blue: 0.557),   // #F7768E
        dangerText: Color(red: 1.000, green: 0.518, blue: 0.608),    // #FF849B

        nsWindowBg: NSColor(red: 0.082, green: 0.094, blue: 0.133, alpha: 1.0),
        nsEditorBg: NSColor(red: 0.102, green: 0.114, blue: 0.169, alpha: 1.0),
        nsEditorText: NSColor(red: 0.863, green: 0.890, blue: 0.973, alpha: 1.0),
        nsEditorSelection: NSColor(red: 0.180, green: 0.220, blue: 0.349, alpha: 1.0),
        nsEditorCursor: NSColor(red: 0.478, green: 0.635, blue: 0.969, alpha: 1.0),
        nsGutterBg: NSColor(red: 0.090, green: 0.102, blue: 0.153, alpha: 1.0),
        nsGutterBorder: NSColor(white: 1.0, alpha: 0.07),
        nsGutterNumber: NSColor(red: 0.38, green: 0.42, blue: 0.56, alpha: 1.0),
        nsGutterActiveNumber: NSColor(red: 0.76, green: 0.81, blue: 0.95, alpha: 1.0),
        nsPDFBg: NSColor(red: 0.102, green: 0.114, blue: 0.165, alpha: 1.0),
        svgPreviewBgHex: "#1A1D2A",

        synKw: NSColor(red: 0.733, green: 0.604, blue: 0.969, alpha: 1.0),   // #BB9AF7
        synStr: NSColor(red: 0.620, green: 0.808, blue: 0.416, alpha: 1.0),  // #9ECE6A
        synCom: NSColor(red: 0.490, green: 0.537, blue: 0.682, alpha: 1.0),  // #7D89AE
        synNum: NSColor(red: 1.000, green: 0.620, blue: 0.392, alpha: 1.0),  // #FF9E64
        synType: NSColor(red: 0.878, green: 0.686, blue: 0.408, alpha: 1.0), // #E0AF68
        synFn: NSColor(red: 0.478, green: 0.635, blue: 0.969, alpha: 1.0),   // #7AA2F7
        synProp: NSColor(red: 0.490, green: 0.812, blue: 1.000, alpha: 1.0), // #7DCFFF
        synTag: NSColor(red: 0.969, green: 0.463, blue: 0.557, alpha: 1.0)   // #F7768E
    )

    /// Celadon / Sage Green (soft botanical eye-care green tint)
    static let sage = ThemePalette(
        headerBg: Color(red: 0.890, green: 0.925, blue: 0.898),      // #E3ECE5
        sidebarBg: Color(red: 0.910, green: 0.941, blue: 0.918),     // #E8F0EA
        editorBg: Color(red: 0.937, green: 0.961, blue: 0.941),      // #EFF5F0
        previewBg: Color(red: 0.933, green: 0.957, blue: 0.937),     // #EEF4EF
        statusBarBg: Color(red: 0.890, green: 0.925, blue: 0.898),   // #E3ECE5
        surfaceHover: Color(red: 0.12, green: 0.24, blue: 0.17).opacity(0.065),
        activeTabBg: Color(red: 0.965, green: 0.980, blue: 0.969),   // #F6FAF7
        hairline: Color(red: 0.12, green: 0.24, blue: 0.17).opacity(0.11),
        textPrimary: Color(red: 0.122, green: 0.180, blue: 0.149),   // #1F2E26
        textSecondary: Color(red: 0.243, green: 0.329, blue: 0.282), // #3E5448
        textMuted: Color(red: 0.294, green: 0.380, blue: 0.333),     // #4B6155 (>= 4.91:1 WCAG AA)
        accent: Color(red: 0.106, green: 0.420, blue: 0.290),        // #1B6B4A
        accentSoftBg: Color(red: 0.106, green: 0.420, blue: 0.290).opacity(0.14),
        codeIconTint: Color(red: 0.553, green: 0.392, blue: 0.071),
        imageIconTint: Color(red: 0.122, green: 0.431, blue: 0.239),
        pdfIconTint: Color(red: 0.722, green: 0.196, blue: 0.196),   // #B83232
        dangerText: Color(red: 0.722, green: 0.196, blue: 0.196),    // #B83232

        nsWindowBg: NSColor(red: 0.890, green: 0.925, blue: 0.898, alpha: 1.0),
        nsEditorBg: NSColor(red: 0.937, green: 0.961, blue: 0.941, alpha: 1.0),
        nsEditorText: NSColor(red: 0.122, green: 0.180, blue: 0.149, alpha: 1.0),
        nsEditorSelection: NSColor(red: 0.776, green: 0.882, blue: 0.816, alpha: 1.0),
        nsEditorCursor: NSColor(red: 0.106, green: 0.420, blue: 0.290, alpha: 1.0),
        nsGutterBg: NSColor(red: 0.910, green: 0.941, blue: 0.918, alpha: 1.0),
        nsGutterBorder: NSColor(red: 0.12, green: 0.24, blue: 0.17, alpha: 0.09),
        nsGutterNumber: NSColor(red: 0.43, green: 0.52, blue: 0.46, alpha: 1.0),
        nsGutterActiveNumber: NSColor(red: 0.15, green: 0.25, blue: 0.19, alpha: 1.0),
        nsPDFBg: NSColor(red: 0.871, green: 0.910, blue: 0.882, alpha: 1.0),
        svgPreviewBgHex: "#EEF4EF",

        synKw: NSColor(red: 0.490, green: 0.231, blue: 0.541, alpha: 1.0),   // #7D3B8A
        synStr: NSColor(red: 0.122, green: 0.431, blue: 0.239, alpha: 1.0),  // #1F6E3D
        synCom: NSColor(red: 0.322, green: 0.408, blue: 0.357, alpha: 1.0),  // #52685B
        synNum: NSColor(red: 0.690, green: 0.341, blue: 0.090, alpha: 1.0),  // #B05717
        synType: NSColor(red: 0.553, green: 0.392, blue: 0.071, alpha: 1.0), // #8D6412
        synFn: NSColor(red: 0.106, green: 0.400, blue: 0.490, alpha: 1.0),   // #1B667D
        synProp: NSColor(red: 0.118, green: 0.459, blue: 0.412, alpha: 1.0), // #1E7569
        synTag: NSColor(red: 0.729, green: 0.227, blue: 0.227, alpha: 1.0)   // #BA3A3A
    )

    /// Rosé Dawn (inspired by Rosé Pine Dawn — warm blossom parchment)
    static let rose = ThemePalette(
        headerBg: Color(red: 0.949, green: 0.914, blue: 0.882),      // #F2E9E1
        sidebarBg: Color(red: 0.961, green: 0.929, blue: 0.902),     // #F5EDE6
        editorBg: Color(red: 0.980, green: 0.957, blue: 0.929),      // #FAF4ED
        previewBg: Color(red: 0.980, green: 0.957, blue: 0.929),     // #FAF4ED
        statusBarBg: Color(red: 0.949, green: 0.914, blue: 0.882),   // #F2E9E1
        surfaceHover: Color(red: 0.34, green: 0.22, blue: 0.28).opacity(0.06),
        activeTabBg: Color(red: 1.000, green: 0.984, blue: 0.969),   // #FFFBF7
        hairline: Color(red: 0.34, green: 0.22, blue: 0.28).opacity(0.11),
        textPrimary: Color(red: 0.224, green: 0.196, blue: 0.294),   // #39324B
        textSecondary: Color(red: 0.357, green: 0.322, blue: 0.431), // #5B526E
        textMuted: Color(red: 0.384, green: 0.353, blue: 0.451),     // #625A73 (>= 5.4:1 WCAG AA)
        accent: Color(red: 0.604, green: 0.239, blue: 0.345),        // #9A3D58
        accentSoftBg: Color(red: 0.604, green: 0.239, blue: 0.345).opacity(0.14),
        codeIconTint: Color(red: 0.761, green: 0.478, blue: 0.133),
        imageIconTint: Color(red: 0.157, green: 0.412, blue: 0.514),
        pdfIconTint: Color(red: 0.729, green: 0.188, blue: 0.282),   // #BA3048
        dangerText: Color(red: 0.729, green: 0.188, blue: 0.282),    // #BA3048

        nsWindowBg: NSColor(red: 0.949, green: 0.914, blue: 0.882, alpha: 1.0),
        nsEditorBg: NSColor(red: 0.980, green: 0.957, blue: 0.929, alpha: 1.0),
        nsEditorText: NSColor(red: 0.224, green: 0.196, blue: 0.294, alpha: 1.0),
        nsEditorSelection: NSColor(red: 0.929, green: 0.847, blue: 0.863, alpha: 1.0),
        nsEditorCursor: NSColor(red: 0.604, green: 0.239, blue: 0.345, alpha: 1.0),
        nsGutterBg: NSColor(red: 0.961, green: 0.929, blue: 0.902, alpha: 1.0),
        nsGutterBorder: NSColor(red: 0.34, green: 0.22, blue: 0.28, alpha: 0.09),
        nsGutterNumber: NSColor(red: 0.55, green: 0.50, blue: 0.58, alpha: 1.0),
        nsGutterActiveNumber: NSColor(red: 0.26, green: 0.22, blue: 0.33, alpha: 1.0),
        nsPDFBg: NSColor(red: 0.929, green: 0.890, blue: 0.855, alpha: 1.0),
        svgPreviewBgHex: "#FAF4ED",

        synKw: NSColor(red: 0.565, green: 0.478, blue: 0.663, alpha: 1.0),   // #907AA9
        synStr: NSColor(red: 0.157, green: 0.412, blue: 0.514, alpha: 1.0),  // #286983
        synCom: NSColor(red: 0.408, green: 0.376, blue: 0.478, alpha: 1.0),  // #68607A
        synNum: NSColor(red: 0.918, green: 0.616, blue: 0.204, alpha: 1.0),  // #EA9D34
        synType: NSColor(red: 0.761, green: 0.478, blue: 0.133, alpha: 1.0), // #C27A22
        synFn: NSColor(red: 0.706, green: 0.388, blue: 0.478, alpha: 1.0),   // #B4637A
        synProp: NSColor(red: 0.337, green: 0.580, blue: 0.624, alpha: 1.0), // #56949F
        synTag: NSColor(red: 0.761, green: 0.302, blue: 0.392, alpha: 1.0)   // #C24D64
    )
}

/// Visual 8-theme swatch picker popover shared by the main toolbar and Presentation Mode HUD
struct ThemePickerPopoverView: View {
    @ObservedObject var state: AppState
    var onSelect: (() -> Void)? = nil

    private var p: ThemePalette { state.theme.palette }

    private let columns: [GridItem] = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("颜色主题")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(p.textPrimary)
                Spacer()
                Text("8 套护眼配色")
                    .font(.system(size: 10.5))
                    .foregroundStyle(p.textMuted)
            }

            Toggle(isOn: Binding(
                get: { state.followSystemAppearance },
                set: { state.setFollowSystemAppearance($0) }
            )) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("跟随系统自动切换深浅")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(p.textPrimary)
                    if state.followSystemAppearance {
                        Text("深色：\(state.preferredDarkTheme.label) · 浅色：\(state.preferredLightTheme.label)")
                            .font(.system(size: 10))
                            .foregroundStyle(p.textMuted)
                    }
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)

            VStack(alignment: .leading, spacing: 6) {
                Text("深色主题")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(p.textMuted)

                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(AppTheme.darkThemes) { item in
                        ThemeSwatchCard(
                            item: item,
                            isSelected: state.theme == item,
                            activePalette: p
                        ) {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                state.setTheme(item)
                            }
                            onSelect?()
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("浅色主题")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(p.textMuted)

                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(AppTheme.lightThemes) { item in
                        ThemeSwatchCard(
                            item: item,
                            isSelected: state.theme == item,
                            activePalette: p
                        ) {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                state.setTheme(item)
                            }
                            onSelect?()
                        }
                    }
                }
            }

            HStack {
                Image(systemName: "keyboard")
                    .font(.system(size: 10))
                Text("⇧⌘L 循环切换主题")
                    .font(.system(size: 10.5))
                Spacer()
                Text(state.theme.label)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(p.accent)
            }
            .foregroundStyle(p.textMuted)
            .padding(.top, 2)
        }
        .padding(14)
        .frame(width: 292)
        .preferredColorScheme(state.theme.colorScheme)
    }
}

private struct ThemeSwatchCard: View {
    let item: AppTheme
    let isSelected: Bool
    let activePalette: ThemePalette
    let action: () -> Void

    @StateObject private var hover = HoverState()

    var body: some View {
        let swatch = item.palette
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                // Mini preview swatch
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(swatch.accent)
                            .frame(width: 6, height: 6)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(swatch.textPrimary.opacity(0.72))
                            .frame(width: 28, height: 3.5)
                        Spacer()
                    }
                    .padding(.horizontal, 6)
                    .frame(height: 13)
                    .background(swatch.headerBg)

                    VStack(alignment: .leading, spacing: 3.5) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(swatch.textPrimary.opacity(0.85))
                            .frame(width: 58, height: 4)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(swatch.textSecondary.opacity(0.55))
                            .frame(width: 42, height: 3.5)
                    }
                    .padding(.horizontal, 6)
                    .padding(.bottom, 6)
                }
                .background(swatch.previewBg)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(swatch.hairline, lineWidth: 0.75)
                )

                HStack(spacing: 4) {
                    VStack(alignment: .leading, spacing: 0.5) {
                        Text(item.label)
                            .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(activePalette.textPrimary)
                            .lineLimit(1)
                        Text(item.subtitle)
                            .font(.system(size: 10.5))
                            .foregroundStyle(activePalette.textMuted)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 2)
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(activePalette.accent)
                    }
                }
            }
            .padding(7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? activePalette.accentSoftBg.opacity(0.65) : (hover.isHovered ? activePalette.surfaceHover : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        isSelected ? activePalette.accent : (hover.isHovered ? activePalette.hairline : activePalette.hairline.opacity(0.6)),
                        lineWidth: isSelected ? 1.4 : 0.8
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.1)) {
                hover.isHovered = hovering
            }
        }
    }
}
