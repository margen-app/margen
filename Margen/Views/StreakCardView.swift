import UIKit

/// The reading streak card on **Inicio**: the current streak, the record and
/// a small Anki-style calendar of the last 13 weeks. It answers "¿vengo
/// leyendo?" at a glance and rewards coming back day after day.
final class StreakCardView: UIView {
    private typealias Theme = MargenTheme.TabContent
    private typealias Style = MargenTheme.Companion
    private let flameView: UIImageView = {
        let image = UIImage(systemName: "flame.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 19, weight: .medium))
        let view = UIImageView(image: image)
        view.tintColor = Style.ink
        view.backgroundColor = Style.marker
        view.contentMode = .center
        view.layer.cornerRadius = 17
        view.layer.cornerCurve = .continuous
        view.accessibilityElementsHidden = true
        return view
    }()

    private let overline: UILabel = {
        let label = UILabel()
        label.text = "Racha de lectura"
        Theme.style(label, as: .caption1, weight: .semibold)
        label.textColor = Style.muted
        return label
    }()

    private let titleLabel: UILabel = {
        let label = UILabel()
        label.font = Theme.font(.title3, weight: .bold, pointSize: 22)
        label.textColor = Style.text
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        return label
    }()

    private let detailLabel: UILabel = {
        let label = UILabel()
        label.font = Theme.font(.footnote)
        label.textColor = Style.muted
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        return label
    }()

    private let todayBadge: UILabel = {
        let label = UILabel()
        label.font = Theme.font(.caption1, weight: .semibold)
        label.textColor = Style.olive
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        return label
    }()

    private let heatmapStack: UIStackView = {
        let stack = UIStackView()
        stack.axis = .horizontal
        stack.alignment = .top
        stack.distribution = .fillEqually
        stack.spacing = 3
        stack.accessibilityIdentifier = "Inicio.Calendario"
        stack.isAccessibilityElement = false
        stack.accessibilityElementsHidden = true
        return stack
    }()

    private let weekTitle: UILabel = {
        let label = UILabel()
        label.text = "Últimos 7 días"
        Theme.style(label, as: .footnote, weight: .semibold)
        label.textColor = Style.olive
        return label
    }()

    private let weekStack: UIStackView = {
        let stack = UIStackView()
        stack.distribution = .fillEqually
        stack.spacing = 3
        stack.accessibilityIdentifier = "Inicio.Semana"
        return stack
    }()

    private let footnoteLabel: UILabel = {
        let label = UILabel()
        label.text = "Últimas 13 semanas"
        label.font = Theme.font(.caption1)
        label.textColor = Style.muted
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        return label
    }()

    private let streak: ReadingStreak
    private var displayedStreak: Int?

    init(streak: ReadingStreak) {
        self.streak = streak
        super.init(frame: .zero)

        let titleDetail = UIStackView(arrangedSubviews: [overline, titleLabel, detailLabel])
        titleDetail.axis = .vertical
        titleDetail.alignment = .leading
        titleDetail.spacing = 3

        let header = UIStackView(arrangedSubviews: [flameView, titleDetail])
        header.alignment = .top
        header.spacing = MargenTheme.Spacing.m

        todayBadge.text = "Hoy"
        let footer = UIStackView(arrangedSubviews: [footnoteLabel, todayBadge])
        footer.alignment = .center
        footer.spacing = MargenTheme.Spacing.s
        todayBadge.setContentHuggingPriority(.required, for: .horizontal)

        let content = UIStackView(arrangedSubviews: [header, weekTitle, weekStack, Style.divider(), footer, heatmapStack])
        content.axis = .vertical
        content.alignment = .fill
        content.spacing = MargenTheme.Spacing.m
        content.setCustomSpacing(6, after: weekTitle)
        content.setCustomSpacing(6, after: footer)
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)

        backgroundColor = Style.journal
        layer.cornerRadius = 14
        layer.cornerCurve = .continuous

        NSLayoutConstraint.activate([
            flameView.widthAnchor.constraint(equalToConstant: 40),
            flameView.heightAnchor.constraint(equalToConstant: 40),
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: MargenTheme.Spacing.l),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -MargenTheme.Spacing.l),
            content.topAnchor.constraint(equalTo: topAnchor, constant: MargenTheme.Spacing.l),
            content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -MargenTheme.Spacing.l),
        ])

        isAccessibilityElement = true
        accessibilityIdentifier = "Inicio.Racha"
        update()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    /// Refreshes every label and the calendar from the streak snapshot.
    func update() {
        let snapshot = streak.snapshot

        let title: String = {
            if snapshot.currentStreak == 0 { return "Empieza hoy" }
            return snapshot.currentStreak == 1 ? "1 día seguido" : "\(snapshot.currentStreak) días seguidos"
        }()
        if let displayedStreak, displayedStreak != snapshot.currentStreak,
           window != nil, !UIAccessibility.isReduceMotionEnabled {
            UIView.transition(with: titleLabel, duration: 0.16, options: .transitionCrossDissolve) {
                self.titleLabel.text = title
            }
        } else {
            titleLabel.text = title
        }
        displayedStreak = snapshot.currentStreak

        if snapshot.activeDays == 0 {
            detailLabel.text = "Abre la app cada día para sumar"
        } else {
            let days = "\(snapshot.activeDays) \(snapshot.activeDays == 1 ? "día" : "días") en total"
            detailLabel.text = ["Récord: \(snapshot.longestStreak)", days].joined(separator: " · ")
        }

        todayBadge.isHidden = !snapshot.todayActive

        let days = streak.heatmap(weeks: 13)
        rebuildWeek(days.suffix(7))
        rebuildHeatmap(days)
        accessibilityLabel = accessibilitySummary
    }

    private func rebuildWeek(_ days: ArraySlice<ReadingHeatDay>) {
        weekStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for day in days {
            let marker = UIImageView(image: UIImage(
                systemName: day.isActive ? "checkmark" : "minus",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold)
            ))
            marker.contentMode = .center
            marker.tintColor = day.isActive ? Style.ink : Style.olive
            marker.backgroundColor = day.isActive ? Style.marker : Style.inactiveDay
            marker.layer.cornerRadius = 10
            marker.layer.cornerCurve = .continuous
            marker.heightAnchor.constraint(equalToConstant: 25).isActive = true
            let label = UILabel()
            label.text = day.day.formatted(.dateTime.weekday(.narrow))
            label.textAlignment = .center
            label.font = Theme.unscaledFont(11, weight: day.isToday ? .bold : .medium)
            label.textColor = Style.olive
            let entry = UIStackView(arrangedSubviews: [marker, label])
            entry.axis = .vertical
            entry.spacing = 3
            weekStack.addArrangedSubview(entry)
        }
    }

    private func rebuildHeatmap(_ days: [ReadingHeatDay]) {
        heatmapStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        var dayCursor = 0
        let todayColor = Style.olive
        while dayCursor < days.count {
            let column = UIStackView()
            column.axis = .vertical
            column.spacing = 3
            for day in days[dayCursor..<min(dayCursor + 7, days.count)] {
                let cell = UIView()
                cell.translatesAutoresizingMaskIntoConstraints = false
                cell.backgroundColor = day.isActive
                    ? (day.isToday ? todayColor : Style.marker)
                    : Style.inactiveDay
                cell.layer.cornerRadius = day.isToday ? 4 : 2
                cell.layer.cornerCurve = .continuous
                column.addArrangedSubview(cell)
                cell.heightAnchor.constraint(equalToConstant: 9).isActive = true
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
        let today = snapshot.todayActive ? " Hoy ya está registrado." : ""
        let recent = streak.heatmap(weeks: 2).suffix(7).filter(\.isActive).count
        return "Racha de lectura: \(snapshot.currentStreak) días seguidos. " +
            "Mejor racha \(snapshot.longestStreak) días. \(snapshot.activeDays) días leyendo. " +
            "Últimos siete días: \(recent) \(recent == 1 ? "día" : "días") con registro." + today
    }
}

/// One-time celebration when the streak reaches a milestone: a compact
/// overlay card on **Inicio**, dismissed with one tap. Motion stays gentle
/// and disappears entirely under Reduce Motion.
final class StreakCelebrationView: UIView {
    private typealias Theme = MargenTheme.TabContent
    let milestone: Int
    private let onDismiss: () -> Void
    private let reduceMotion: Bool

    init(milestone: Int, onDismiss: @escaping () -> Void) {
        self.milestone = milestone
        self.onDismiss = onDismiss
        self.reduceMotion = UIAccessibility.isReduceMotionEnabled
        super.init(frame: .zero)

        let flame = UIImageView(image: UIImage(systemName: "flame.fill"))
        flame.tintColor = Theme.accentText
        flame.contentMode = .center
        flame.accessibilityElementsHidden = true

        let title = UILabel()
        title.text = "¡\(milestone) días seguidos!"
        Theme.style(title, as: .title2, weight: .heavy)
        title.accessibilityTraits.insert(.header)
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
        button.configuration = Theme.button("Seguir leyendo", symbol: "arrow.forward", fill: Theme.orange)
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
        cardContainer.backgroundColor = Theme.surface
        cardContainer.layer.cornerRadius = Theme.radius
        cardContainer.layer.cornerCurve = .continuous
        cardContainer.translatesAutoresizingMaskIntoConstraints = false
        cardContainer.addSubview(card)

        backgroundColor = UIColor.black.withAlphaComponent(0.35)
        addSubview(cardContainer)

        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        addGestureRecognizer(tap)

        let preferredWidth = cardContainer.widthAnchor.constraint(equalTo: widthAnchor, constant: -48)
        preferredWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            preferredWidth,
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
