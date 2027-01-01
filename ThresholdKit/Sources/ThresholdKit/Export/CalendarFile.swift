import Foundation

/// The stays as an iCalendar file (RFC 5545), one event over whole days for each.
public enum CalendarFile {
    public struct Event: Hashable, Sendable {
        /// The same stay keeps the same identifier, so a second import corrects the event instead of adding one.
        public var uid: String
        public var first: Day, last: Day
        public var title: String
        public var notes: String
        /// Shown as not certain.
        public var isTentative: Bool
        public init(stay: Stay, title: String, notes: String = "", isTentative: Bool = false) {
            uid = "stay-\(stay.country.rawValue)-\(stay.first)@threshold"
            first = stay.first; last = stay.last
            self.title = title; self.notes = notes; self.isTentative = isTentative
        }
    }

    public static func text(_ events: [Event], calendarName: String, version: String, now: Date = Date()) -> String {
        let today = Day(now, in: .gmt), second = Int(now.timeIntervalSince1970.rounded(.down)) - today.number * 86_400
        let stamp = compact(today) + "T" + [second / 3_600, second / 60 % 60, second % 60].map(two).joined() + "Z"
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Threshold//Threshold \(escaped(version))//EN", "CALSCALE:GREGORIAN", "METHOD:PUBLISH",
                     "X-WR-CALNAME:\(escaped(calendarName))"]
        for event in events {
            lines += ["BEGIN:VEVENT", "UID:\(event.uid)", "DTSTAMP:\(stamp)",
                      // It only has to grow: a calendar keeps the event with the highest number.
                      "SEQUENCE:\(today.number)",
                      "DTSTART;VALUE=DATE:\(compact(event.first))",
                      // The end is the first day that is not in the event.
                      "DTEND;VALUE=DATE:\(compact(event.last.advanced(by: 1)))",
                      "SUMMARY:\(escaped(event.title))"]
            if !event.notes.isEmpty { lines.append("DESCRIPTION:\(escaped(event.notes))") }
            // A stay must not make its owner look busy for weeks.
            lines += ["STATUS:\(event.isTentative ? "TENTATIVE" : "CONFIRMED")", "TRANSP:TRANSPARENT", "END:VEVENT"]
        }
        lines.append("END:VCALENDAR")
        return lines.map { folded($0) + "\r\n" }.joined()
    }

    private static func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
    private static func compact(_ day: Day) -> String { day.description.replacingOccurrences(of: "-", with: "") }

    static func escaped(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        for c in text.replacingOccurrences(of: "\r\n", with: "\n").unicodeScalars {
            switch c {
            case "\\", ";", ",": out.append("\\"); out.append(c)
            case "\n", "\r": out.append("\\"); out.append("n")
            case _ where c.value < 32 || c.value == 127: break
            default: out.append(c)
            }
        }
        return String(out)
    }

    /// A line holds 75 bytes at most; the next one starts with a space. A character is never cut, so that a flag stays whole.
    static func folded(_ line: String) -> String {
        var out = "", room = 75
        for c in line {
            let size = c.utf8.count
            if size > room { out += "\r\n "; room = 74 }
            out.append(c)
            room -= size
        }
        return out
    }
}
