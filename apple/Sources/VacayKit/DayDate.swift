import Foundation

/// A calendar day as sent by the API: a plain "YYYY-MM-DD" string.
///
/// Deliberately not a `Date`: there is no time and no time zone involved, so all
/// calendar math (weekday, days in month) is done with integer arithmetic.
public struct DayDate: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    /// Creates a day, returning nil if it does not exist (e.g. Feb 30).
    public init?(year: Int, month: Int, day: Int) {
        guard (1...12).contains(month),
              (1...DayDate.daysInMonth(year: year, month: month)).contains(day) else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    /// Parses a strict "YYYY-MM-DD" string.
    public init?(_ string: String) {
        let parts = string.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        self.init(year: y, month: m, day: d)
    }

    /// The wire format, "YYYY-MM-DD".
    public var string: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    public var description: String { string }

    /// 0 = Sunday ... 6 = Saturday (Sakamoto's algorithm, proleptic Gregorian).
    public var weekday: Int {
        let t = [0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4]
        let y = month < 3 ? year - 1 : year
        return (y + y / 4 - y / 100 + y / 400 + t[month - 1] + day) % 7
    }

    public static func isLeapYear(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
    }

    public static func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 2: return isLeapYear(year) ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }

    public static func < (lhs: DayDate, rhs: DayDate) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let value = DayDate(raw) else {
            throw DecodingError.dataCorruptedError(
                in: container, debugDescription: "Expected YYYY-MM-DD date, got \(raw)")
        }
        self = value
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(string)
    }
}

/// The days of one month laid out for a Sunday-first week grid.
public struct MonthGrid: Identifiable, Sendable {
    public let year: Int
    public let month: Int
    public var id: Int { year * 100 + month }

    public init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    public static let monthNames = [
        "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December",
    ]
    public static let weekdaySymbols = ["S", "M", "T", "W", "T", "F", "S"]

    public var title: String { MonthGrid.monthNames[month - 1] }

    /// Number of empty cells before day 1 in a Sunday-first grid.
    public var leadingBlanks: Int { DayDate(year: year, month: month, day: 1)!.weekday }

    public var days: [DayDate] {
        (1...DayDate.daysInMonth(year: year, month: month)).map {
            DayDate(year: year, month: month, day: $0)!
        }
    }

    /// Grid cells: nil for leading blanks, then each day of the month.
    public var cells: [DayDate?] {
        Array(repeating: nil, count: leadingBlanks) + days.map { Optional($0) }
    }

    public static func year(_ year: Int) -> [MonthGrid] {
        (1...12).map { MonthGrid(year: year, month: $0) }
    }
}
