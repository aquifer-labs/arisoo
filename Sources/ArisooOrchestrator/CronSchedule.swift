import ArisooCore
import Foundation

/// Numeric five- or six-field cron in an IANA time zone.
public struct CronSchedule: Sendable {
  private let seconds: [Int]
  private let minutes: Set<Int>
  private let hours: Set<Int>
  private let days: Set<Int>
  private let months: Set<Int>
  private let weekdays: Set<Int>
  private let eitherDayCanMatch: Bool
  private let calendar: Calendar

  public init(_ expression: String, timeZone: TimeZone = .gmt) throws {
    let fields = expression.split(whereSeparator: \.isWhitespace)
    guard fields.count == 5 || fields.count == 6 else {
      throw ArisooError.invalidConfig("Cron requires five or six fields")
    }
    let offset = fields.count - 5
    seconds = try offset == 0 ? [0] : Self.parse(fields[0], in: 0...59).sorted()
    minutes = try Self.parse(fields[offset], in: 0...59)
    hours = try Self.parse(fields[offset + 1], in: 0...23)
    days = try Self.parse(fields[offset + 2], in: 1...31)
    months = try Self.parse(fields[offset + 3], in: 1...12)
    weekdays = try Set(Self.parse(fields[offset + 4], in: 0...7).map { $0 % 7 + 1 })
    eitherDayCanMatch = fields[offset + 2] != "*" && fields[offset + 4] != "*"
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    self.calendar = calendar
  }

  public init(_ expression: String, timezone: String) throws {
    guard let timeZone = TimeZone(identifier: timezone) else {
      throw ArisooError.invalidConfig("Unknown cron time zone: \(timezone)")
    }
    try self.init(expression, timeZone: timeZone)
  }

  /// Tests the local date and time against every field of the schedule.
  public func matches(_ date: Date) -> Bool {
    let fields = calendar.dateComponents(
      [.month, .day, .weekday, .hour, .minute, .second], from: date
    )
    guard let month = fields.month, let hour = fields.hour, let minute = fields.minute,
      let second = fields.second
    else { return false }
    return months.contains(month) && matchesDay(fields)
      && hours.contains(hour) && minutes.contains(minute) && seconds.contains(second)
  }

  /// Finds the first scheduled second strictly after the given instant.
  public func nextFire(after date: Date) -> Date? {
    guard date.timeIntervalSinceReferenceDate.isFinite,
      let limit = calendar.date(byAdding: .year, value: 400, to: date)
    else { return nil }

    var candidate = Date(
      timeIntervalSinceReferenceDate: floor(date.timeIntervalSinceReferenceDate) + 1
    )
    while candidate < limit {
      let fields = calendar.dateComponents([.month, .day, .weekday], from: candidate)
      guard let month = fields.month else { return nil }
      if !months.contains(month) {
        guard let interval = calendar.dateInterval(of: .month, for: candidate) else { return nil }
        candidate = interval.end
        continue
      }
      guard let day = calendar.dateInterval(of: .day, for: candidate) else { return nil }
      if matchesDay(fields) {
        // Walk elapsed time through DST gaps and repeated clock hours.
        while candidate < day.end {
          let time = calendar.dateComponents([.hour, .minute, .second], from: candidate)
          guard let hour = time.hour, let minute = time.minute, let second = time.second else {
            return nil
          }
          if hours.contains(hour), minutes.contains(minute),
            let nextSecond = seconds.first(where: { $0 >= second })
          {
            let fire = candidate.addingTimeInterval(Double(nextSecond - second))
            if matches(fire) { return fire }
          }
          candidate.addTimeInterval(Double(60 - second))
        }
      }
      candidate = day.end
    }
    return nil
  }

  private func matchesDay(_ fields: DateComponents) -> Bool {
    guard let day = fields.day, let weekday = fields.weekday else { return false }
    let dayMatches = days.contains(day)
    let weekdayMatches = weekdays.contains(weekday)
    return eitherDayCanMatch ? dayMatches || weekdayMatches : dayMatches && weekdayMatches
  }

  private static func parse(_ field: Substring, in bounds: ClosedRange<Int>) throws -> Set<Int> {
    let invalid = ArisooError.invalidConfig("Invalid cron field: \(field)")
    var values: Set<Int> = []
    for item in field.split(separator: ",", omittingEmptySubsequences: false) {
      let parts = item.split(separator: "/", omittingEmptySubsequences: false)
      guard parts.count <= 2,
        let step = parts.count == 1 ? 1 : Int(parts[1]), step > 0
      else { throw invalid }

      let range: ClosedRange<Int>
      if parts[0] == "*" {
        range = bounds
      } else {
        let limits = parts[0].split(separator: "-", omittingEmptySubsequences: false)
        guard limits.count <= 2, let first = Int(limits[0]), bounds.contains(first) else {
          throw invalid
        }
        let last = limits.count == 2
          ? Int(limits[1]) : (parts.count == 2 ? bounds.upperBound : first)
        guard let last, bounds.contains(last), first <= last else { throw invalid }
        range = first...last
      }
      // A step wider than the field simply selects the first value.
      values.formUnion(stride(from: range.lowerBound, through: range.upperBound, by: min(step, 60)))
    }
    return values
  }
}
