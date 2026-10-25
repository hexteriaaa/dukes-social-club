//
//  ClubTime.swift
//  Dukes
//
//  The club's clock. Every date the club sets — free-trial end dates, the
//  member-since year, "ends in 5 days" — is a New York calendar date,
//  wherever the phone happens to be. The database uses the same rule
//  (America/New_York), so a trial picked as "Jan 1" ends at the start of
//  Jan 1 in New York and reads "Jan 1" on every device.
//

import Foundation

enum ClubTime {

    static let timeZone = TimeZone(identifier: "America/New_York") ?? .current

    /// A Gregorian calendar on New York time.
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    /// Midnight at the start of today, New York time.
    static func startOfToday(now: Date = Date()) -> Date {
        calendar.startOfDay(for: now)
    }

    /// Midnight at the start of tomorrow, New York time: the earliest a
    /// free trial may end (the server rejects today or earlier).
    static var tomorrow: Date {
        calendar.date(byAdding: .day, value: 1, to: startOfToday()) ?? Date()
    }

    static var currentYear: Int {
        calendar.component(.year, from: Date())
    }

    /// Jan 1 of next year, New York time.
    static var startOfNextYear: Date {
        calendar.date(from: DateComponents(year: currentYear + 1, month: 1, day: 1)) ?? tomorrow
    }

    /// Whole New York calendar days from today until the day of `date`
    /// (0 = today, 1 = tomorrow). Negative once the day has passed.
    static func daysUntil(_ date: Date, now: Date = Date()) -> Int {
        let calendar = calendar
        let from = calendar.startOfDay(for: now)
        let to = calendar.startOfDay(for: date)
        return calendar.dateComponents([.day], from: from, to: to).day ?? 0
    }

    // MARK: Postgres `date` values

    /// "2027-01-01": how a New York calendar day is sent to a `date`
    /// parameter (and remembered on the device).
    static func dayString(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Midnight New York time on the day "2027-01-01" names, or nil.
    static func date(fromDayString string: String) -> Date? {
        let parts = string.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    // MARK: Display

    /// "Jan 1" — with the year added ("Jan 1, 2028") when the day is roughly
    /// a year or more from today, so it can't be misread.
    static func shortDate(_ date: Date) -> String {
        let style = Date.FormatStyle(timeZone: timeZone).month(.abbreviated).day()
        if abs(daysUntil(date)) > 330 {
            return date.formatted(style.year())
        }
        return date.formatted(style)
    }

    /// "Jan 1, 2027".
    static func longDate(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(timeZone: timeZone).month(.abbreviated).day().year())
    }
}

/// The free-trial end date an admin last chose on this phone, offered as the
/// default the next time (the approval sheet and the trial-date sheets share
/// it). Falls back to Jan 1 of next year once the remembered day has passed.
enum TrialEndDefault {
    private static let key = "dukes.admin.lastTrialEndDay"

    static var suggested: Date {
        if let stored = UserDefaults.standard.string(forKey: key),
           let date = ClubTime.date(fromDayString: stored),
           date >= ClubTime.tomorrow {
            return date
        }
        return ClubTime.startOfNextYear
    }

    static func remember(_ date: Date) {
        UserDefaults.standard.set(ClubTime.dayString(date), forKey: key)
    }
}
