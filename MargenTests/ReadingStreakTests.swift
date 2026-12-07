import XCTest
@testable import Margen

@MainActor
final class ReadingStreakTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUpWithError() throws {
        try super.setUpWithError()
        suiteName = "ReadingStreakTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        try super.tearDownWithError()
    }

    /// A fixed calendar whose "today" is Wednesday, December 2, 2026.
    private func makeCalendar(today: Date) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        _ = today
        return calendar
    }

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = 12
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: components)!
    }

    func testFirstOpenStartsAStreakOfOne() {
        let today = day(2026, 12, 2)
        let streak = ReadingStreak(
            defaults: defaults,
            calendar: makeCalendar(today: today),
            now: { today }
        )
        streak.recordOpen()

        XCTAssertEqual(streak.snapshot.currentStreak, 1)
        XCTAssertEqual(streak.snapshot.longestStreak, 1)
        XCTAssertEqual(streak.snapshot.activeDays, 1)
        XCTAssertTrue(streak.snapshot.todayActive)
        XCTAssertNil(streak.celebration)
    }

    func testReopeningOnTheSameDayCountsOnce() {
        let morning = day(2026, 12, 2)
        let evening = day(2026, 12, 2)
        var time = morning
        let streak = ReadingStreak(
            defaults: defaults,
            calendar: makeCalendar(today: morning),
            now: { time }
        )
        streak.recordOpen()
        time = evening
        streak.recordOpen()

        XCTAssertEqual(streak.snapshot.currentStreak, 1)
        XCTAssertEqual(streak.snapshot.activeDays, 1)
        XCTAssertNil(streak.celebration)
    }

    func testConsecutiveDaysGrowTheStreak() {
        let today = day(2026, 12, 2)
        let streak = ReadingStreak(
            defaults: defaults,
            calendar: makeCalendar(today: today),
            now: { today }
        )
        streak.recordOpen(on: day(2026, 11, 30))
        streak.recordOpen(on: day(2026, 12, 1))
        streak.recordOpen(on: today)

        XCTAssertEqual(streak.snapshot.currentStreak, 3)
        XCTAssertEqual(streak.snapshot.longestStreak, 3)
        XCTAssertEqual(streak.snapshot.activeDays, 3)
    }

    func testStreakBreaksAfterAFullDayAway() {
        let today = day(2026, 12, 2)
        let calendar = makeCalendar(today: today)
        let streak = ReadingStreak(
            defaults: defaults,
            calendar: calendar,
            now: { today }
        )
        streak.recordOpen(on: day(2026, 11, 28))
        streak.recordOpen(on: day(2026, 11, 29))
        streak.recordOpen(on: day(2026, 11, 30))
        // The last active day was two days ago: a full day away already
        // broke the streak, and the record stays.
        XCTAssertEqual(streak.snapshot.currentStreak, 0)
        XCTAssertEqual(streak.snapshot.longestStreak, 3)
        XCTAssertFalse(streak.snapshot.todayActive)

        // Opening again today starts a fresh streak at one.
        streak.recordOpen(on: today)
        XCTAssertEqual(streak.snapshot.currentStreak, 1)
        XCTAssertTrue(streak.snapshot.todayActive)
    }

    func testStreakSurvivesWhileYesterdayIsActive() {
        let today = day(2026, 12, 2)
        let calendar = makeCalendar(today: today)
        let streak = ReadingStreak(
            defaults: defaults,
            calendar: calendar,
            now: { today }
        )
        streak.recordOpen(on: day(2026, 11, 30))
        streak.recordOpen(on: day(2026, 12, 1))
        // Today is still open, but yesterday keeps the streak alive.
        XCTAssertEqual(streak.snapshot.currentStreak, 2)
        XCTAssertFalse(streak.snapshot.todayActive)

        // Opening today extends the run.
        streak.recordOpen(on: today)
        XCTAssertEqual(streak.snapshot.currentStreak, 3)
        XCTAssertTrue(streak.snapshot.todayActive)

        // A different history with a one-day gap in the middle is broken.
        let broken = ReadingStreak.computeSnapshot(
            activeDays: ["2026-11-28", "2026-11-30"],
            calendar: calendar,
            today: today
        )
        XCTAssertEqual(broken.currentStreak, 0)
    }

    func testThirdDayReachesTheFirstMilestoneOnce() {
        let today = day(2026, 12, 2)
        let streak = ReadingStreak(
            defaults: defaults,
            calendar: makeCalendar(today: today),
            now: { today }
        )
        streak.recordOpen(on: day(2026, 11, 30))
        XCTAssertNil(streak.celebration)
        streak.recordOpen(on: day(2026, 12, 1))
        streak.recordOpen(on: today)
        XCTAssertEqual(streak.celebration, 3)

        streak.dismissCelebration()
        XCTAssertNil(streak.celebration)

        // Reopening the same day never celebrates again.
        streak.recordOpen()
        XCTAssertNil(streak.celebration)
    }

    func testMilestoneCelebratesOnlyOnceAcrossLaunches() {
        let today = day(2026, 12, 2)
        let streak = ReadingStreak(
            defaults: defaults,
            calendar: makeCalendar(today: today),
            now: { today }
        )
        streak.recordOpen(on: day(2026, 11, 30))
        streak.recordOpen(on: day(2026, 12, 1))
        streak.recordOpen(on: today)
        streak.dismissCelebration()

        // A fresh instance with the same store: no second celebration.
        let relaunched = ReadingStreak(
            defaults: defaults,
            calendar: makeCalendar(today: today),
            now: { today }
        )
        relaunched.recordOpen()
        XCTAssertNil(relaunched.celebration)
        XCTAssertEqual(relaunched.snapshot.currentStreak, 3)
    }

    func testHeatmapCoversThirteenWeeksEndingToday() {
        let today = day(2026, 12, 2)
        let streak = ReadingStreak(
            defaults: defaults,
            calendar: makeCalendar(today: today),
            now: { today }
        )
        streak.recordOpen(on: today)
        let days = streak.heatmap(weeks: 13)

        // 12 full weeks plus a partial current week, always ending on today.
        XCTAssertGreaterThan(days.count, 12 * 7)
        XCTAssertLessThanOrEqual(days.count, 13 * 7)
        XCTAssertEqual(days.last?.isToday, true)
        XCTAssertEqual(days.last?.isActive, true)
        // Only today was recorded.
        XCTAssertEqual(days.filter(\.isActive).count, 1)
    }
}
