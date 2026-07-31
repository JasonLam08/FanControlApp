import Foundation

@main
enum FanSchedulePolicyTests {
    private static var failures = 0

    static func main() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!

        let daytime = DailyFanSchedule(
            isEnabled: true,
            startMinutes: 9 * 60,
            endMinutes: 18 * 60,
            mode: .normal
        )
        expect(!daytime.isActive(at: date(2026, 7, 30, 8, 59, calendar: utc), calendar: utc), "daytime before start")
        expect(daytime.isActive(at: date(2026, 7, 30, 9, 0, calendar: utc), calendar: utc), "start is inclusive")
        expect(daytime.isActive(at: date(2026, 7, 30, 17, 59, calendar: utc), calendar: utc), "daytime before end")
        expect(!daytime.isActive(at: date(2026, 7, 30, 18, 0, calendar: utc), calendar: utc), "end is exclusive")
        expect(!daytime.crossesMidnight, "daytime marker")
        expect(daytime.rangeText == "09:00 – 18:00", "stable 24-hour range text")

        let overnight = DailyFanSchedule(
            isEnabled: true,
            startMinutes: 22 * 60,
            endMinutes: 7 * 60,
            mode: .boost
        )
        expect(!overnight.isActive(at: date(2026, 7, 30, 12, 0, calendar: utc), calendar: utc), "overnight daytime gap")
        expect(overnight.isActive(at: date(2026, 7, 30, 22, 0, calendar: utc), calendar: utc), "overnight start")
        expect(overnight.isActive(at: date(2026, 7, 31, 0, 0, calendar: utc), calendar: utc), "overnight after midnight")
        expect(!overnight.isActive(at: date(2026, 7, 31, 7, 0, calendar: utc), calendar: utc), "overnight end")
        expect(overnight.crossesMidnight, "overnight marker")

        var disabled = daytime
        disabled.isEnabled = false
        expect(!disabled.isActive(at: date(2026, 7, 30, 12, 0, calendar: utc), calendar: utc), "disabled schedule")

        var invalid = daytime
        invalid.endMinutes = invalid.startMinutes
        expect(!invalid.isValid, "equal times are invalid")
        expect(!invalid.isActive(at: date(2026, 7, 30, 12, 0, calendar: utc), calendar: utc), "invalid schedule never activates")
        invalid.startMinutes = -1
        invalid.endMinutes = 18 * 60
        expect(!invalid.isValid, "out-of-range times are invalid")

        expect(ScheduledFanMode.normal.speedPercent == 0.40, "Normal speed percentage")
        expect(ScheduledFanMode.boost.speedPercent == 0.70, "Boost speed percentage")
        expect(ScheduledFanMode.max.speedPercent == 1.00, "Max speed percentage")
        expect(disabled.nextBoundary(after: date(2026, 7, 30, 8, 0, calendar: utc), calendar: utc) == nil, "disabled schedule has no boundary")

        expectBoundary(daytime, after: date(2026, 7, 30, 8, 45, calendar: utc), expectedHour: 9, expectedMinute: 0, calendar: utc, "next start boundary")
        expectBoundary(daytime, after: date(2026, 7, 30, 12, 0, calendar: utc), expectedHour: 18, expectedMinute: 0, calendar: utc, "next stop boundary")
        expectBoundary(overnight, after: date(2026, 7, 30, 23, 0, calendar: utc), expectedHour: 7, expectedMinute: 0, calendar: utc, "overnight next stop")

        var losAngeles = Calendar(identifier: .gregorian)
        losAngeles.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let dstGap = DailyFanSchedule(
            isEnabled: true,
            startMinutes: 2 * 60 + 30,
            endMinutes: 5 * 60,
            mode: .max
        )
        let dstBoundary = dstGap.nextBoundary(
            after: date(2026, 3, 8, 1, 0, calendar: losAngeles),
            calendar: losAngeles
        )
        let dstHour = dstBoundary.map { losAngeles.component(.hour, from: $0) }
        expect(dstHour == 3, "DST gap advances to the next valid time")

        testScheduleControlBoundaries()
        testSchedulePersistence()

        guard failures == 0 else {
            fputs("\(failures) schedule test(s) failed\n", stderr)
            exit(1)
        }
        print("FanSchedulePolicyTests: all tests passed")
    }

    private static func testScheduleControlBoundaries() {
        expect(
            FanScheduleTransitionPolicy.action(
                isActive: false,
                scheduleOwnsFanMode: false
            ) == .preserveCurrentMode,
            "opening outside the schedule preserves a user-selected manual mode"
        )
        expect(
            FanScheduleTransitionPolicy.action(
                isActive: true,
                scheduleOwnsFanMode: false
            ) == .applyScheduledMode,
            "start boundary applies the scheduled mode"
        )
        expect(
            FanScheduleTransitionPolicy.action(
                isActive: false,
                scheduleOwnsFanMode: true
            ) == .restoreAuto,
            "end boundary restores Auto only after the schedule owned the fan mode"
        )
        expect(
            FanScheduleTransitionPolicy.shouldRestoreSavedManualMode(
                scheduleIsActive: false,
                savedModeWasScheduled: false
            ),
            "wake outside the schedule restores a saved user manual mode"
        )
        expect(
            !FanScheduleTransitionPolicy.shouldRestoreSavedManualMode(
                scheduleIsActive: false,
                savedModeWasScheduled: true
            ),
            "wake after a scheduled window does not restore the expired scheduled mode"
        )
        expect(
            !FanScheduleTransitionPolicy.shouldRestoreSavedManualMode(
                scheduleIsActive: true,
                savedModeWasScheduled: false
            ),
            "an active schedule takes precedence over a saved manual mode on wake"
        )
    }

    private static func testSchedulePersistence() {
        let suiteName = "FanSchedulePolicyTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            expect(false, "create isolated defaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(true, forKey: "dailySchedule.enabled")
        defaults.set(-10, forKey: "dailySchedule.startMinutes")
        defaults.set(18 * 60, forKey: "dailySchedule.endMinutes")
        defaults.set("boost", forKey: "dailySchedule.mode")
        expect(
            FanScheduleStore.load(from: defaults) == DailyFanSchedule.defaultValue,
            "corrupt stored values fall back to a disabled safe schedule"
        )

        let valid = DailyFanSchedule(
            isEnabled: true,
            startMinutes: 23 * 60 + 15,
            endMinutes: 6 * 60 + 45,
            mode: .boost
        )
        FanScheduleStore.save(valid, to: defaults)
        expect(FanScheduleStore.load(from: defaults) == valid, "valid schedule round trip")

        var invalid = valid
        invalid.endMinutes = invalid.startMinutes
        FanScheduleStore.save(invalid, to: defaults)
        expect(FanScheduleStore.load(from: defaults) == valid, "invalid schedule cannot overwrite valid settings")
    }

    private static func date(
        _ year: Int,
        _ month: Int,
        _ day: Int,
        _ hour: Int,
        _ minute: Int,
        calendar: Calendar
    ) -> Date {
        calendar.date(from: DateComponents(
            year: year,
            month: month,
            day: day,
            hour: hour,
            minute: minute
        ))!
    }

    private static func expectBoundary(
        _ schedule: DailyFanSchedule,
        after date: Date,
        expectedHour: Int,
        expectedMinute: Int,
        calendar: Calendar,
        _ message: String
    ) {
        guard let boundary = schedule.nextBoundary(after: date, calendar: calendar) else {
            expect(false, "\(message): missing boundary")
            return
        }
        let components = calendar.dateComponents([.hour, .minute], from: boundary)
        expect(
            components.hour == expectedHour && components.minute == expectedMinute,
            message
        )
    }

    private static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() {
            failures += 1
            fputs("FAIL: \(message)\n", stderr)
        }
    }
}
