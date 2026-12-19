import Foundation

/// The very few words EXIST ever says. French, lowercase, quiet.
/// Formatting is done by hand so it never depends on the device locale.
public enum Phrases {
    /// Shown once, on the first launch, before the first light.
    public static let firstLaunchHint = "touche le vide. reste."

    /// Name of the VoiceOver action that gives birth to a light.
    public static let accessibilityBirthAction = "Faire naître une lumière"

    static let narrowNoBreakSpace = "\u{202F}"
    static let months = ["janvier", "février", "mars", "avril", "mai", "juin",
                         "juillet", "août", "septembre", "octobre", "novembre", "décembre"]

    /// "1 lumière", "1 247 lumières".
    public static func lights(_ count: Int) -> String {
        "\(grouped(count)) \(count > 1 ? "lumières" : "lumière")"
    }

    /// The only figure of the whole app: "1 247 lumières · depuis le 3 mars 2026".
    public static func infoLine(count: Int, since firstLight: Date?, calendar: Calendar = .current) -> String {
        guard let firstLight, count > 0 else { return "aucune lumière" }
        return "\(lights(count).lowercased()) · depuis le \(day(firstLight, calendar: calendar, withYear: true))"
    }

    /// VoiceOver description of the whole scene.
    /// "Ta constellation compte 312 lumières. La plus récente est née ce soir, à 21 h 14."
    public static func accessibilitySummary(count: Int, lastLight: Date?, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard count > 0, let lastLight else {
            return "Le vide. Touche et reste pour faire naître une première lumière."
        }
        let total = count == 1 ? "Ta constellation compte une lumière." : "Ta constellation compte \(lights(count))."
        let who = count == 1 ? "Elle est née" : "La plus récente est née"
        return "\(total) \(who) \(moment(lastLight, now: now, calendar: calendar))."
    }

    /// "ce soir, à 21 h 14", "hier, à 8 h 05", "le 3 mars, à 23 h 40".
    public static func moment(_ date: Date, now: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        let hour = c.hour ?? 0, minute = c.minute ?? 0
        let time = "à \(hour) h \(minute < 10 ? "0" : "")\(minute)"
        if calendar.isDate(date, inSameDayAs: now) {
            let part: String
            switch hour {
            case 0..<5: part = "cette nuit"
            case 5..<12: part = "ce matin"
            case 12..<18: part = "cet après-midi"
            default: part = "ce soir"
            }
            return "\(part), \(time)"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "hier, \(time)"
        }
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        return "le \(day(date, calendar: calendar, withYear: !sameYear)), \(time)"
    }

    static func day(_ date: Date, calendar: Calendar, withYear: Bool) -> String {
        let c = calendar.dateComponents([.day, .month, .year], from: date)
        let dayNumber = c.day ?? 1
        let dayText = dayNumber == 1 ? "1er" : "\(dayNumber)"
        let month = months[((c.month ?? 1) - 1) % 12]
        return withYear ? "\(dayText) \(month) \(c.year ?? 0)" : "\(dayText) \(month)"
    }

    /// French digit grouping with a narrow no-break space: 1 247, 12 480.
    static func grouped(_ value: Int) -> String {
        let digits = String(abs(value))
        var groups: [Substring] = []
        var end = digits.endIndex
        while end > digits.startIndex {
            let start = digits.index(end, offsetBy: -3, limitedBy: digits.startIndex) ?? digits.startIndex
            groups.insert(digits[start..<end], at: 0)
            end = start
        }
        return (value < 0 ? "-" : "") + groups.joined(separator: narrowNoBreakSpace)
    }
}
