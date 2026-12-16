import Foundation

/// Daily reading streak, kept locally like the rest of the reader's data.
/// A day counts when the app is opened; the streak survives skipping today
/// as long as yesterday is still active, and breaks after a full day away.
struct ReadingStreakSnapshot: Equatable, Sendable {
    let currentStreak: Int
    let longestStreak: Int
    let activeDays: Int
    let todayActive: Bool
}

/// One cell of the mini calendar: a local calendar day and whether the
/// reader opened Margen on it.
struct ReadingHeatDay: Identifiable, Equatable {
    let day: Date
    let isActive: Bool
    let isToday: Bool

    var id: Date { day }
}

/// Tracks the days the reader opened the app and derives the streak numbers
/// and the Anki-style calendar from them. Days are stored as ISO day tokens
/// ("yyyy-MM-dd") computed on the local calendar, so nothing identifies the
/// reader and the math stays testable with an injected clock.
@MainActor
final class ReadingStreak: ObservableObject {
    /// App-wide instance on the standard defaults. Tests build their own.
    static let shared = ReadingStreak()

    static let milestones: [Int] = [3, 7, 14, 30, 50, 100, 365]

    @Published private(set) var snapshot: ReadingStreakSnapshot
    /// The milestone reached on the latest open, until the reader dismisses
    /// the celebration.
    @Published private(set) var celebration: Int?

    private let defaults: UserDefaults
    private let calendar: Calendar
    private let now: () -> Date
    private let dayFormatter: DateFormatter

    static let activeDaysKey = "readingStreak.activeDays"
    static let celebratedKey = "readingStreak.celebratedMilestones"

    init(
        defaults: UserDefaults = .standard,
        calendar: Calendar = .current,
        now: @escaping () -> Date = { Date.now }
    ) {
        self.defaults = defaults
        self.calendar = calendar
        self.now = now
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        // Day tokens live on the injected calendar, so the streak math and
        // the tokens always agree on what "today" means.
        formatter.timeZone = calendar.timeZone
        dayFormatter = formatter
        snapshot = Self.computeSnapshot(
            activeDays: Self.decodeDays(defaults.stringArray(forKey: Self.activeDaysKey)),
            calendar: calendar,
            today: now()
        )
    }

    /// Records one open. Opening several times on the same day counts once,
    /// and returns the day token that was recorded.
    @discardableResult
    func recordOpen(on date: Date? = nil) -> String {
        let today = dayToken(date ?? now())
        var days = activeDayTokens()
        if !days.contains(today) {
            days.insert(today)
            defaults.set(days.sorted(), forKey: Self.activeDaysKey)
        }
        snapshot = Self.computeSnapshot(activeDays: days, calendar: calendar, today: now())

        let milestone = Self.milestones.first { $0 == snapshot.currentStreak }
        if let milestone, !celebratedMilestones().contains(milestone) {
            var celebrated = celebratedMilestones()
            celebrated.append(milestone)
            defaults.set(celebrated, forKey: Self.celebratedKey)
            celebration = milestone
        }
        return today
    }

    func dismissCelebration() {
        celebration = nil
    }

    // MARK: - Queries

    private func activeDayTokens() -> Set<String> {
        Set(Self.decodeDays(defaults.stringArray(forKey: Self.activeDaysKey)))
    }

    private func celebratedMilestones() -> [Int] {
        defaults.array(forKey: Self.celebratedKey) as? [Int] ?? []
    }

    func dayToken(_ date: Date) -> String {
        dayFormatter.string(from: date)
    }

    /// The last `weeks` calendar weeks ending today, oldest first. Each
    /// column starts on the calendar's first weekday, so the view can draw
    /// them as Anki-style week columns with a partial current week.
    func heatmap(weeks: Int = 13) -> [ReadingHeatDay] {
        let days = activeDayTokens()
        let today = now()
        let todayStart = calendar.startOfDay(for: today)
        guard weeks > 0 else { return [] }
        let thisWeekStart = calendar.dateInterval(of: .weekOfYear, for: todayStart)?.start ?? todayStart
        let firstDay = calendar.date(byAdding: .weekOfYear, value: -(weeks - 1), to: thisWeekStart) ?? todayStart

        var result: [ReadingHeatDay] = []
        var day = firstDay
        while day <= todayStart {
            let active = days.contains(dayToken(day))
            result.append(ReadingHeatDay(day: day, isActive: active, isToday: day == todayStart))
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? todayStart
        }
        return result
    }

    // MARK: - Pure math

    /// The streak numbers for a set of day tokens. A streak that includes
    /// yesterday but not today is still alive; one that ended the day before
    /// yesterday is broken.
    static func computeSnapshot(
        activeDays tokens: Set<String>,
        calendar: Calendar,
        today: Date
    ) -> ReadingStreakSnapshot {
        let sortedDays = tokens
            .compactMap { day -> Date? in
                guard let parsed = parseDay(day, timeZone: calendar.timeZone) else { return nil }
                return calendar.startOfDay(for: parsed)
            }
            .sorted()
        let todayStart = calendar.startOfDay(for: today)

        var current = 0
        var cursor = todayStart
        // Today counts when active; otherwise yesterday still keeps the
        // streak open, and the count starts from it.
        if !sortedDays.contains(todayStart) {
            cursor = calendar.date(byAdding: .day, value: -1, to: todayStart) ?? todayStart
        }
        while sortedDays.contains(cursor) {
            current += 1
            cursor = calendar.date(byAdding: .day, value: -1, to: cursor) ?? cursor
        }

        var longest = 0
        var run = 0
        var previous: Date?
        for day in sortedDays {
            if let previous, calendar.date(byAdding: .day, value: 1, to: previous) == day {
                run += 1
            } else {
                run = 1
            }
            longest = max(longest, run)
            previous = day
        }

        return ReadingStreakSnapshot(
            currentStreak: current,
            longestStreak: longest,
            activeDays: sortedDays.count,
            todayActive: sortedDays.contains(todayStart)
        )
    }

    private static func decodeDays(_ raw: [String]?) -> Set<String> {
        Set(raw ?? [])
    }

    private static func parseDay(_ token: String, timeZone: TimeZone) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = timeZone
        return formatter.date(from: token)
    }
}
