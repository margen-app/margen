import SwiftUI

/// The reading streak card on **Inicio**: the current streak, the record and
/// a small Anki-style calendar of the last 13 weeks. It answers "¿vengo
/// leyendo?" at a glance and rewards coming back day after day.
struct StreakCardView: View {
    @ObservedObject var streak: ReadingStreak

    var body: some View {
        VStack(alignment: .leading, spacing: MargenTheme.Spacing.m) {
            HStack(alignment: .center, spacing: MargenTheme.Spacing.m) {
                Image(systemName: "flame.fill")
                    .font(.title2)
                    .foregroundStyle(MargenTheme.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if streak.snapshot.todayActive {
                    Label("Hoy", systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(MargenTheme.accent)
                        .labelStyle(.titleAndIcon)
                }
            }
            .accessibilityElement(children: .combine)

            heatmap
            Text("Últimas 13 semanas")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(MargenTheme.Spacing.l)
        .background(
            RoundedRectangle(cornerRadius: MargenTheme.cardRadius, style: .continuous)
                .fill(MargenTheme.paper)
        )
        .overlay(
            RoundedRectangle(cornerRadius: MargenTheme.cardRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilitySummary)
    }

    private var title: String {
        let streakCount = streak.snapshot.currentStreak
        if streakCount == 0 { return "Empieza tu racha" }
        return streakCount == 1 ? "Racha de 1 día" : "Racha de \(streakCount) días"
    }

    private var detail: String {
        let snapshot = streak.snapshot
        if snapshot.activeDays == 0 {
            return "Abre la app cada día para sumar"
        }
        var parts = ["Mejor racha: \(snapshot.longestStreak)"]
        parts.append("\(snapshot.activeDays) \(snapshot.activeDays == 1 ? "día" : "días") leyendo")
        return parts.joined(separator: " · ")
    }

    private var accessibilitySummary: String {
        let snapshot = streak.snapshot
        guard snapshot.activeDays > 0 else {
            return "Racha de lectura: todavía no hay días registrados."
        }
        return "Racha de lectura: \(snapshot.currentStreak) días seguidos. " +
            "Mejor racha \(snapshot.longestStreak) días. \(snapshot.activeDays) días leyendo."
    }

    /// Anki-style mini calendar: one rounded square per day, columns are
    /// weeks, filled squares are days the reader opened Margen.
    private var heatmap: some View {
        let days = streak.heatmap(weeks: 13)
        let columns = stride(from: 0, to: days.count, by: 7).map { offset in
            Array(days[offset..<min(offset + 7, days.count)])
        }
        return HStack(alignment: .top, spacing: 4) {
            ForEach(columns.indices, id: \.self) { column in
                VStack(spacing: 4) {
                    ForEach(columns[column]) { day in
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(day.isActive ? MargenTheme.accent.opacity(0.85) : Color.primary.opacity(0.07))
                            .overlay {
                                if day.isToday {
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .strokeBorder(MargenTheme.accent, lineWidth: 1.5)
                                }
                            }
                            .frame(width: 12, height: 12)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityHidden(true)
    }
}

/// One-time celebration when the streak reaches a milestone: a compact
/// overlay card on **Inicio**, dismissed with one tap. Motion stays gentle
/// and disappears entirely under Reduce Motion.
struct StreakCelebrationView: View {
    let milestone: Int
    let onDismiss: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }
            VStack(spacing: MargenTheme.Spacing.m) {
                Image(systemName: "flame.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(MargenTheme.accent)
                    .accessibilityHidden(true)
                Text("¡\(milestone) días seguidos!")
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                Text("Tu racha de lectura sigue creciendo. Vuelve mañana para sumar otro día.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("Seguir leyendo") { onDismiss() }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: 44)
            }
            .padding(MargenTheme.Spacing.xl)
            .frame(maxWidth: 320)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.background)
            )
            .padding(MargenTheme.Spacing.xl)
        }
        .scaleEffect(reduceMotion ? 1 : (shown ? 1 : 0.9))
        .opacity(shown ? 1 : 0)
        .onAppear {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                shown = true
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Felicidades, llevas \(milestone) días seguidos leyendo")
    }
}
