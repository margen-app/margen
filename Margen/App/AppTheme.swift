import UIKit

/// Single shared owner of Margen's custom dynamic color roles and the spacing
/// scale. Everything else in the app uses native semantic system colors, which
/// already adapt to Dark Mode and increased contrast.
///
/// The accent is a restrained terracotta. Each variant keeps a readable pair
/// with the label the system draws on it (light: white at about 6:1, dark: the
/// dark label the system picks at about 7:1) and stays visible in grayscale.
enum MargenTheme {
    static let accent = UIColor { traits in
        let dark = traits.userInterfaceStyle == .dark
        let highContrast = traits.accessibilityContrast == .high
        switch (dark, highContrast) {
        case (false, false): // #9E4A2A
            return UIColor(red: 0.620, green: 0.290, blue: 0.165, alpha: 1)
        case (false, true): // #7D3A1F
            return UIColor(red: 0.490, green: 0.227, blue: 0.122, alpha: 1)
        case (true, false): // #D98A66
            return UIColor(red: 0.851, green: 0.541, blue: 0.400, alpha: 1)
        case (true, true): // #E8A682
            return UIColor(red: 0.910, green: 0.651, blue: 0.510, alpha: 1)
        }
    }

    /// Warm reading canvas. Applied only where long-form reading benefits from
    /// a quieter paper tone; dark mode stays near the system background.
    static let paper = UIColor { traits in
        let dark = traits.userInterfaceStyle == .dark
        let highContrast = traits.accessibilityContrast == .high
        switch (dark, highContrast) {
        case (false, false): // #FAF6EF
            return UIColor(red: 0.980, green: 0.965, blue: 0.937, alpha: 1)
        case (false, true): // #FFFCF7
            return UIColor(red: 1.000, green: 0.988, blue: 0.969, alpha: 1)
        case (true, false): // #1E1A16
            return UIColor(red: 0.118, green: 0.102, blue: 0.086, alpha: 1)
        case (true, true): // #120F0C
            return UIColor(red: 0.071, green: 0.059, blue: 0.047, alpha: 1)
        }
    }

    /// Shared 4 / 8 / 12 / 16 / 24 / 32 pt spacing scale.
    enum Spacing {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }

    /// Consistent phone content margin for the tab roots.
    static let contentMargin: CGFloat = 16

    /// One radius for card-like surfaces already rounded in the app.
    static let cardRadius: CGFloat = 12

    /// The serif reading face at the given Dynamic Type style. Mirrors the
    /// SwiftUI `.system(_:design:)` fonts the reader used before the UIKit
    /// migration; `ReaderPageLayout.uiFont(for:)` shares the same descriptor
    /// path for pagination estimates.
    static func serif(_ style: UIFont.TextStyle, weight: UIFont.Weight = .regular) -> UIFont {
        let base = UIFont.preferredFont(forTextStyle: style)
        guard let descriptor = base.fontDescriptor
            .withDesign(.serif)?
            .addingAttributes([
                .traits: [UIFontDescriptor.TraitKey.weight: weight],
            ])
        else { return base }
        let font = UIFont(descriptor: descriptor, size: base.pointSize)
        return UIFontMetrics(forTextStyle: style).scaledFont(for: font)
    }

    /// The system sans face at a given weight, scaled with Dynamic Type.
    static func sans(_ style: UIFont.TextStyle, weight: UIFont.Weight = .regular) -> UIFont {
        let base = UIFont.preferredFont(forTextStyle: style)
        guard weight != .regular else { return base }
        let descriptor = base.fontDescriptor.addingAttributes([
            .traits: [UIFontDescriptor.TraitKey.weight: weight],
        ])
        return UIFontMetrics(forTextStyle: style).scaledFont(
            for: UIFont(descriptor: descriptor, size: base.pointSize)
        )
    }

    /// One-off sizes that SwiftUI expressed with `.system(size:)` fonts.
    static func fixed(_ size: CGFloat, weight: UIFont.Weight = .regular) -> UIFont {
        UIFont.systemFont(ofSize: UIFontMetrics.default.scaledValue(for: size), weight: weight)
    }
}
