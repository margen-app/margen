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
    /// Neutral dark chrome and semantic accents for Reading Companion.
    enum Obsidian {
        static let canvas: UInt32 = 0x000000
        static let alternate: UInt32 = 0x101010
        static let surface: UInt32 = 0x1C1C1E
        static let elevated: UInt32 = 0x29292B
        static let secondarySurface: UInt32 = 0x343436
        static let separator: UInt32 = 0x38383A
        static let strongOutline: UInt32 = 0x88878A
        static let text: UInt32 = 0xF5F3EF
        static let secondaryText: UInt32 = 0xB5B2AE
        static let tertiaryText: UInt32 = 0x8E8E93
        static let higherContrastText: UInt32 = 0xD4D0CA
        static let amber: UInt32 = 0xF6BD68
        static let lavender: UInt32 = 0xC7A9E8
        static let olive: UInt32 = 0xA8B38B
        static let peach: UInt32 = 0xE7B29A
        static let orange: UInt32 = 0xFF8A35
        static let error: UInt32 = 0xFFA5A2
    }

    enum TabContent {
        static let canvas = adaptive(light: 0xFFFAF1, dark: Obsidian.canvas, highLight: 0xFFFCF7)
        static let surface = adaptive(light: 0xFBF3E8, dark: Obsidian.surface)
        static let raisedSurface = adaptive(light: 0xECECE8, dark: Obsidian.elevated)
        static let inactiveHeatmapCell = adaptive(light: 0xECECE8, dark: Obsidian.secondarySurface)
        static let text = adaptive(light: 0x101010, dark: Obsidian.text, highDark: 0xFFFFFF)
        static let secondaryText = adaptive(light: 0x52524D, dark: Obsidian.secondaryText, highLight: 0x3B3B37, highDark: Obsidian.higherContrastText)
        static let featured = adaptive(light: 0x101010, dark: Obsidian.surface)
        static let importSurface = adaptive(light: 0xEFE2F4, dark: 0x292331)
        static let tabCapsule = adaptive(light: 0xEEECE8, dark: Obsidian.elevated)
        static let tabEdge = adaptive(light: 0xD5CFC6, dark: Obsidian.separator, highLight: 0x767272, highDark: Obsidian.strongOutline)
        static let selectedTab = adaptive(light: 0xFFFFFF, dark: Obsidian.secondarySurface)
        static let contrastAction = adaptive(light: 0x101010, dark: Obsidian.text)
        static let onContrastAction = adaptive(light: 0xFFFFFF, dark: 0x101010)
        static let ink = color(0x101010)
        static let action = adaptive(light: 0x101010, dark: Obsidian.elevated)
        static let orange = adaptive(light: 0xFF771C, dark: Obsidian.orange)
        static let lavender = adaptive(light: 0xDDA9E7, dark: Obsidian.lavender)
        static let rose = adaptive(light: 0xF5CBF1, dark: 0xE8BCE1)
        static let peach = adaptive(light: 0xF6D6BB, dark: Obsidian.peach)
        static let accentText = adaptive(light: 0x99390D, dark: Obsidian.orange, highDark: Obsidian.amber)
        static let margin: CGFloat = 20
        static let radius: CGFloat = 24
        static let tileRadius: CGFloat = 22
        static let rowRadius: CGFloat = 18

        static func columnInset(for width: CGFloat) -> CGFloat {
            max(margin, (width - 600) / 2)
        }

        static func styleMark(_ view: UIImageView) {
            view.image = UIImage(named: "MargiCompact") ?? UIImage(named: "MargiPresentation")
            view.backgroundColor = .clear
            view.contentMode = .scaleAspectFit
            view.layer.cornerRadius = 0
            view.isAccessibilityElement = false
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

        fileprivate static func adaptive(
            light: UInt32, dark: UInt32, highLight: UInt32? = nil, highDark: UInt32? = nil
        ) -> UIColor {
            UIColor { traits in
                let high = traits.accessibilityContrast == .high
                if traits.userInterfaceStyle == .dark { return color(high ? highDark ?? dark : dark) }
                return color(high ? highLight ?? light : light)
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

@MainActor
enum MargenMotion {
    static let confirmation: TimeInterval = 0.16
    static let context: TimeInterval = 0.24

    static func permitsAnimation(in view: UIView) -> Bool {
        view.window != nil && UIApplication.shared.applicationState == .active
            && !UIAccessibility.isReduceMotionEnabled
    }

    static func reveal(_ view: UIView, from alpha: CGFloat = 0.7, duration: TimeInterval = context) {
        guard permitsAnimation(in: view) else { return }
        view.alpha = alpha
        UIView.animate(withDuration: duration, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            view.alpha = 1
        }
    }
}

extension MargenTheme {
    /// Chrome and contextual surfaces. Document rendering owns its own palette and fonts.
    @MainActor
    enum Interface {
        typealias Palette = TabContent

        static let selection = Palette.adaptive(light: 0xF1DDF4, dark: 0x352E3C)
        static let destructiveText = Palette.adaptive(light: 0xA12729, dark: Obsidian.error)
        static let warning = Palette.adaptive(light: 0xFAE4D1, dark: 0x32291F)
        static let player = Palette.color(Obsidian.surface)
        static let playerSecondary = Palette.color(Obsidian.secondaryText)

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
            if #available(iOS 26, *) {
                item.standardAppearance = nil
                item.scrollEdgeAppearance = nil
                item.compactAppearance = nil
                return
            }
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

        static let canvas = Typography.adaptive(light: 0xFFFBF3, dark: Obsidian.canvas)
        static let surface = Typography.adaptive(light: 0xFFFFFF, dark: Obsidian.surface)
        static let inset = Typography.adaptive(light: 0xF4EDE4, dark: Obsidian.alternate)
        static let elevated = Typography.adaptive(light: 0xF7F2EB, dark: Obsidian.elevated)
        static let text = Typography.adaptive(light: 0x262120, dark: Obsidian.text, highDark: 0xFFFFFF)
        static let muted = Typography.adaptive(light: 0x62564E, dark: Obsidian.secondaryText, highLight: 0x4D4139, highDark: Obsidian.higherContrastText)
        static let tertiary = Typography.adaptive(light: 0x706674, dark: Obsidian.tertiaryText, highLight: 0x554B58, highDark: Obsidian.secondaryText)
        static let lilac = Typography.adaptive(light: 0xECDFF4, dark: Obsidian.elevated)
        static let marker = Typography.adaptive(light: 0xF5BD68, dark: Obsidian.amber)
        static let ink = Typography.color(0x2E163A)
        static let olive = Typography.adaptive(light: 0x676133, dark: Obsidian.olive, highDark: 0xCDDAAD)
        static let journal = Typography.adaptive(light: 0xF1EEDC, dark: Obsidian.surface)
        static let rule = Typography.adaptive(light: 0xD9C8DB, dark: Obsidian.separator, highLight: 0x767272, highDark: Obsidian.strongOutline)
        static let outline = Typography.adaptive(light: 0x918498, dark: Obsidian.strongOutline, highLight: 0x6C606F, highDark: Obsidian.higherContrastText)
        static let inactiveDay = Typography.adaptive(light: 0xDDD8BF, dark: Obsidian.secondarySurface)
        static let tabMaterial = Typography.adaptive(light: 0xFFF8EB, dark: Obsidian.surface)
        static let tabSelection = Typography.adaptive(light: 0xECE2D5, dark: Obsidian.elevated, highDark: 0x48484A)
        static let navigationAccent = Typography.adaptive(light: 0x754515, dark: Obsidian.amber, highLight: 0x55300B, highDark: 0xFFD692)
        static let ritual = Typography.adaptive(light: 0xF5DDC4, dark: 0x30241E)
        static let ritualShade = Typography.adaptive(light: 0xE9BEAA, dark: 0x483025)
        static let ritualText = Typography.adaptive(light: 0x36251E, dark: 0xFFF0E3, highDark: 0xFFFFFF)
        static let ritualDetail = Typography.adaptive(light: 0x68411F, dark: 0xFFD4A1, highLight: 0x55300B)
        static let learningFill = Typography.adaptive(light: 0xEEE1F6, dark: 0x2D2634)
        static let learningText = Typography.adaptive(light: 0x4C2A63, dark: 0xEEDAFC, highDark: 0xFFF1FF)
        static let formatPDF = Typography.adaptive(light: 0xEAE7CF, dark: 0x2C3025)
        static let formatTXT = Typography.adaptive(light: 0xF9E8CF, dark: 0x302622)
        static let marginal = Typography.adaptive(light: 0x745080, dark: Obsidian.lavender, highLight: 0x553762, highDark: 0xE0CEF1)
        static let selection = Typography.adaptive(light: 0xECDFF4, dark: 0x352E3C)
        static let successFill = Typography.adaptive(light: 0xE8EBD9, dark: 0x262A21)
        static let successText = Typography.adaptive(light: 0x405231, dark: Obsidian.olive, highDark: 0xCDDAAD)
        static let warningFill = Typography.adaptive(light: 0xF8E8CB, dark: 0x32291F)
        static let warningText = Typography.adaptive(light: 0x764515, dark: 0xFFD4A0)
        static let errorFill = Typography.adaptive(light: 0xF6E1E2, dark: 0x342426)
        static let destructiveText = Typography.adaptive(light: 0x90253A, dark: Obsidian.error, highDark: 0xFFD0CE)
        static let disabledFill = Typography.adaptive(light: 0xEDE6DE, dark: Obsidian.elevated)
        static let disabledText = Typography.adaptive(light: 0x695B69, dark: Obsidian.secondaryText)
        static let transport = Typography.color(Obsidian.surface)
        static let transportText = Typography.adaptive(light: Obsidian.text, dark: Obsidian.text, highLight: 0xFFFFFF, highDark: 0xFFFFFF)
        static let transportDetail = Typography.adaptive(light: Obsidian.secondaryText, dark: Obsidian.secondaryText, highLight: Obsidian.higherContrastText, highDark: Obsidian.higherContrastText)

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


/// The horizontal arrangement is visible in Interface Builder. It adapts to
/// a narrow column or accessibility type at runtime.
final class StoryboardMargiStack: UIStackView {
    override func layoutSubviews() {
        let available = superview?.bounds.width ?? bounds.width
        let vertical = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
            || (available > 0 && available < 264)
        let desiredAxis: NSLayoutConstraint.Axis = vertical ? .vertical : .horizontal
        let desiredAlignment: UIStackView.Alignment = vertical ? .leading : .center
        if axis != desiredAxis { axis = desiredAxis }
        if alignment != desiredAlignment { alignment = desiredAlignment }
        super.layoutSubviews()
    }
}

extension UIImageView {
    /// Replace the editor's original artwork with the animated runtime view.
    func mountMargi(_ context: MargiContext) {
        image = nil
        accessibilityElementsHidden = true
        let artwork = MargiView(context: context)
        artwork.accessibilityIdentifier = "Margi.Escena"
        artwork.translatesAutoresizingMaskIntoConstraints = false
        addSubview(artwork)
        NSLayoutConstraint.activate([
            artwork.topAnchor.constraint(equalTo: topAnchor),
            artwork.bottomAnchor.constraint(equalTo: bottomAnchor),
            artwork.leadingAnchor.constraint(equalTo: leadingAnchor),
            artwork.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }
}
