// Appearance: the look (light / dark / follow the Mac), the accent colour, the colours of the tabs, and the colours
// of the colour codes.
import SwiftUI
import MyNotesCore

enum Accent: String, CaseIterable, Identifiable {
    case yellow, blue, purple, pink, red, orange, green, teal, graphite
    var id: String { rawValue }
    var label: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    var rgb: (Double, Double, Double) {
        switch self {
        case .yellow: return (0.80, 0.58, 0.04)
        case .blue: return (0.04, 0.37, 0.84)
        case .purple: return (0.56, 0.27, 0.68)
        case .pink: return (0.91, 0.26, 0.52)
        case .red: return (0.86, 0.22, 0.22)
        case .orange: return (0.93, 0.53, 0.12)
        case .green: return (0.16, 0.60, 0.33)
        case .teal: return (0.10, 0.56, 0.62)
        case .graphite: return (0.45, 0.45, 0.48)
        }
    }
    var base: NSColor { let (r, g, b) = rgb; return NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
    var nsColor: NSColor { Accent.twinned(base) }

    /// As chosen in the light look; a brighter twin in the dark look (a deep colour sinks into a dark ground).
    static func twinned(_ base: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            guard appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua else { return base }
            var h: CGFloat = 0, s: CGFloat = 0, br: CGFloat = 0, a: CGFloat = 1
            base.getHue(&h, saturation: &s, brightness: &br, alpha: &a)
            return s < 0.2 ? NSColor(hue: h, saturation: s, brightness: max(br, 0.8), alpha: 1) : NSColor(hue: h, saturation: min(s, 0.62), brightness: 1, alpha: 1)
        }
    }
}

/// A colour theme: the grounds of the window's parts. "Standard" has none of its own (the Mac's colours, light or
/// dark as the Look says); every other theme is wholly light or wholly dark and decides that itself.
enum ColorTheme: String, CaseIterable, Identifiable {
    case standard, paper, sky, mint, rose, midnight, forest, graphite, plum
    var id: String { rawValue }
    var label: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    struct Palette {
        var dark: Bool
        /// the strip the tabs and the formatting bar sit on
        var bar: Color
        /// the folder tree
        var panel: Color
        /// the note in the plain view
        var note: Color
        /// the page view: the desk and the page
        var desk: Color
        var page: Color
    }

    private static func c(_ hex: Int) -> Color {
        Color(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    var palette: Palette? {
        let c = ColorTheme.c
        switch self {
        case .standard: return nil
        case .paper: return Palette(dark: false, bar: c(0xEFE9DD), panel: c(0xF6F1E7), note: c(0xFFFDF8), desk: c(0xE9E1D1), page: c(0xFFFDF8))
        case .sky: return Palette(dark: false, bar: c(0xE3ECF6), panel: c(0xEDF3FA), note: c(0xFBFDFF), desk: c(0xD6E3F1), page: c(0xFFFFFF))
        case .mint: return Palette(dark: false, bar: c(0xE1EFE7), panel: c(0xEBF5EF), note: c(0xFAFEFB), desk: c(0xD3E7DC), page: c(0xFFFFFF))
        case .rose: return Palette(dark: false, bar: c(0xF5E6EA), panel: c(0xFAEFF2), note: c(0xFFFCFD), desk: c(0xEFD9DF), page: c(0xFFFFFF))
        case .midnight: return Palette(dark: true, bar: c(0x161D2B), panel: c(0x121826), note: c(0x0F1522), desk: c(0x0A0F19), page: c(0x182033))
        case .forest: return Palette(dark: true, bar: c(0x16241D), panel: c(0x111D17), note: c(0x0E1813), desk: c(0x0A120E), page: c(0x17271F))
        case .graphite: return Palette(dark: true, bar: c(0x252528), panel: c(0x1D1D20), note: c(0x18181A), desk: c(0x101012), page: c(0x242427))
        case .plum: return Palette(dark: true, bar: c(0x261B2C), panel: c(0x1F1625), note: c(0x1A1220), desk: c(0x120C17), page: c(0x291D31))
        }
    }
}

/// What the views use. Set by AppModel whenever the settings change; read on the main thread.
enum Theme {
    nonisolated(unsafe) static var accentNS: NSColor = Accent.yellow.nsColor
    static var accent: Color { Color(nsColor: accentNS) }
    /// The colour theme in force (nil = Standard).
    nonisolated(unsafe) static var palette: ColorTheme.Palette?

    @MainActor static func apply(_ s: AppSettings) {
        accentNS = (Accent(rawValue: s.accent) ?? .yellow).nsColor
        palette = (ColorTheme(rawValue: s.theme) ?? .standard).palette
    }

    /// Light or dark, as the theme decides; with the Standard theme, as the Look says (nil = follow the Mac).
    static func scheme(_ s: AppSettings) -> ColorScheme? {
        if let p = (ColorTheme(rawValue: s.theme) ?? .standard).palette { return p.dark ? .dark : .light }
        return s.look.colorScheme
    }

    /// A tab's colour: the sheet colours of the app's icon first.
    static func tab(_ name: String?) -> Color {
        switch name {
        case "pink": return Color(red: 0.976, green: 0.659, blue: 0.831)
        case "blue": return Color(red: 0.490, green: 0.827, blue: 0.988)
        case "green": return Color(red: 0.525, green: 0.937, blue: 0.675)
        case "orange": return Color(red: 0.992, green: 0.729, blue: 0.455)
        case "purple": return Color(red: 0.769, green: 0.710, blue: 0.992)
        case "teal": return Color(red: 0.369, green: 0.918, blue: 0.831)
        case "red": return Color(red: 0.988, green: 0.647, blue: 0.647)
        default: return Color(red: 0.992, green: 0.878, blue: 0.278)   // yellow
        }
    }
    /// Text on a tab (the tab colours are all light).
    static let tabText = Color(red: 0.12, green: 0.14, blue: 0.19)
}

/// The colour of a colour code, from how it is written: one of the accent colours by name ("blue"), or a colour of
/// the person's own as "#RRGGBB" (chosen in the Mac's colour window). Both get a brighter twin in the dark look.
enum CodeColor {
    /// The colour as chosen, the same in both looks (what the Mac's colour window is given to start from).
    static func base(_ color: String) -> NSColor {
        if let a = Accent(rawValue: color) { return a.base }
        let hex = color.hasPrefix("#") ? String(color.dropFirst()) : ""
        if hex.count == 6, let v = Int(hex, radix: 16) {
            return NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
        }
        return Accent.graphite.base
    }
    static func ns(_ color: String) -> NSColor { Accent.twinned(base(color)) }
    static func color(_ color: String) -> Color { Color(nsColor: ns(color)) }

    /// "#RRGGBB" for a colour picked in the Mac's colour window.
    static func hex(_ c: NSColor) -> String {
        guard let s = c.usingColorSpace(.sRGB) else { return ColorCode.fallbackColor }
        func part(_ v: CGFloat) -> Int { min(255, max(0, Int((v * 255).rounded()))) }
        return String(format: "#%02X%02X%02X", part(s.redComponent), part(s.greenComponent), part(s.blueComponent))
    }

    /// What the colour is called, for VoiceOver and the hints.
    static func label(_ color: String) -> String { Accent(rawValue: color)?.label ?? "A colour of your own" }

    /// A round swatch for a menu (menus draw symbols in one colour; a picture keeps its own).
    static func swatch(_ color: String, size: CGFloat = 12) -> NSImage {
        let ns = ns(color)
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            ns.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5)).fill()
            return true
        }
        image.isTemplate = false
        return image
    }
}

extension ColorCode {
    var tint: Color { CodeColor.color(color) }
}

extension Look {
    var colorScheme: ColorScheme? {
        switch self { case .system: return nil; case .light: return .light; case .dark: return .dark }
    }
    var label: String {
        switch self { case .system: return "Match the Mac"; case .light: return "Light"; case .dark: return "Dark" }
    }
}
