import UIKit

/// Apple Books-style Line Guide for the reading surface: one emphasized
/// reading line stays bright while the rest of the page dims. The guide moves
/// by touch (drag the strip, tap its upper or lower half) and by VoiceOver
/// (adjustable element), and it never blocks text selection because only the
/// thin guide strip captures touches.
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
    private var lastHole = CGRect.null
    private var lastOutline = CGRect.null
    private weak var container: UIView?

    /// Vertical center of the emphasized line, as a fraction of the reading
    /// container height.
    private var bandFraction: CGFloat = 0.5
    private(set) var isEnabled = false

    static let dimAlpha: CGFloat = 0.45
    private static let fractionBounds = CGFloat(0.08)...CGFloat(0.92)

    var onMove: (() -> Void)?

    func install(in container: UIView) {
        self.container = container
        handle.controller = self

        dimLayer.fillRule = .evenOdd
        dimLayer.fillColor = UIColor.black.withAlphaComponent(Self.dimAlpha).cgColor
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
        handle.accessibilityValue = "Centro de la página"
        container.addSubview(handle)

        let center = handle.centerYAnchor.constraint(equalTo: container.topAnchor)
        handleCenterConstraint = center
        NSLayoutConstraint.activate([
            dimView.topAnchor.constraint(equalTo: container.topAnchor),
            dimView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            dimView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            dimView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            handle.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            handle.trailingAnchor.constraint(equalTo: container.trailingAnchor),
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
        dimView.isHidden = !enabled
        handle.isHidden = !enabled
        if enabled { refresh() }
    }

    /// Recomputes the emphasized line from the text under the current band
    /// position. Cheap enough to call on every layout or scroll change.
    func refresh() {
        guard isEnabled, let container, container.bounds.height > 120 else { return }
        let point = CGPoint(
            x: container.bounds.midX,
            y: container.bounds.height * bandFraction
        )
        if let (lineRect, _) = lineRect(at: point, in: container) {
            // The hole covers the emphasized line plus a little breathing
            // room; the guide hairlines frame it across the page.
            let pad = max(2, lineRect.height * 0.35)
            let hole = CGRect(
                x: 0,
                y: lineRect.midY - lineRect.height / 2 - pad,
                width: container.bounds.width,
                height: lineRect.height + 2 * pad
            )
            updateMask(bounds: container.bounds, hole: hole, outline: hole, traits: container.traitCollection)
            positionHandle(at: hole.midY)
            handle.accessibilityValue = accessibilityPosition(in: container)
        } else {
            let strip = CGRect(x: 0, y: point.y - 22, width: container.bounds.width, height: 44)
            updateMask(bounds: container.bounds, hole: .zero, outline: strip, traits: container.traitCollection)
            positionHandle(at: point.y)
        }
    }

    private func updateMask(bounds: CGRect, hole: CGRect, outline: CGRect, traits: UITraitCollection) {
        let color = MargenTheme.TabContent.accentText.resolvedColor(with: traits).withAlphaComponent(0.72).cgColor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if outlineLayer.strokeColor != color { outlineLayer.strokeColor = color }
        if lastMaskBounds != bounds || lastHole != hole {
            lastMaskBounds = bounds
            lastHole = hole
            dimLayer.frame = bounds
            outlineLayer.frame = bounds
            dimLayer.path = holePath(over: bounds, hole: hole)
        }
        if lastOutline != outline {
            lastOutline = outline
            outlineLayer.path = UIBezierPath(
                roundedRect: outline.insetBy(dx: 7, dy: 0), cornerRadius: min(12, outline.height / 2)
            ).cgPath
        }
        CATransaction.commit()
    }

    private var handleCenterConstraint: NSLayoutConstraint?

    private func accessibilityPosition(in container: UIView) -> String {
        let percent = Int((bandFraction * 100).rounded())
        return "A \(percent) por ciento de la página"
    }

    private func holePath(over bounds: CGRect, hole: CGRect) -> CGPath {
        let path = CGMutablePath()
        path.addRect(bounds)
        if !hole.isEmpty {
            path.addRect(hole)
        }
        return path
    }

    private func positionHandle(at y: CGFloat) {
        if handleCenterConstraint?.constant != y { handleCenterConstraint?.constant = y }
    }

    // MARK: - Text geometry

    private func lineRect(at point: CGPoint, in container: UIView) -> (rect: CGRect, view: BlockTextView)? {
        guard let textView = Self.textView(under: point, in: container) else { return nil }
        let local = textView.convert(point, from: container)
        guard let position = textView.closestPosition(to: local) else { return nil }
        let caret = textView.caretRect(for: position)
        let rect = textView.convert(caret, to: container)
        guard rect.height > 1 else { return nil }
        return (rect, textView)
    }

    /// The topmost readable text view whose frame contains the point,
    /// searched in view order so the active surface wins. A candidate whose
    /// view or any ancestor between it and the container is hidden or
    /// transparent is rejected: the inactive reader mode stays in the
    /// hierarchy (the paged surface while scrolling and vice versa), and its
    /// offscreen rows must never win the hit test.
    static func textView(under point: CGPoint, in container: UIView) -> BlockTextView? {
        func nearest(in view: UIView) -> BlockTextView? {
            guard !view.isHidden, view.alpha > 0.01 else { return nil }
            for subview in view.subviews.reversed() {
                if let match = nearest(in: subview) { return match }
            }
            guard let textView = view as? BlockTextView,
                  textView.convert(textView.bounds, to: container).contains(point) else { return nil }
            return textView
        }
        return nearest(in: container)
    }

    /// True when the view and every ancestor between it and `container`
    /// (exclusive) is visible: not hidden and not transparent.
    static func isVisible(_ view: UIView, upTo container: UIView) -> Bool {
        var current: UIView? = view
        while let node = current, node !== container {
            guard !node.isHidden, node.alpha > 0.01 else { return false }
            current = node.superview
        }
        return true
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
        let lineHeight = currentLineHeight(in: container)
        let fractionStep = lineHeight / max(1, container.bounds.height)
        if location.y < handle.bounds.midY {
            bandFraction = max(Self.fractionBounds.lowerBound, bandFraction - fractionStep)
        } else {
            bandFraction = min(Self.fractionBounds.upperBound, bandFraction + fractionStep)
        }
        refresh()
    }

    private func currentLineHeight(in container: UIView) -> CGFloat {
        let point = CGPoint(x: container.bounds.midX, y: container.bounds.height * bandFraction)
        return lineRect(at: point, in: container)?.rect.height ?? 24
    }
}

// MARK: - Accessibility

/// The guide strip exposes itself to VoiceOver as an adjustable element, so
/// the emphasized reading line can be moved without sight.
final class LineGuideHandleView: UIView {
    weak var controller: LineGuideController?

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
        let lineHeight = currentLineHeight(in: container)
        let step = lineHeight / max(1, container.bounds.height) * CGFloat(count)
        bandFraction = min(Self.fractionBounds.upperBound, max(Self.fractionBounds.lowerBound, bandFraction + step))
        refresh()
        UIAccessibility.post(notification: .announcement, argument: handle.accessibilityValue ?? "")
    }
}
