import Foundation

/// Verteilt eine ganze Zahl nach Anteilen, sodass die gerundeten Teile zusammen genau `total` ergeben (größte Reste zuerst).
public enum WholeShares {
    public static func split(_ values: [Double], total: Int) -> [Int] {
        let clean = values.map { $0.isFinite ? max($0, 0) : 0 }, sum = clean.reduce(0, +)
        guard sum > 0, total > 0 else { return values.map { _ in 0 } }
        let exact = clean.map { $0 / sum * Double(total) }
        var whole = exact.map { Int($0) }
        let byRest = exact.indices.sorted { (exact[$0] - Double(whole[$0]), $1) > (exact[$1] - Double(whole[$1]), $0) }
        for index in byRest.prefix(max(total - whole.reduce(0, +), 0)) { whole[index] += 1 }
        return whole
    }
}

/// Kleine Rechenhilfen. Nichts hiervon darf NaN oder unendlich liefern.
enum Maths {
    static func clamp(_ x: Double, _ low: Double, _ high: Double) -> Double {
        guard x.isFinite else { return x == .infinity ? high : low }
        return min(max(x, low), high)
    }

    /// Stückweise lineare Kurve durch aufsteigend sortierte Stützpunkte, außerhalb konstant.
    static func curve(_ x: Double, _ points: [(x: Double, y: Double)]) -> Double {
        guard let first = points.first, let last = points.last else { return 0 }
        guard x.isFinite else { return x == .infinity ? last.y : first.y }
        if x <= first.x { return first.y }
        if x >= last.x { return last.y }
        for i in 1..<points.count where x <= points[i].x {
            let a = points[i - 1], b = points[i]
            return b.x > a.x ? a.y + (b.y - a.y) * (x - a.x) / (b.x - a.x) : b.y
        }
        return last.y
    }

    static func mean(_ values: [Double]) -> Double? { values.isEmpty ? nil : values.reduce(0, +) / Double(values.count) }

    /// Stichproben-Standardabweichung, 0 bei weniger als zwei Werten.
    static func deviation(_ values: [Double]) -> Double {
        guard values.count > 1, let m = mean(values) else { return 0 }
        return (values.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(values.count - 1)).squareRoot()
    }

    static func quantile(_ values: [Double], _ q: Double) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted(), position = clamp(q, 0, 1) * Double(sorted.count - 1)
        let low = Int(position), high = min(low + 1, sorted.count - 1)
        return sorted[low] + (sorted[high] - sorted[low]) * (position - Double(low))
    }

    /// Mittlere Uhrzeit in Minuten seit Mitternacht (kreisförmig, 23:50 und 00:10 ergeben 0:00).
    static func meanTimeOfDay(_ minutes: [Double]) -> Double? {
        guard !minutes.isEmpty else { return nil }
        let angles = minutes.map { $0 / 1440 * 2 * .pi }
        let x = angles.reduce(0) { $0 + cos($1) }, y = angles.reduce(0) { $0 + sin($1) }
        guard abs(x) + abs(y) > 1e-6 else { return minutes.last }
        let angle = atan2(y, x)
        return (angle < 0 ? angle + 2 * .pi : angle) / (2 * .pi) * 1440
    }

    // MARK: Welch-Test

    struct Comparison { var difference: Double, t: Double, degreesOfFreedom: Double, pValue: Double }

    /// Zweiseitiger Welch-Test. `minimumDeviation` verhindert eine Division durch 0 bei identischen Werten.
    static func welch(_ a: [Double], _ b: [Double], minimumDeviation: Double = 1e-6) -> Comparison? {
        guard a.count > 1, b.count > 1, let ma = mean(a), let mb = mean(b) else { return nil }
        let sa = max(deviation(a), minimumDeviation), sb = max(deviation(b), minimumDeviation)
        let va = sa * sa / Double(a.count), vb = sb * sb / Double(b.count)
        let t = (ma - mb) / (va + vb).squareRoot()
        let df = (va + vb) * (va + vb) / (va * va / Double(a.count - 1) + vb * vb / Double(b.count - 1))
        return Comparison(difference: ma - mb, t: t, degreesOfFreedom: df, pValue: twoSidedP(t: t, df: df))
    }

    static func twoSidedP(t: Double, df: Double) -> Double {
        clamp(incompleteBeta(df / (df + t * t), df / 2, 0.5), 0, 1)
    }

    /// Regularisierte unvollständige Betafunktion über den Kettenbruch nach Lentz.
    static func incompleteBeta(_ x: Double, _ a: Double, _ b: Double) -> Double {
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }
        let gammas: Double = lgamma(a + b) - lgamma(a) - lgamma(b)
        let powers: Double = a * log(x) + b * log(1 - x)
        let front: Double = exp(gammas + powers), turn: Double = (a + 1) / (a + b + 2)
        if x < turn { return front * betaFraction(x, a, b) / a }
        return 1 - front * betaFraction(1 - x, b, a) / b
    }

    private static func betaFraction(_ x: Double, _ a: Double, _ b: Double) -> Double {
        let tiny = 1e-300
        func safe(_ v: Double) -> Double { abs(v) < tiny ? tiny : v }
        var c = 1.0, d = 1 / safe(1 - (a + b) * x / (a + 1)), h = d
        for m in 1...300 {
            let m = Double(m)
            let even = m * (b - m) * x / ((a + 2 * m - 1) * (a + 2 * m))
            d = 1 / safe(1 + even * d); c = safe(1 + even / c); h *= d * c
            let odd = -(a + m) * (a + b + m) * x / ((a + 2 * m) * (a + 2 * m + 1))
            d = 1 / safe(1 + odd * d); c = safe(1 + odd / c)
            let step = d * c
            h *= step
            if abs(step - 1) < 1e-12 { break }
        }
        return h
    }
}

/// Mittel und Streuung eines persönlichen Vergleichszeitraums.
struct Stats: Equatable {
    var count: Int, mean: Double, deviation: Double

    /// Streuung, bei wenigen Nächten zum typischen Wert `prior` hingezogen (wirkt wie fünf zusätzliche Nächte).
    /// Dadurch gibt es auch bei Streuung 0 keine Division durch 0 und keine übertriebenen Ausschläge.
    func shrunkDeviation(prior: Double) -> Double {
        ((Double(count) * deviation * deviation + 5 * prior * prior) / Double(count + 5)).squareRoot()
    }
    func z(_ value: Double, prior: Double) -> Double { (value - mean) / shrunkDeviation(prior: prior) }
}

/// Gleitender Vergleichszeitraum. Werte kommen in Tagesfolge, gelesen wird nur das Fenster davor.
struct Baseline {
    private var entries: [(day: Int, value: Double)] = []

    mutating func add(_ day: Int, _ value: Double?) {
        guard let value, value.isFinite else { return }
        entries.append((day, value))
    }

    /// Werte der `window` Tage vor `day`, ohne `day` selbst.
    func values(before day: Int, window: Int = 60) -> [Double] { aged(before: day, window: window).map(\.value) }

    /// Wie `values`, mit Alter in Tagen (1 = Vortag), jüngste zuerst.
    func aged(before day: Int, window: Int = 60) -> [(age: Int, value: Double)] {
        var result: [(age: Int, value: Double)] = []
        for entry in entries.reversed() where entry.day < day {
            if entry.day < day - window { break }
            result.append((day - entry.day, entry.value))
        }
        return result
    }

    func stats(before day: Int, window: Int = 60, minimum: Int = 1) -> Stats? {
        let v = values(before: day, window: window)
        guard v.count >= max(1, minimum), let m = Maths.mean(v) else { return nil }
        return Stats(count: v.count, mean: m, deviation: Maths.deviation(v))
    }
}

extension DayKey {
    /// Fortlaufende Tagesnummer ohne Kalender und Zeitzone (0 = 1. Januar 1970).
    package var number: Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400, yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        return era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
    }

    package init(number: Int) {
        let z = number + 719_468, era = (z >= 0 ? z : z - 146_096) / 146_097, doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100), mp = (5 * doy + 2) / 153
        let m = mp < 10 ? mp + 3 : mp - 9
        self.init(year: yoe + era * 400 + (m <= 2 ? 1 : 0), month: m, day: doy - (153 * mp + 2) / 5 + 1)
    }

    /// 1 = Montag … 7 = Sonntag.
    package var weekday: Int { let r = (number + 3) % 7; return (r < 0 ? r + 7 : r) + 1 }
    /// Montag derselben Woche.
    package var monday: DayKey { DayKey(number: number - weekday + 1) }
}
