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

// Presentation tokens shared by the UIKit interface.
extension MargenTheme {
    enum TabContent {
        static let canvas = adaptive(light: 0xF5F5F3, dark: 0x121212)
        static let surface = adaptive(light: 0xFFFFFF, dark: 0x252525)
        static let raisedSurface = adaptive(light: 0xECECE8, dark: 0x333333)
        static let inactiveHeatmapCell = adaptive(light: 0xECECE8, dark: 0x3D3D3D)
        static let text = adaptive(light: 0x101010, dark: 0xF4F4F2)
        static let secondaryText = adaptive(light: 0x52524D, dark: 0xB5B5B5)
        static let featured = adaptive(light: 0x101010, dark: 0x252525)
        static let importSurface = adaptive(light: 0xF1DDF4, dark: 0x392D3D)
        static let tabCapsule = adaptive(light: 0xEEECE8, dark: 0x232026)
        static let tabEdge = adaptive(light: 0xD5CFC6, dark: 0x55495A)
        static let selectedTab = adaptive(light: 0xFFFFFF, dark: 0x503D5B)
        static let contrastAction = adaptive(light: 0x101010, dark: 0xF4F4F2)
        static let onContrastAction = adaptive(light: 0xFFFFFF, dark: 0x101010)
        static let ink = color(0x101010)
        static let action = adaptive(light: 0x101010, dark: 0x333333)
        static let orange = color(0xFF771C)
        static let lavender = adaptive(light: 0xDDA9E7, dark: 0xC9A0D5)
        static let rose = adaptive(light: 0xF5CBF1, dark: 0xE8BCE1)
        static let peach = adaptive(light: 0xF6D6BB, dark: 0xE7BDA0)
        static let accentText = adaptive(light: 0x99390D, dark: 0xFF9F63)
        static let margin: CGFloat = 20
        static let radius: CGFloat = 24
        static let tileRadius: CGFloat = 22
        static let rowRadius: CGFloat = 18

        static func columnInset(for width: CGFloat) -> CGFloat {
            max(margin, (width - 600) / 2)
        }

        static func styleMark(_ view: UIImageView) {
            view.image = UIImage(systemName: "book.closed", withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold))
            view.tintColor = ink
            view.backgroundColor = orange
            view.contentMode = .center
            view.layer.cornerRadius = 11
            view.layer.cornerCurve = .continuous
            view.accessibilityElementsHidden = true
        }

        // Tokotype's Plus Jakarta Sans 2.7.1, bundled with its SIL OFL.
        static func unscaledFont(_ size: CGFloat, weight: UIFont.Weight) -> UIFont {
            let face: String
            switch weight {
            case .bold, .heavy, .black: face = "Bold"
            case .semibold: face = "SemiBold"
            case .medium: face = "Medium"
            default: face = "Regular"
            }
            return UIFont(name: "PlusJakartaSans-\(face)", size: size) ?? .systemFont(ofSize: size, weight: weight)
        }

        static func font(
            _ style: UIFont.TextStyle,
            weight: UIFont.Weight = .regular,
            pointSize: CGFloat? = nil,
            compatibleWith traits: UITraitCollection? = nil
        ) -> UIFont {
            let base = UIFontDescriptor.preferredFontDescriptor(
                withTextStyle: style,
                compatibleWith: UITraitCollection(preferredContentSizeCategory: .large)
            )
            return UIFontMetrics(forTextStyle: style).scaledFont(
                for: unscaledFont(pointSize ?? base.pointSize, weight: weight), compatibleWith: traits
            )
        }

        static func style(
            _ label: UILabel,
            as style: UIFont.TextStyle,
            weight: UIFont.Weight = .regular,
            pointSize: CGFloat? = nil
        ) {
            label.font = font(style, weight: weight, pointSize: pointSize)
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = 0
        }

        static func button(
            _ title: String,
            symbol: String,
            fill: UIColor,
            foreground: UIColor = ink,
            compact: Bool = false
        ) -> UIButton.Configuration {
            var configuration = UIButton.Configuration.filled()
            configuration.title = title
            configuration.image = UIImage(systemName: symbol)
            configuration.imagePlacement = .trailing
            configuration.imagePadding = Spacing.s
            configuration.titleAlignment = .leading
            configuration.titleLineBreakMode = .byWordWrapping
            configuration.baseForegroundColor = foreground
            configuration.baseBackgroundColor = fill
            configuration.background.cornerRadius = 18
            configuration.cornerStyle = compact ? .capsule : .fixed
            let verticalInset: CGFloat = compact ? 11 : 14
            configuration.contentInsets = NSDirectionalEdgeInsets(
                top: verticalInset, leading: 16, bottom: verticalInset, trailing: 16
            )
            configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var attributes = attributes
                attributes.font = font(.subheadline, weight: .semibold)
                return attributes
            }
            return configuration
        }

        fileprivate static func adaptive(light: UInt32, dark: UInt32) -> UIColor {
            UIColor { traits in
                color(traits.userInterfaceStyle == .dark ? dark : light)
            }
        }

        fileprivate static func color(_ hex: UInt32) -> UIColor {
            UIColor(
                red: CGFloat((hex >> 16) & 255) / 255,
                green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255,
                alpha: 1
            )
        }
    }
}

extension MargenTheme {
    /// Chrome and contextual surfaces. Document rendering owns its own palette and fonts.
    @MainActor
    enum Interface {
        typealias Palette = TabContent

        static let selection = Palette.adaptive(light: 0xF1DDF4, dark: 0x47344F)
        static let destructiveText = Palette.adaptive(light: 0xA12729, dark: 0xFFA5A2)
        static let warning = Palette.adaptive(light: 0xFAE4D1, dark: 0x472D23)
        static let player = Palette.color(0x1C1A20)
        static let playerSecondary = Palette.color(0xD1CAD5)

        static func card(_ view: UIView, fill: UIColor = Palette.surface, radius: CGFloat = Palette.rowRadius) {
            view.backgroundColor = fill
            view.layer.cornerRadius = radius
            view.layer.cornerCurve = .continuous
        }

        static func action(
            _ title: String,
            symbol: String? = nil,
            fill: UIColor = Palette.contrastAction,
            foreground: UIColor = Palette.onContrastAction
        ) -> UIButton.Configuration {
            var configuration = Palette.button(
                title, symbol: symbol ?? "", fill: fill, foreground: foreground, compact: true
            )
            configuration.image = symbol.flatMap { UIImage(systemName: $0) }
            configuration.imagePlacement = .leading
            return configuration
        }

        static func navigationAppearance(
            background: UIColor = Palette.canvas, foreground: UIColor = Palette.text, divider: UIColor = .clear
        ) -> UINavigationBarAppearance {
            let appearance = UINavigationBarAppearance()
            appearance.configureWithOpaqueBackground()
            appearance.backgroundColor = background
            appearance.shadowColor = divider
            appearance.titleTextAttributes = [
                .font: Palette.font(.subheadline, weight: .bold),
                .foregroundColor: foreground,
            ]
            let button = UIBarButtonItemAppearance(style: .plain)
            button.normal.titleTextAttributes = [
                .font: Palette.font(.subheadline, weight: .semibold),
                .foregroundColor: foreground,
            ]
            appearance.buttonAppearance = button
            appearance.doneButtonAppearance = button
            appearance.backButtonAppearance = button
            return appearance
        }

        static func styleNavigation(
            _ item: UINavigationItem, background: UIColor = Palette.canvas, foreground: UIColor = Palette.text,
            divider: UIColor = .clear
        ) {
            let appearance = navigationAppearance(background: background, foreground: foreground, divider: divider)
            item.standardAppearance = appearance
            item.scrollEdgeAppearance = appearance
            item.compactAppearance = appearance
        }

        static func emptyState(title: String, detail: String, symbol: String) -> UIView {
            let icon = UIImageView(image: UIImage(
                systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(textStyle: .title2)
            ))
            icon.tintColor = Palette.accentText
            icon.accessibilityElementsHidden = true
            let heading = UILabel()
            Palette.style(heading, as: .headline, weight: .bold)
            heading.textAlignment = .center
            heading.text = title
            heading.textColor = Palette.text
            let message = UILabel()
            Palette.style(message, as: .subheadline)
            message.textAlignment = .center
            message.text = detail
            message.textColor = Palette.secondaryText
            let content = UIStackView(arrangedSubviews: [icon, heading, message])
            content.axis = .vertical
            content.alignment = .center
            content.spacing = 10
            content.translatesAutoresizingMaskIntoConstraints = false
            let container = UIView()
            container.addSubview(content)
            NSLayoutConstraint.activate([
                content.centerXAnchor.constraint(equalTo: container.centerXAnchor),
                content.centerYAnchor.constraint(equalTo: container.centerYAnchor),
                content.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 28),
                content.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -28),
                content.widthAnchor.constraint(lessThanOrEqualToConstant: 360),
            ])
            return container
        }
    }
}

extension MargenTheme {
    /// Reading Companion chrome. ReaderSettings supplies the document's paper
    /// and ink independently of this palette.
    @MainActor
    enum Companion {
        typealias Typography = TabContent

        static let canvas = Typography.adaptive(light: 0xFFFBF3, dark: 0x21172B)
        static let surface = Typography.adaptive(light: 0xFFFFFF, dark: 0x2C2037)
        static let inset = Typography.adaptive(light: 0xF4EDE4, dark: 0x362942)
        static let text = Typography.adaptive(light: 0x2E163A, dark: 0xFFF1E4)
        static let muted = Typography.adaptive(light: 0x66506F, dark: 0xD2BDDA)
        static let lilac = Typography.adaptive(light: 0xECDFF4, dark: 0x3A2947)
        static let marker = Typography.adaptive(light: 0xF5BD68, dark: 0xF4BD7E)
        static let ink = Typography.color(0x2E163A)
        static let olive = Typography.adaptive(light: 0x676133, dark: 0xDFD199)
        static let journal = Typography.adaptive(light: 0xF1EEDC, dark: 0x342F29)
        static let rule = Typography.adaptive(light: 0xD9C8DB, dark: 0x665170)
        static let inactiveDay = Typography.adaptive(light: 0xDDD8BF, dark: 0x544F42)
        static let tabMaterial = Typography.adaptive(light: 0xF6ECF5, dark: 0x31223E)
        static let tabSelection = Typography.adaptive(light: 0xE8D3F1, dark: 0x574064)
        static let formatPDF = Typography.adaptive(light: 0xEAE7CF, dark: 0x463D30)
        static let formatTXT = Typography.adaptive(light: 0xF9E8CF, dark: 0x523525)
        static let marginal = Typography.adaptive(light: 0x745080, dark: 0xDAC1E8)
        static let selection = Typography.adaptive(light: 0xECDFF4, dark: 0x483456)
        static let successFill = Typography.adaptive(light: 0xE8EBD9, dark: 0x303B30)
        static let successText = Typography.adaptive(light: 0x405231, dark: 0xCBDFC1)
        static let warningFill = Typography.adaptive(light: 0xF8E8CB, dark: 0x493326)
        static let warningText = Typography.adaptive(light: 0x764515, dark: 0xFFD9A7)
        static let errorFill = Typography.adaptive(light: 0xF6E1E2, dark: 0x4D293A)
        static let destructiveText = Typography.adaptive(light: 0x90253A, dark: 0xFFBAC5)
        static let disabledFill = Typography.adaptive(light: 0xEDE6DE, dark: 0x372C40)
        static let disabledText = Typography.adaptive(light: 0x695B69, dark: 0xBCAABC)
        static let transport = Typography.color(0x2E163A)
        static let transportText = Typography.color(0xFFF1E4)
        static let transportDetail = Typography.color(0xECDFF4)

        static func displaySectionTitle(_ title: String) -> String {
            title == title.uppercased() && title != title.lowercased() ? title.capitalized : title
        }

        static func primary(_ title: String, symbol: String = "arrow.right") -> UIButton.Configuration {
            Typography.button(title, symbol: symbol, fill: marker, foreground: ink)
        }

        static func action(
            _ title: String, symbol: String? = nil, fill: UIColor? = nil, foreground: UIColor? = nil
        ) -> UIButton.Configuration {
            Interface.action(title, symbol: symbol, fill: fill ?? marker, foreground: foreground ?? ink)
        }

        static func styleNavigation(_ item: UINavigationItem) {
            Interface.styleNavigation(item, background: canvas, foreground: text)
        }

        static func link(_ title: String, symbol: String? = nil) -> UIButton.Configuration {
            var configuration = UIButton.Configuration.plain()
            configuration.title = title
            configuration.image = symbol.flatMap { UIImage(systemName: $0) }
            configuration.imagePlacement = .leading
            configuration.imagePadding = 6
            configuration.baseForegroundColor = text
            configuration.titleLineBreakMode = .byWordWrapping
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 9, leading: 4, bottom: 9, trailing: 4)
            configuration.titleTextAttributesTransformer = .init { attributes in
                var result = attributes
                result.font = Typography.font(.footnote, weight: .semibold)
                return result
            }
            return configuration
        }

        static func margi() -> UIImageView {
            let art = UIImageView(image: UIImage(named: "MargiPresentation"))
            art.contentMode = .scaleAspectFit
            art.isAccessibilityElement = false
            art.accessibilityElementsHidden = true
            return art
        }

        static func divider() -> UIView {
            let line = UIView()
            line.backgroundColor = rule
            line.heightAnchor.constraint(equalToConstant: 1).isActive = true
            line.isAccessibilityElement = false
            return line
        }
    }
}
