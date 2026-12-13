import Foundation

public struct ParsedReminder: Equatable {
    public var title: String
    public var due: Date?
    /// False when the text named a day but no time of day.
    public var hasTime: Bool

    public init(title: String, due: Date?, hasTime: Bool) {
        self.title = title
        self.due = due
        self.hasTime = hasTime
    }
}

public enum DateParser {
    /// Turns highlighted text such as "Call Sam next Thursday at 3" into a reminder draft.
    public static func parse(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> ParsedReminder {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let full = NSRange(trimmed.startIndex..., in: trimmed)
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue),
              let match = detector.firstMatch(in: trimmed, options: [], range: full),
              var due = match.date,
              let range = Range(match.range, in: trimmed)
        else {
            return ParsedReminder(title: trimmed, due: nil, hasTime: false)
        }

        let phrase = String(trimmed[range])
        let hasTime = mentionsTime(phrase)

        if hasTime, let hour = bareHour(in: phrase), hour >= 1, hour <= 7 {
            // "at 3" almost always means the afternoon for a reminder.
            due = setting(hour: hour + 12, on: due, phrase: phrase, calendar: calendar)
        } else if !hasTime {
            // A day with no time gets a sensible morning alert rather than the detector's noon.
            due = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: due) ?? due
        }

        // A time that already passed today means the next occurrence of that time.
        if due < now, calendar.isDate(due, inSameDayAs: now), !mentionsToday(phrase) {
            due = calendar.date(byAdding: .day, value: 1, to: due) ?? due
        }

        let title = cleanTitle(String(trimmed[..<range.lowerBound]) + " " + String(trimmed[range.upperBound...]))
        return ParsedReminder(title: title.isEmpty ? trimmed : title, due: due, hasTime: hasTime)
    }

    static func mentionsTime(_ phrase: String) -> Bool {
        let pattern = #"(?i)\b(\d{1,2}:\d{2}|\d{1,2}\s*(am|pm|a\.m\.|p\.m\.)|at\s+\d{1,2}|noon|midnight|morning|afternoon|evening|tonight)\b"#
        return phrase.range(of: pattern, options: .regularExpression) != nil
    }

    private static func mentionsToday(_ phrase: String) -> Bool {
        phrase.range(of: #"(?i)\b(today|tonight)\b"#, options: .regularExpression) != nil
    }

    /// The hour from a time with no am/pm marker, such as "at 3" or "3:30". Nil when am/pm is stated.
    static func bareHour(in phrase: String) -> Int? {
        if phrase.range(of: #"(?i)\d\s*(am|pm|a\.m\.|p\.m\.)"#, options: .regularExpression) != nil { return nil }
        guard let regex = try? NSRegularExpression(pattern: #"(?i)\b(?:at\s+)?(\d{1,2})(?::\d{2})?\b(?!\s*(?:st|nd|rd|th))"#),
              let timeRange = phrase.range(of: #"(?i)(at\s+\d{1,2}(:\d{2})?|\b\d{1,2}:\d{2})"#, options: .regularExpression)
        else { return nil }
        let timeText = String(phrase[timeRange])
        let ns = NSRange(timeText.startIndex..., in: timeText)
        guard let match = regex.firstMatch(in: timeText, range: ns),
              let hourRange = Range(match.range(at: 1), in: timeText)
        else { return nil }
        return Int(timeText[hourRange])
    }

    private static func setting(hour: Int, on date: Date, phrase: String, calendar: Calendar) -> Date {
        var minute = 0
        if let r = phrase.range(of: #":\d{2}"#, options: .regularExpression) {
            minute = Int(phrase[r].dropFirst()) ?? 0
        }
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: date) ?? date
    }

    private static func cleanTitle(_ raw: String) -> String {
        var title = raw.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        // Drop the connecting word the date phrase left behind: "Call Sam on" -> "Call Sam".
        title = title.replacingOccurrences(of: #"(?i)\s+(on|at|by|due|for|this|next)$"#, with: "", options: .regularExpression)
        return title.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
    }
}
