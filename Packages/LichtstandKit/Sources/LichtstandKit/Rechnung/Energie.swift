import Foundation

/// Energiereserve 0…100, läuft ohne Neustart über alle Tage. Rechnet in Viertelstunden.
enum EnergyModel {
    /// Schlaf füllt die Lücke bis 100 je Stunde um diesen Anteil (bei normaler Schlafqualität).
    static let sleepRate = 0.22
    static let restRate = 0.06                 // Ruhe mit Stress 0
    static let awakeDrain = 1.5                // Punkte je Stunde Wachsein
    static let stressDrain = 0.07              // je Stunde und Stresspunkt über 25
    static let loadDrain = 0.10                // je Rohpunkt Belastung

    /// Nahe 0 entlädt sich die Reserve immer langsamer.
    static func brake(_ energy: Double) -> Double { 1 - exp(-max(0, energy) / 12) }

    static func quality(sleep: Double?, recovery: Double?) -> Double {
        guard let sleep else { return 0.8 }
        return Maths.clamp(0.55 + (sleep + (recovery ?? sleep)) / 2 * 0.006, 0.55, 1.15)
    }

    static func asleep(_ energy: Double, hours: Double, quality: Double) -> Double {
        energy + (100 - energy) * (1 - exp(-sleepRate * quality * hours))
    }

    static func awake(_ energy: Double, hours: Double, stress: Double, load: Double) -> Double {
        let charge = stress < 25 ? (100 - energy) * restRate * (25 - stress) / 25 * hours : 0
        let drain = (awakeDrain + max(0, stress - 25) * stressDrain) * hours + load * loadDrain
        return Maths.clamp(energy + charge - drain * brake(energy), 0, 100)
    }

    private enum Phase { case awake, main(Int), nap(Int), assumed }

    static func run(_ days: inout [DayContext], now: Date) {
        var energy = 50.0, hasSleep = false
        var pending = (charged: 0.0, drained: 0.0, isOpen: false)
        var recentStress: [Double] = []

        for i in days.indices {
            let day = days[i]
            if i > 0 {
                // Tage ohne jede Messung: Die Reserve nähert sich der Mitte, halbiert den Abstand je Tag.
                let gap = day.number - days[i - 1].number - 1
                if gap > 0 { energy = 50 + (energy - 50) * pow(0.5, Double(gap)); pending = (0, 0, false) }
            }
            let next = i + 1 < days.count && days[i + 1].number == day.number + 1 ? days[i + 1] : nil
            hasSleep = hasSleep || day.night != nil
            let typicalStress = Maths.mean(recentStress) ?? 35

            let phases = phases(of: day, index: i, next: next)
            var totals = pending.isOpen ? (pending.charged, pending.drained) : (0.0, 0.0)
            pending = (0, 0, false)
            var curve: [Sample] = [], atWake: Double?
            for b in 0..<day.binCount {
                let from = day.start.addingTimeInterval(Double(b) * DayContext.binSeconds)
                guard from < day.limit else { break }
                if b % 2 == 0 { curve.append(Sample(from, energy)) }
                let hours = min(day.limit.timeIntervalSince(from), DayContext.binSeconds) / 3600
                let before = energy
                var belongsToNext = false
                switch phases[b] {
                case .main(let owner):
                    let r = days[owner].report
                    energy = asleep(energy, hours: hours, quality: quality(sleep: r.sleep?.score, recovery: r.recovery?.score))
                    belongsToNext = owner != i
                case .nap: energy = asleep(energy, hours: hours, quality: 0.9)
                case .assumed: energy = asleep(energy, hours: hours, quality: 0.8)
                case .awake:
                    let stress = b < day.stressBins.count ? day.stressBins[b] : nil
                    energy = awake(energy, hours: hours, stress: stress ?? typicalStress, load: day.load.map { b < $0.bins.count ? $0.bins[b] : 0 } ?? 0)
                }
                let change = energy - before
                if belongsToNext || pending.isOpen {
                    pending = (pending.charged + max(0, change), pending.drained + max(0, -change), true)
                } else {
                    totals = (totals.0 + max(0, change), totals.1 + max(0, -change))
                }
                switch phases[b] {
                case .main(let owner) where owner == i: atWake = energy
                case .assumed: atWake = energy
                default: break
                }
            }
            if curve.last?.date != day.limit { curve.append(Sample(day.limit, energy)) }
            if let average = day.report.stress?.average { recentStress = Array((recentStress + [average]).suffix(7)) }

            let measured = day.night != nil || !day.record.heartRate.isEmpty || day.load?.hasData == true
            guard hasSleep, measured else { continue }
            let isToday = now >= day.start && now < day.end
            let forecast = isToday ? forecast(from: energy, day: day, stress: Maths.mean(recentStress) ?? 35) : []
            days[i].report.energy = EnergyReport(current: energy, atWake: atWake ?? curve.first?.value ?? energy, charged: totals.0, drained: totals.1,
                                                 headline: headline(energy, isToday: isToday, hasNight: day.night != nil), curve: curve, forecast: forecast)
        }
    }

    private static func phases(of day: DayContext, index: Int, next: DayContext?) -> [Phase] {
        var result = [Phase](repeating: .awake, count: day.binCount)
        func mark(_ session: SleepSession, _ phase: Phase) {
            for s in session.segments where s.stage.isAsleep {
                for b in result.indices {
                    let middle = day.start.addingTimeInterval((Double(b) + 0.5) * DayContext.binSeconds)
                    if middle >= s.start && middle < s.end { result[b] = phase }
                }
            }
        }
        if day.night != nil, let s = day.record.sleep { mark(s, .main(index)) }
        for nap in day.record.naps { mark(nap, .nap(index)) }
        if let next, next.night != nil, let s = next.record.sleep { mark(s, .main(index + 1)) }
        // Nacht nicht gemessen: übliche Nacht bis 7 Uhr annehmen, sobald diese Uhrzeit vorbei ist.
        if day.night == nil, day.limit.timeIntervalSince(day.start) >= 7 * 3600 {
            for b in result.indices where b < 28 { if case .awake = result[b] { result[b] = .assumed } }
        }
        return result
    }

    /// Rest des Tages mit üblichem Stress und ohne weiteres Training, ab der empfohlenen Schlafenszeit wieder ladend.
    private static func forecast(from energy: Double, day: DayContext, stress: Double) -> [Sample] {
        guard day.limit < day.end else { return [] }
        var energy = energy, date = day.limit, result = [Sample(day.limit, energy)]
        let bedtime = day.report.sleep?.tonight.bedtime
        while date < day.end {
            let elapsed = date.timeIntervalSince(day.start)
            let step = min((floor(elapsed / 1800 + 1e-6) + 1) * 1800 - elapsed, day.end.timeIntervalSince(date))
            let hours = step / 3600
            if let bedtime, bedtime > day.limit, date >= bedtime { energy = asleep(energy, hours: hours, quality: 0.8) } else {
                energy = awake(energy, hours: hours, stress: max(25, stress), load: 0)
            }
            date = date.addingTimeInterval(step)
            result.append(Sample(date, energy))
        }
        return result
    }

    private static func headline(_ e: Double, isToday: Bool, hasNight: Bool) -> String {
        if !hasNight { return "Nacht nicht gemessen, Stand geschätzt" }
        if !isToday { return e >= 40 ? "Mit Reserve in den Abend" : "Reserve gut genutzt" }
        return e >= 70 ? "Volle Reserve" : e >= 45 ? "Genug für den Tag" : e >= 25 ? "Teil dir die Kraft ein" : "Zeit zum Auftanken"
    }
}
