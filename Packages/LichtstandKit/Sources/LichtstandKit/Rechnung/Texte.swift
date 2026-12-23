import Foundation

/// Deutsche Zahlen und Zeiten für die Sätze des Rechenkerns. Eigene Formatierung, damit iOS, watchOS
/// und Linux dasselbe ausgeben.
enum Text {
    static func number(_ value: Double, _ digits: Int = 0) -> String {
        guard value.isFinite else { return "–" }
        let raw = String(format: "%.\(digits)f", abs(value))
        let parts = raw.split(separator: ".", omittingEmptySubsequences: false)
        var whole = "", count = 0
        for c in parts[0].reversed() {
            if count > 0, count % 3 == 0 { whole.append(".") }
            whole.append(c); count += 1
        }
        let text = String(whole.reversed()) + (parts.count > 1 ? "," + parts[1] : "")
        let isZero = !raw.contains { $0 != "0" && $0 != "." }
        return (value < 0 && !isZero ? "−" : "") + text
    }

    static func signed(_ value: Double, _ digits: Int = 0) -> String {
        let text = number(value, digits)
        return text.hasPrefix("−") || !text.contains(where: { "123456789".contains($0) }) ? text : "+" + text
    }

    static func duration(_ minutes: Double) -> String {
        guard minutes.isFinite else { return "–" }
        let m = Int(max(0, minutes).rounded())
        if m < 60 { return "\(m) Min." }
        return m % 60 == 0 ? "\(m / 60) Std." : "\(m / 60) Std. \(m % 60) Min."
    }

    /// Setzt einen Punkt, wenn der Satz nicht schon mit einem endet („8 Std. 40 Min.“).
    static func sentence(_ text: String) -> String { text.hasSuffix(".") ? text : text + "." }

    static func percent(_ fraction: Double) -> String { number(fraction * 100) + " %" }

    static func time(_ date: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    static func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }
}
