import UIKit

/// Apple Books-style Line Guide for the reading surface: one emphasized
/// reading line stays at full contrast while the paper gently veils the
/// surrounding text. Drag or tap the margin handle, or adjust it in VoiceOver.
///
/// The guide works on the reflowable block text the reader renders (TXT,
/// EPUB, and the extracted text of digital PDFs). It lives above the reading
/// surface and below the selection and playback controls.
final class LineGuideController: NSObject {
    private let dimView = UIView()
    private let dimLayer = CAShapeLayer()
    private let handle = LineGuideHandleView()
    private let outlineLayer = CAShapeLayer()
    private var lastMaskBounds = CGRect.null
    private var lastOutline = CGRect.null
    private weak var container: UIView?

    /// Vertical center of the emphasized line, as a fraction of the reading
    /// container height.
    private var bandFraction: CGFloat = 0.5
    private(set) var isEnabled = false

    private(set) var highlightedLine: CGRect?
    var paperColor = UIColor.systemBackground

    private static let veilOpacity: CGFloat = 0.28
    private static let fractionBounds = CGFloat(0.08)...CGFloat(0.92)

    var onMove: (() -> Void)?

    func install(in container: UIView) {
        self.container = container
        handle.controller = self

        dimLayer.fillRule = .evenOdd
        dimView.layer.addSublayer(dimLayer)
        outlineLayer.fillColor = UIColor.clear.cgColor
        outlineLayer.lineWidth = 1
        dimView.layer.addSublayer(outlineLayer)
        dimView.isUserInteractionEnabled = false
        dimView.translatesAutoresizingMaskIntoConstraints = false
        dimView.isHidden = true
        container.addSubview(dimView)

        handle.backgroundColor = .clear
        handle.translatesAutoresizingMaskIntoConstraints = false
        handle.isHidden = true
        handle.isAccessibilityElement = true
        handle.accessibilityLabel = "Guía de línea"
        handle.accessibilityTraits = .adjustable
        handle.accessibilityHint = "Desliza hacia arriba o abajo para mover la guía"
        handle.accessibilityValue = "Centro de la página"
        container.addSubview(handle)

        let center = handle.centerYAnchor.constraint(equalTo: container.topAnchor)
        handleCenterConstraint = center
        NSLayoutConstraint.activate([
            dimView.topAnchor.constraint(equalTo: container.topAnchor),
            dimView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            dimView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            dimView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            handle.trailingAnchor.constraint(equalTo: container.safeAreaLayoutGuide.trailingAnchor),
            handle.widthAnchor.constraint(equalToConstant: 44),
            handle.heightAnchor.constraint(equalToConstant: 44),
            center,
        ])
        dimView.layer.zPosition = 500
        handle.layer.zPosition = 501

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePanned(_:)))
        handle.addGestureRecognizer(pan)
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTapped(_:)))
        handle.addGestureRecognizer(tap)
    }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        if enabled {
            refresh()
        } else {
            hideGuide()
        }
    }

    /// Uses rendered text geometry in either display mode. Only visible
    /// text participates when the band falls in a gap between blocks.
    func refresh() {
        guard isEnabled, let container, container.bounds.height >= 44,
              let line = nearestLine(to: container.bounds.height * bandFraction, in: container)
        else {
            hideGuide()
            return
        }
        let bounds = container.bounds
        let band = CGRect(x: bounds.minX, y: line.rect.minY - 2, width: bounds.width, height: line.rect.height + 4)
            .intersection(bounds)
        let column = line.column.insetBy(dx: -5, dy: 0).intersection(bounds.insetBy(dx: 5, dy: 0))
        let outline = CGRect(x: column.minX, y: band.minY, width: column.width, height: band.height)
        let safe = container.safeAreaLayoutGuide.layoutFrame
        handle.touchWidth = container.effectiveUserInterfaceLayoutDirection == .rightToLeft
            ? line.column.minX - safe.minX : safe.maxX - line.column.maxX
        handle.isHidden = false
        dimView.isHidden = false
        updateMask(bounds: bounds, band: band, outline: outline, traits: container.traitCollection)
        highlightedLine = band
        positionHandle(at: min(bounds.maxY - 22, max(bounds.minY + 22, band.midY)))
        let percent = Int((band.midY / bounds.height * 100).rounded())
        handle.accessibilityValue = "A \(percent) por ciento de la página"
    }

    private func hideGuide() {
        highlightedLine = nil
        dimView.isHidden = true
        handle.isHidden = true
    }

    private func updateMask(bounds: CGRect, band: CGRect, outline: CGRect, traits: UITraitCollection) {
        let ink = UIColor.label.resolvedColor(with: traits)
        let fill = paperColor.resolvedColor(with: traits).withAlphaComponent(Self.veilOpacity).cgColor
        let stroke = ink.withAlphaComponent(0.36).cgColor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if dimLayer.fillColor != fill { dimLayer.fillColor = fill }
        if outlineLayer.strokeColor != stroke { outlineLayer.strokeColor = stroke }
        if lastMaskBounds != bounds || highlightedLine != band {
            lastMaskBounds = bounds
            dimLayer.frame = bounds
            outlineLayer.frame = bounds
            let path = CGMutablePath()
            path.addRect(bounds)
            path.addRect(band)
            dimLayer.path = path
        }
        if lastOutline != outline {
            lastOutline = outline
            outlineLayer.path = UIBezierPath(
                roundedRect: outline, cornerRadius: min(10, outline.height / 2)
            ).cgPath
        }
        CATransaction.commit()
        handle.markerColor = ink.withAlphaComponent(0.6)
    }

    private var handleCenterConstraint: NSLayoutConstraint?

    private func positionHandle(at y: CGFloat) {
        if handleCenterConstraint?.constant != y { handleCenterConstraint?.constant = y }
    }

    // MARK: - Text geometry

    private func nearestLine(to y: CGFloat, in container: UIView) -> (rect: CGRect, column: CGRect)? {
        var result: (rect: CGRect, column: CGRect)?
        var distance = CGFloat.greatestFiniteMagnitude
        Self.visitVisibleText(in: container) { text, visible in
            guard !text.text.isEmpty else { return false }
            let distanceToBlock = max(0, visible.minY - y, y - visible.maxY)
            guard distanceToBlock <= distance else { return false }
            let x = visible.minX + min(12, visible.width / 2)
            func caret(at sampleY: CGFloat) -> CGRect? {
                let point = text.convert(CGPoint(x: x, y: sampleY), from: container)
                guard let position = text.closestPosition(to: point) else { return nil }
                let rect = text.convert(text.caretRect(for: position), to: container)
                return rect.height > 1 ? rect : nil
            }

            let sampleY = min(visible.maxY - 0.5, max(visible.minY + 0.5, y))
            guard var line = caret(at: sampleY) else { return false }
            if line.midY < visible.minY || line.midY > visible.maxY {
                // A clipped first or last row may still be the closest
                // insertion point. Sample inward to reach the next row.
                let offset = line.midY < visible.minY ? line.height : -line.height
                guard let next = caret(at: sampleY + offset) else { return false }
                line = next
            }
            guard visible.minY <= line.midY, line.midY <= visible.maxY else { return false }
            let distanceToLine = abs(line.midY - y)
            guard distanceToLine < distance else { return false }
            result = (line, visible)
            distance = distanceToLine
            return distanceToLine < 0.5
        }
        return result
    }

    /// Traverse visible surfaces in front-to-back order, intersecting the
    /// viewport with each clipping ancestor (including scroll containers).
    private static func visitVisibleText(
        in container: UIView, visit: (BlockTextView, CGRect) -> Bool
    ) {
        func search(_ view: UIView, clip: CGRect) -> Bool {
            guard !view.isHidden, view.alpha > 0.01 else { return false }
            if let text = view as? BlockTextView {
                let visible = clip.intersection(text.convert(text.bounds, to: container))
                return visible.height >= 1 && visible.width >= 1 && visit(text, visible)
            }
            let visible = view.clipsToBounds ? clip.intersection(view.convert(view.bounds, to: container)) : clip
            guard !visible.isEmpty else { return false }
            for subview in view.subviews.reversed() {
                if search(subview, clip: visible) { return true }
            }
            return false
        }
        _ = search(container, clip: container.bounds)
    }

    /// The topmost readable text view at a point, excluding hidden surfaces
    /// and the offscreen sections of scroll views.
    static func textView(under point: CGPoint, in container: UIView) -> BlockTextView? {
        var result: BlockTextView?
        visitVisibleText(in: container) { text, visible in
            guard visible.contains(point) else { return false }
            result = text
            return true
        }
        return result
    }

    // MARK: - Gestures

    @objc private func handlePanned(_ gesture: UIPanGestureRecognizer) {
        guard let container else { return }
        let translation = gesture.translation(in: container)
        gesture.setTranslation(.zero, in: container)
        let delta = translation.y / max(1, container.bounds.height)
        bandFraction = min(Self.fractionBounds.upperBound, max(Self.fractionBounds.lowerBound, bandFraction + delta))
        refresh()
        if gesture.state == .ended { onMove?() }
    }

    @objc private func handleTapped(_ gesture: UITapGestureRecognizer) {
        guard let container else { return }
        let location = gesture.location(in: handle)
        let lineHeight = currentLineHeight
        let fractionStep = lineHeight / max(1, container.bounds.height)
        if location.y < handle.bounds.midY {
            bandFraction = max(Self.fractionBounds.lowerBound, bandFraction - fractionStep)
        } else {
            bandFraction = min(Self.fractionBounds.upperBound, bandFraction + fractionStep)
        }
        refresh()
    }

    private var currentLineHeight: CGFloat { highlightedLine.map { max(2, $0.height - 4) } ?? 24 }
}

// MARK: - Accessibility

/// Keeps the VoiceOver target at 44 pt. Direct touches are restricted to
/// the margin so scrolling and selection still work across the text column.
final class LineGuideHandleView: UIView {
    weak var controller: LineGuideController?
    var touchWidth: CGFloat = 0 {
        didSet {
            if oldValue != touchWidth { setNeedsLayout() }
        }
    }
    var markerColor: UIColor? {
        get { marker.backgroundColor }
        set { marker.backgroundColor = newValue }
    }
    private let marker = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        marker.layer.cornerRadius = 1.5
        marker.isUserInteractionEnabled = false
        addSubview(marker)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let room = min(touchWidth, bounds.width)
        marker.isHidden = room < 7
        let centerX = effectiveUserInterfaceLayoutDirection == .rightToLeft
            ? bounds.minX + room / 2 : bounds.maxX - room / 2
        marker.frame = CGRect(x: centerX - 1.5, y: bounds.midY - 7, width: 3, height: 14)
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard super.point(inside: point, with: event) else { return false }
        let distanceFromEdge = effectiveUserInterfaceLayoutDirection == .rightToLeft
            ? point.x - bounds.minX : bounds.maxX - point.x
        return distanceFromEdge < touchWidth
    }

    override func accessibilityIncrement() {
        controller?.moveByLines(-1)
    }

    override func accessibilityDecrement() {
        controller?.moveByLines(1)
    }
}

extension LineGuideController {
    /// Moves the emphasized line one line up or down; used by the handle's
    /// adjustable traits from VoiceOver.
    func moveByLines(_ count: Int) {
        guard let container else { return }
        let lineHeight = currentLineHeight
        let step = lineHeight / max(1, container.bounds.height) * CGFloat(count)
        bandFraction = min(Self.fractionBounds.upperBound, max(Self.fractionBounds.lowerBound, bandFraction + step))
        refresh()
        UIAccessibility.post(notification: .announcement, argument: handle.accessibilityValue ?? "")
    }
}
