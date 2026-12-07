import UIKit

/// The reading streak card on **Inicio**: the current streak, the record and
/// a small Anki-style calendar of the last 13 weeks. It answers "¿vengo
/// leyendo?" at a glance and rewards coming back day after day.
final class StreakCardView: UIView {
    private let flameView: UIImageView = {
        let view = UIImageView(image: UIImage(systemName: "flame.fill"))
        view.tintColor = MargenTheme.accent
        view.contentMode = .center
        view.accessibilityElementsHidden = true
        return view
    }()

    private let titleLabel: UILabel = {
        let label = UILabel()
        label.font = MargenTheme.sans(.headline)
        label.textColor = .label
        label.adjustsFontForContentSizeCategory = true
        return label
    }()

    private let detailLabel: UILabel = {
        let label = UILabel()
        label.font = MargenTheme.sans(.caption1)
        label.textColor = .secondaryLabel
        label.adjustsFontForContentSizeCategory = true
        return label
    }()

    private let todayBadge: UILabel = {
        let label = UILabel()
        label.font = MargenTheme.sans(.caption1)
        label.textColor = MargenTheme.accent
        label.adjustsFontForContentSizeCategory = true
        return label
    }()

    private let todayIcon: UIImageView = {
        let view = UIImageView(image: UIImage(systemName: "checkmark.circle.fill"))
        view.tintColor = MargenTheme.accent
        view.contentMode = .scaleAspectFit
        view.accessibilityElementsHidden = true
        return view
    }()

    private let heatmapStack: UIStackView = {
        let stack = UIStackView()
        stack.axis = .horizontal
        stack.alignment = .top
        stack.spacing = 4
        stack.isAccessibilityElement = false
        stack.accessibilityElementsHidden = true
        return stack
    }()

    private let footnoteLabel: UILabel = {
        let label = UILabel()
        label.text = "Últimas 13 semanas"
        label.font = MargenTheme.sans(.caption2)
        label.textColor = .tertiaryLabel
        label.adjustsFontForContentSizeCategory = true
        return label
    }()

    private let streak: ReadingStreak

    private let todayStack = UIStackView()

    init(streak: ReadingStreak) {
        self.streak = streak
        super.init(frame: .zero)

        let titleDetail = UIStackView(arrangedSubviews: [titleLabel, detailLabel])
        titleDetail.axis = .vertical
        titleDetail.alignment = .leading
        titleDetail.spacing = 2

        todayStack.axis = .horizontal
        todayStack.spacing = 4
        todayStack.alignment = .center

        let header = UIStackView(arrangedSubviews: [flameView, titleDetail, todayStack])
        header.axis = .horizontal
        header.alignment = .center
        header.spacing = MargenTheme.Spacing.m
        header.setCustomSpacing(0, after: titleDetail)
        todayStack.addArrangedSubview(todayIcon)
        todayStack.addArrangedSubview(todayBadge)

        let content = UIStackView(arrangedSubviews: [header, heatmapStack, footnoteLabel])
        content.axis = .vertical
        content.alignment = .leading
        content.spacing = MargenTheme.Spacing.m
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)

        backgroundColor = MargenTheme.paper
        layer.cornerRadius = MargenTheme.cardRadius
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        layer.borderColor = UIColor.label.withAlphaComponent(0.08).cgColor

        NSLayoutConstraint.activate([
            flameView.widthAnchor.constraint(equalToConstant: 28),
            todayIcon.widthAnchor.constraint(equalToConstant: 16),
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: MargenTheme.Spacing.l),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -MargenTheme.Spacing.l),
            content.topAnchor.constraint(equalTo: topAnchor, constant: MargenTheme.Spacing.l),
            content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -MargenTheme.Spacing.l),
        ])

        isAccessibilityElement = true
        update()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    /// Refreshes every label and the calendar from the streak snapshot.
    func update() {
        let snapshot = streak.snapshot

        titleLabel.text = {
            if snapshot.currentStreak == 0 { return "Empieza tu racha" }
            return snapshot.currentStreak == 1 ? "Racha de 1 día" : "Racha de \(snapshot.currentStreak) días"
        }()

        if snapshot.activeDays == 0 {
            detailLabel.text = "Abre la app cada día para sumar"
        } else {
            let days = "\(snapshot.activeDays) \(snapshot.activeDays == 1 ? "día" : "días") leyendo"
            detailLabel.text = ["Mejor racha: \(snapshot.longestStreak)", days].joined(separator: " · ")
        }

        if snapshot.todayActive {
            todayBadge.text = "Hoy"
            todayStack.isHidden = false
        } else {
            todayStack.isHidden = true
        }

        rebuildHeatmap()
        accessibilityLabel = accessibilitySummary
    }

    private func rebuildHeatmap() {
        heatmapStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let days = streak.heatmap(weeks: 13)
        var dayCursor = 0
        while dayCursor < days.count {
            let column = UIStackView()
            column.axis = .vertical
            column.spacing = 4
            for day in days[dayCursor..<min(dayCursor + 7, days.count)] {
                let cell = UIView()
                cell.translatesAutoresizingMaskIntoConstraints = false
                cell.backgroundColor = day.isActive
                    ? MargenTheme.accent.withAlphaComponent(0.85)
                    : UIColor.label.withAlphaComponent(0.07)
                cell.layer.cornerRadius = 3
                cell.layer.cornerCurve = .continuous
                if day.isToday {
                    cell.layer.borderWidth = 1.5
                    cell.layer.borderColor = MargenTheme.accent.cgColor
                }
                column.addArrangedSubview(cell)
                cell.widthAnchor.constraint(equalToConstant: 12).isActive = true
                cell.heightAnchor.constraint(equalToConstant: 12).isActive = true
            }
            heatmapStack.addArrangedSubview(column)
            dayCursor += 7
        }
    }

    private var accessibilitySummary: String {
        let snapshot = streak.snapshot
        guard snapshot.activeDays > 0 else {
            return "Racha de lectura: todavía no hay días registrados."
        }
        return "Racha de lectura: \(snapshot.currentStreak) días seguidos. " +
            "Mejor racha \(snapshot.longestStreak) días. \(snapshot.activeDays) días leyendo."
    }
}

/// One-time celebration when the streak reaches a milestone: a compact
/// overlay card on **Inicio**, dismissed with one tap. Motion stays gentle
/// and disappears entirely under Reduce Motion.
final class StreakCelebrationView: UIView {
    let milestone: Int
    private let onDismiss: () -> Void
    private let reduceMotion: Bool

    init(milestone: Int, onDismiss: @escaping () -> Void) {
        self.milestone = milestone
        self.onDismiss = onDismiss
        self.reduceMotion = UIAccessibility.isReduceMotionEnabled
        super.init(frame: .zero)

        let flame = UIImageView(image: UIImage(systemName: "flame.fill"))
        flame.tintColor = MargenTheme.accent
        flame.contentMode = .center
        flame.accessibilityElementsHidden = true

        let title = UILabel()
        title.text = "¡\(milestone) días seguidos!"
        title.font = MargenTheme.sans(.title2, weight: .semibold)
        title.textAlignment = .center
        title.numberOfLines = 0
        title.adjustsFontForContentSizeCategory = true

        let detail = UILabel()
        detail.text = "Tu racha de lectura sigue creciendo. Vuelve mañana para sumar otro día."
        detail.font = MargenTheme.sans(.footnote)
        detail.textColor = .secondaryLabel
        detail.textAlignment = .center
        detail.numberOfLines = 0
        detail.adjustsFontForContentSizeCategory = true

        let button = UIButton(type: .system, primaryAction: UIAction { [weak self] _ in
            self?.onDismiss()
        })
        button.setTitle("Seguir leyendo", for: .normal)
        button.configuration = .borderedProminent()
        button.configuration?.title = "Seguir leyendo"
        button.translatesAutoresizingMaskIntoConstraints = false
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true

        let card = UIStackView(arrangedSubviews: [flame, title, detail, button])
        card.axis = .vertical
        card.alignment = .center
        card.spacing = MargenTheme.Spacing.m
        card.translatesAutoresizingMaskIntoConstraints = false
        card.isLayoutMarginsRelativeArrangement = true
        card.layoutMargins = UIEdgeInsets(
            top: MargenTheme.Spacing.xl,
            left: MargenTheme.Spacing.xl,
            bottom: MargenTheme.Spacing.xl,
            right: MargenTheme.Spacing.xl
        )

        let cardContainer = UIView()
        cardContainer.backgroundColor = .systemBackground
        cardContainer.layer.cornerRadius = 20
        cardContainer.layer.cornerCurve = .continuous
        cardContainer.translatesAutoresizingMaskIntoConstraints = false
        cardContainer.addSubview(card)

        backgroundColor = UIColor.black.withAlphaComponent(0.35)
        addSubview(cardContainer)

        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        addGestureRecognizer(tap)

        NSLayoutConstraint.activate([
            flame.heightAnchor.constraint(equalToConstant: 48),
            cardContainer.widthAnchor.constraint(lessThanOrEqualToConstant: 368),
            cardContainer.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -MargenTheme.Spacing.xl * 2),
            cardContainer.centerXAnchor.constraint(equalTo: centerXAnchor),
            cardContainer.centerYAnchor.constraint(equalTo: centerYAnchor),
            card.leadingAnchor.constraint(equalTo: cardContainer.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: cardContainer.trailingAnchor),
            card.topAnchor.constraint(equalTo: cardContainer.topAnchor),
            card.bottomAnchor.constraint(equalTo: cardContainer.bottomAnchor),
        ])

        isAccessibilityElement = true
        accessibilityLabel = "Felicidades, llevas \(milestone) días seguidos leyendo"
        accessibilityViewIsModal = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    @objc private func tapped() { onDismiss() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, !reduceMotion else { return }
        transform = CGAffineTransform(scaleX: 0.9, y: 0.9)
        alpha = 0
        UIView.animate(
            withDuration: 0.35,
            delay: 0,
            usingSpringWithDamping: 0.8,
            initialSpringVelocity: 0,
            options: [],
            animations: {
                self.transform = .identity
                self.alpha = 1
            }
        )
    }
}
