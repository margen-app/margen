import UIKit

/// Reading streak and a collapsible view of the last thirteen weeks.
final class StreakCardView: UIView {
    private typealias Theme = MargenTheme.TabContent
    private typealias Style = MargenTheme.Companion

    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let headline = UILabel()
    private let progressHeader = UIStackView()
    private let footer = UIStackView()
    private let weekStack = UIStackView()
    private let heatmapStack = UIStackView()
    private let history = UIStackView()
    private let historyContainer = UIView()
    private let historyButton = UIButton(type: .system)
    private let milestoneArt = MargiView(context: .reviewResult(hasMistakes: false))
    private let milestoneLabel = UILabel()
    private let milestoneGroup = UIStackView()
    private let streak: ReadingStreak
    private var displayedDays: [ReadingHeatDay] = []
    private var isHistoryExpanded = false

    init(streak: ReadingStreak) {
        self.streak = streak
        super.init(frame: .zero)

        backgroundColor = Style.inset
        layer.cornerRadius = 21
        layer.cornerCurve = .continuous
        accessibilityIdentifier = "Inicio.Racha"

        headline.text = "Tu racha"
        Theme.style(headline, as: .subheadline, weight: .bold)
        Theme.style(titleLabel, as: .title2, weight: .bold)
        Theme.style(detailLabel, as: .footnote)
        Theme.style(milestoneLabel, as: .footnote, weight: .semibold)
        headline.textColor = Style.text
        titleLabel.textColor = Style.text
        detailLabel.textColor = Style.muted
        milestoneLabel.textColor = Style.successText

        let flame = UIImageView(image: UIImage(
            systemName: "flame.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)
        ))
        flame.contentMode = .center
        flame.tintColor = Style.successText
        flame.backgroundColor = Style.successFill
        flame.layer.cornerRadius = 12
        flame.layer.cornerCurve = .continuous
        flame.accessibilityElementsHidden = true
        NSLayoutConstraint.activate([
            flame.widthAnchor.constraint(equalToConstant: 39),
            flame.heightAnchor.constraint(equalToConstant: 39),
        ])

        let numbers = UIStackView(arrangedSubviews: [headline, titleLabel])
        numbers.axis = .vertical
        numbers.spacing = 2
        progressHeader.addArrangedSubview(flame)
        progressHeader.addArrangedSubview(numbers)
        progressHeader.alignment = .center
        progressHeader.spacing = 10
        progressHeader.isAccessibilityElement = true
        progressHeader.accessibilityTraits = .header

        weekStack.distribution = .fillEqually
        weekStack.spacing = 3
        weekStack.accessibilityIdentifier = "Inicio.Semana"
        weekStack.accessibilityElementsHidden = true

        footer.addArrangedSubview(detailLabel)
        footer.addArrangedSubview(historyButton)
        footer.spacing = 7
        footer.alignment = .center
        historyButton.accessibilityIdentifier = "Inicio.Historial"
        historyButton.addAction(UIAction { [weak self] _ in self?.toggleHistory() }, for: .primaryActionTriggered)
        historyButton.setContentHuggingPriority(.required, for: .horizontal)
        historyButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        historyButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true

        let historyTitle = UILabel()
        historyTitle.text = "Últimas 13 semanas"
        Theme.style(historyTitle, as: .footnote, weight: .semibold)
        historyTitle.textColor = Style.text
        historyTitle.accessibilityTraits.insert(.header)
        heatmapStack.distribution = .fillEqually
        heatmapStack.alignment = .top
        heatmapStack.spacing = 3
        heatmapStack.accessibilityIdentifier = "Inicio.Calendario"
        history.addArrangedSubview(historyTitle)
        history.addArrangedSubview(heatmapStack)
        history.axis = .vertical
        history.spacing = 7
        historyContainer.clipsToBounds = true
        history.translatesAutoresizingMaskIntoConstraints = false
        historyContainer.addSubview(history)
        let historyBottom = history.bottomAnchor.constraint(equalTo: historyContainer.bottomAnchor)
        historyBottom.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            history.leadingAnchor.constraint(equalTo: historyContainer.leadingAnchor),
            history.trailingAnchor.constraint(equalTo: historyContainer.trailingAnchor),
            history.topAnchor.constraint(equalTo: historyContainer.topAnchor),
            historyBottom,
        ])

        milestoneGroup.addArrangedSubview(milestoneArt)
        milestoneGroup.addArrangedSubview(milestoneLabel)
        milestoneGroup.alignment = .center
        milestoneGroup.spacing = 6
        milestoneGroup.isHidden = true
        milestoneArt.widthAnchor.constraint(equalToConstant: 72).isActive = true
        let milestoneHeight = milestoneArt.heightAnchor.constraint(equalToConstant: 64)
        milestoneHeight.priority = UILayoutPriority(999)
        milestoneHeight.isActive = true

        let content = UIStackView(arrangedSubviews: [
            progressHeader, milestoneGroup, weekStack, Style.divider(), footer, historyContainer,
        ])
        content.axis = .vertical
        content.spacing = 8
        content.directionalLayoutMargins = .init(top: 13, leading: 13, bottom: 8, trailing: 13)
        content.isLayoutMarginsRelativeArrangement = true
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
            content.topAnchor.constraint(equalTo: topAnchor),
            content.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        updateLayoutForTextSize()
        updateHistoryVisibility()
        update()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (card: StreakCardView, _) in
            card.updateLayoutForTextSize()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    func update() {
        let snapshot = streak.snapshot
        titleLabel.text = snapshot.currentStreak == 1
            ? "1 día seguido"
            : "\(snapshot.currentStreak) días seguidos"
        detailLabel.text = "Récord: \(snapshot.longestStreak) · " +
            "\(snapshot.activeDays) \(snapshot.activeDays == 1 ? "día" : "días") en total"

        let days = streak.heatmap(weeks: 13)
        if days != displayedDays {
            rebuildWeek(days.suffix(7))
            rebuildHeatmap(days)
            displayedDays = days
        }

        let recentCount = displayedDays.suffix(7).filter(\.isActive).count
        progressHeader.accessibilityLabel = [
            headline.text,
            titleLabel.text,
            "Últimos siete días: \(recentCount) \(recentCount == 1 ? "día" : "días") con registro.",
            snapshot.todayActive ? "Hoy ya está registrado." : nil,
        ].compactMap { $0 }.joined(separator: ". ")
    }

    func presentMilestone(_ count: Int, animated: Bool) {
        milestoneLabel.text = "Hito de \(count) días"
        milestoneGroup.isHidden = false
        if animated {
            layoutIfNeeded()
            milestoneArt.play(.streak)
        }
    }

    func stopCelebrationAnimation() {
        milestoneArt.stopGesture()
    }

    private func updateLayoutForTextSize() {
        let large = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        footer.axis = large ? .vertical : .horizontal
        footer.alignment = large ? .fill : .center
    }

    private func toggleHistory() {
        isHistoryExpanded.toggle()
        updateHistoryVisibility()
    }

    private func updateHistoryVisibility() {
        historyContainer.isHidden = !isHistoryExpanded
        historyContainer.accessibilityElementsHidden = !isHistoryExpanded
        historyButton.configuration = Style.link(
            "Historial", symbol: isHistoryExpanded ? "chevron.down" : "chevron.right"
        )
        historyButton.accessibilityValue = isHistoryExpanded ? "Expandido" : "Contraído"
        historyButton.accessibilityHint = isHistoryExpanded ? "Oculta las últimas trece semanas." : "Muestra las últimas trece semanas."
    }

    private func rebuildWeek(_ days: ArraySlice<ReadingHeatDay>) {
        weekStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for day in days {
            let marker = UIImageView(image: UIImage(
                systemName: day.isActive ? "checkmark" : "minus",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .bold)
            ))
            marker.contentMode = .center
            marker.tintColor = Style.successText
            marker.backgroundColor = day.isActive ? Style.successFill : Style.inactiveDay
            marker.layer.cornerRadius = 8
            marker.layer.cornerCurve = .continuous
            NSLayoutConstraint.activate([
                marker.widthAnchor.constraint(equalToConstant: 23),
                marker.heightAnchor.constraint(equalToConstant: 23),
            ])
            let label = UILabel()
            label.text = day.day.formatted(.dateTime.weekday(.narrow))
            label.textAlignment = .center
            label.font = Theme.unscaledFont(11, weight: day.isToday ? .bold : .medium)
            label.textColor = day.isToday ? Style.text : Style.muted

            let entry = UIStackView(arrangedSubviews: [label, marker])
            entry.axis = .vertical
            entry.alignment = .center
            entry.spacing = 4
            weekStack.addArrangedSubview(entry)
        }
    }

    private func rebuildHeatmap(_ days: [ReadingHeatDay]) {
        heatmapStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for index in stride(from: 0, to: days.count, by: 7) {
            let week = days[index..<min(index + 7, days.count)]
            let column = UIStackView()
            column.axis = .vertical
            column.spacing = 3
            let activeDates = week.filter(\.isActive).map { $0.day.formatted(.dateTime.weekday(.wide).day().month()) }
            let start = days[index].day.formatted(.dateTime.day().month())
            column.isAccessibilityElement = true
            column.accessibilityLabel = "Semana del \(start). " +
                (activeDates.isEmpty ? "Sin días registrados." : "Lecturas: \(activeDates.joined(separator: ", ")).")
            for day in week {
                let cell = UIView()
                cell.translatesAutoresizingMaskIntoConstraints = false
                cell.backgroundColor = day.isActive ? Style.olive : Style.inactiveDay
                cell.layer.cornerRadius = day.isToday ? 4 : 2
                cell.layer.cornerCurve = .continuous
                column.addArrangedSubview(cell)
                cell.heightAnchor.constraint(equalToConstant: 7).isActive = true
            }
            heatmapStack.addArrangedSubview(column)
        }
    }
}
