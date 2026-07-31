import Foundation

enum ScheduledFanMode: String, CaseIterable, Identifiable {
    case normal
    case boost
    case max

    var id: String { rawValue }

    var title: String {
        switch self {
        case .normal: return "Normal"
        case .boost: return "Boost"
        case .max: return "Max"
        }
    }

    var subtitle: String {
        switch self {
        case .normal: return "40%"
        case .boost: return "70%"
        case .max: return "100%"
        }
    }

    var systemImage: String {
        switch self {
        case .normal: return "wind"
        case .boost: return "flame"
        case .max: return "bolt.fill"
        }
    }

    var speedPercent: Double {
        switch self {
        case .normal: return 0.40
        case .boost: return 0.70
        case .max: return 1.00
        }
    }
}

enum FanScheduleControlAction: Equatable {
    case applyScheduledMode
    case restoreAuto
    case preserveCurrentMode
}

enum FanScheduleTransitionPolicy {
    static func action(isActive: Bool, scheduleOwnsFanMode: Bool) -> FanScheduleControlAction {
        if isActive {
            return .applyScheduledMode
        }
        return scheduleOwnsFanMode ? .restoreAuto : .preserveCurrentMode
    }

    static func shouldRestoreSavedManualMode(
        scheduleIsActive: Bool,
        savedModeWasScheduled: Bool
    ) -> Bool {
        !scheduleIsActive && !savedModeWasScheduled
    }
}

struct DailyFanSchedule: Equatable {
    static let minutesPerDay = 24 * 60
    static let defaultValue = DailyFanSchedule(
        isEnabled: false,
        startMinutes: 9 * 60,
        endMinutes: 18 * 60,
        mode: .normal
    )

    var isEnabled: Bool
    var startMinutes: Int
    var endMinutes: Int
    var mode: ScheduledFanMode

    var isValid: Bool {
        Self.isMinuteOfDay(startMinutes) &&
            Self.isMinuteOfDay(endMinutes) &&
            startMinutes != endMinutes
    }

    var crossesMidnight: Bool {
        startMinutes > endMinutes
    }

    func isActive(at date: Date, calendar: Calendar = .current) -> Bool {
        guard isEnabled, isValid else { return false }

        let components = calendar.dateComponents([.hour, .minute], from: date)
        guard let hour = components.hour, let minute = components.minute else {
            return false
        }

        let currentMinutes = hour * 60 + minute
        if startMinutes < endMinutes {
            return currentMinutes >= startMinutes && currentMinutes < endMinutes
        }

        return currentMinutes >= startMinutes || currentMinutes < endMinutes
    }

    func nextBoundary(after date: Date, calendar: Calendar = .current) -> Date? {
        guard isEnabled, isValid else { return nil }

        let nextStart = Self.nextOccurrence(
            of: startMinutes,
            after: date,
            calendar: calendar
        )
        let nextEnd = Self.nextOccurrence(
            of: endMinutes,
            after: date,
            calendar: calendar
        )

        return [nextStart, nextEnd].compactMap { $0 }.min()
    }

    func timeText(for minutes: Int) -> String {
        let safeMinutes = min(max(minutes, 0), Self.minutesPerDay - 1)
        return String(format: "%02d:%02d", safeMinutes / 60, safeMinutes % 60)
    }

    var rangeText: String {
        "\(timeText(for: startMinutes)) – \(timeText(for: endMinutes))"
    }

    private static func isMinuteOfDay(_ value: Int) -> Bool {
        (0..<minutesPerDay).contains(value)
    }

    private static func nextOccurrence(
        of minutes: Int,
        after date: Date,
        calendar: Calendar
    ) -> Date? {
        var components = DateComponents()
        components.hour = minutes / 60
        components.minute = minutes % 60
        components.second = 0

        // .nextTime keeps the daily schedule usable across daylight-saving gaps.
        return calendar.nextDate(
            after: date,
            matching: components,
            matchingPolicy: .nextTime,
            repeatedTimePolicy: .first,
            direction: .forward
        )
    }
}

enum FanScheduleStore {
    private static let enabledKey = "dailySchedule.enabled"
    private static let startKey = "dailySchedule.startMinutes"
    private static let endKey = "dailySchedule.endMinutes"
    private static let modeKey = "dailySchedule.mode"

    static func load(from defaults: UserDefaults = .standard) -> DailyFanSchedule {
        let fallback = DailyFanSchedule.defaultValue
        let start = integer(forKey: startKey, from: defaults) ?? fallback.startMinutes
        let end = integer(forKey: endKey, from: defaults) ?? fallback.endMinutes
        let mode = defaults.string(forKey: modeKey)
            .flatMap(ScheduledFanMode.init(rawValue:)) ?? fallback.mode

        var schedule = DailyFanSchedule(
            isEnabled: defaults.bool(forKey: enabledKey),
            startMinutes: start,
            endMinutes: end,
            mode: mode
        )

        // Corrupted or legacy values must never create an ambiguous always-on rule.
        if !schedule.isValid {
            schedule = fallback
        }
        return schedule
    }

    static func save(_ schedule: DailyFanSchedule, to defaults: UserDefaults = .standard) {
        guard schedule.isValid else { return }
        defaults.set(schedule.isEnabled, forKey: enabledKey)
        defaults.set(schedule.startMinutes, forKey: startKey)
        defaults.set(schedule.endMinutes, forKey: endKey)
        defaults.set(schedule.mode.rawValue, forKey: modeKey)
    }

    private static func integer(forKey key: String, from defaults: UserDefaults) -> Int? {
        (defaults.object(forKey: key) as? NSNumber)?.intValue
    }
}
