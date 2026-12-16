import Foundation
import UIKit

/// Reader appearance and movement preferences, persisted locally in
/// `UserDefaults` and restored on reopen. Changing font or mode never moves
/// the reading anchor: the reader recomposes around the saved block.
struct ReaderSettings: Equatable {
    enum FontChoice: String, CaseIterable {
        case serif
        case sans

        var displayName: String {
            switch self {
            case .serif: "Serif"
            case .sans: "Sans"
            }
        }
    }

    /// Relative text size applied on top of the current Dynamic Type size, so
    /// the reader's own size control and the system setting keep working
    /// together.
    enum TextSize: String, CaseIterable {
        case small
        case medium
        case large
        case extraLarge

        var scale: CGFloat {
            switch self {
            case .small: 0.9
            case .medium: 1.0
            case .large: 1.15
            case .extraLarge: 1.3
            }
        }

        var displayName: String {
            switch self {
            case .small: "Pequeño"
            case .medium: "Medio"
            case .large: "Grande"
            case .extraLarge: "Muy grande"
            }
        }
    }

    enum Spacing: String, CaseIterable {
        case compact
        case regular
        case relaxed

        var lineSpacing: CGFloat {
            switch self {
            case .compact: 3
            case .regular: 5
            case .relaxed: 9
            }
        }

        var displayName: String {
            switch self {
            case .compact: "Compacto"
            case .regular: "Normal"
            case .relaxed: "Amplio"
            }
        }
    }

    enum Margins: String, CaseIterable {
        case narrow
        case regular
        case wide

        var inset: CGFloat {
            switch self {
            case .narrow: 16
            case .regular: 26
            case .wide: 38
            }
        }

        var displayName: String {
            switch self {
            case .narrow: "Estrechos"
            case .regular: "Normales"
            case .wide: "Anchos"
            }
        }
    }

    enum Theme: String, CaseIterable {
        case system
        case light
        case dark
        case sepia

        var displayName: String {
            switch self {
            case .system: "Sistema"
            case .light: "Claro"
            case .dark: "Oscuro"
            case .sepia: "Sepia"
            }
        }
    }

    /// Page-turn styles the paging-scroll-view renderer can provide without
    /// replacing the page layout. Reduce Motion still disables animation.
    enum PageTurn: String, CaseIterable {
        case slide
        case curl
        case fade
        case none

        var displayName: String {
            switch self {
            case .slide: "Deslizar"
            case .curl: "Curl"
            case .fade: "Desvanecer"
            case .none: "Sin animación"
            }
        }
    }

    var fontChoice: FontChoice = .serif
    var textSize: TextSize = .medium
    var spacing: Spacing = .regular
    var margins: Margins = .regular
    var theme: Theme = .system
    var pageTurn: PageTurn = .slide
    /// One emphasized reading line with dimmed surroundings (Apple Books
    /// Line Guide behavior). Off by default.
    var lineGuideEnabled = false

    static func load(defaults: UserDefaults = .standard) -> ReaderSettings {
        var settings = ReaderSettings()
        if let raw = defaults.string(forKey: key("readerFontChoice")),
           let value = FontChoice(rawValue: raw) {
            settings.fontChoice = value
        }
        if let raw = defaults.string(forKey: key("readerTextSize")),
           let value = TextSize(rawValue: raw) {
            settings.textSize = value
        }
        if let raw = defaults.string(forKey: key("readerSpacing")),
           let value = Spacing(rawValue: raw) {
            settings.spacing = value
        }
        if let raw = defaults.string(forKey: key("readerMargins")),
           let value = Margins(rawValue: raw) {
            settings.margins = value
        }
        if let raw = defaults.string(forKey: key("readerTheme")),
           let value = Theme(rawValue: raw) {
            settings.theme = value
        }
        if let raw = defaults.string(forKey: key("readerPageTurn")),
           let value = PageTurn(rawValue: raw) {
            settings.pageTurn = value
        }
        if defaults.object(forKey: key("readerLineGuide")) != nil {
            settings.lineGuideEnabled = defaults.bool(forKey: key("readerLineGuide"))
        }
        return settings
    }

    /// Cached read for hot render paths (every word highlight re-renders the
    /// block text). Invalidated on every save, so UI changes apply at once.
    private static var cached: ReaderSettings?

    static func current(defaults: UserDefaults = .standard) -> ReaderSettings {
        if let cached { return cached }
        let settings = load(defaults: defaults)
        cached = settings
        return settings
    }

    func save(defaults: UserDefaults = .standard) {
        defaults.set(fontChoice.rawValue, forKey: Self.key("readerFontChoice"))
        defaults.set(textSize.rawValue, forKey: Self.key("readerTextSize"))
        defaults.set(spacing.rawValue, forKey: Self.key("readerSpacing"))
        defaults.set(margins.rawValue, forKey: Self.key("readerMargins"))
        defaults.set(theme.rawValue, forKey: Self.key("readerTheme"))
        defaults.set(pageTurn.rawValue, forKey: Self.key("readerPageTurn"))
        defaults.set(lineGuideEnabled, forKey: Self.key("readerLineGuide"))
        Self.cached = self
    }

    private static func key(_ name: String) -> String { name }

    /// The interface style the reader view forces for its own subtree. Sepia
    /// keeps light content so the label color stays readable on the paper
    /// tone.
    var interfaceStyle: UIUserInterfaceStyle {
        switch theme {
        case .system: return .unspecified
        case .light, .sepia: return .light
        case .dark: return .dark
        }
    }

    /// Paper tint for the sepia theme; nil for the others, which keep the
    /// system background.
    var backgroundOverride: UIColor? {
        theme == .sepia ? UIColor(red: 0.965, green: 0.937, blue: 0.855, alpha: 1) : nil
    }

    /// Reduce Motion always wins over an animated page turn.
    var effectivePageTurn: PageTurn {
        UIAccessibility.isReduceMotionEnabled ? .none : pageTurn
    }
}
