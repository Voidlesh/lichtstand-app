import Foundation

public enum StrengthMath {
    /// Geschätztes Einwiederholungsmaximum nach Epley: Gewicht × (1 + Wdh. / 30). Eine Wiederholung ist das Gewicht selbst.
    public static func oneRepMax(weight: Double, reps: Int) -> Double {
        guard weight.isFinite, weight > 0, reps > 0 else { return 0 }
        return reps == 1 ? weight : weight * (1 + Double(reps) / 30)
    }

    /// Bester Schätzwert eines Trainings. Über 12 Wiederholungen ist die Formel zu ungenau.
    static func best(_ sets: [StrengthSet]) -> Double? {
        sets.filter { $0.done && $0.kind != .warmup && $0.weightKg > 0 && (1...12).contains($0.reps) }.map { oneRepMax(weight: $0.weightKg, reps: $0.reps) }.max()
    }

    public static func progress(for exerciseID: String, in sessions: [StrengthSession]) -> ExerciseProgress {
        var strength: [Sample] = [], volume: [Sample] = [], last: [StrengthSet] = []
        for s in sessions.sorted(by: { $0.start < $1.start }) {
            let sets = s.blocks.filter { $0.exerciseID == exerciseID }.flatMap(\.sets).filter(\.done)
            guard !sets.isEmpty else { continue }
            last = sets
            if let b = best(sets) { strength.append(Sample(s.start, b)) }
            let kg = sets.filter { $0.kind != .warmup }.reduce(0) { $0 + $1.weightKg * Double($1.reps) }
            if kg > 0 { volume.append(Sample(s.start, kg)) }
        }
        return ExerciseProgress(exerciseID: exerciseID, bestOneRepMax: strength.map(\.value).max(), oneRepMaxCurve: strength, volumeCurve: volume, lastSets: last)
    }

    /// Der passende Satz vom letzten Mal: gleiche Art, gleiche Stelle.
    public static func previous(for set: StrengthSet, in sets: [StrengthSet], last: [StrengthSet]) -> StrengthSet? {
        let same = sets.filter { $0.kind == set.kind }, before = last.filter { $0.kind == set.kind }
        guard let index = same.firstIndex(where: { $0.id == set.id }), index < before.count else { return nil }
        return before[index]
    }

    /// Vorlage mit den Gewichten und Wiederholungen vom letzten Mal, Satzart für Satzart. Kennungen und Pausen bleiben.
    /// Wurden zuletzt weniger Sätze geschafft, übernehmen die übrigen das Gewicht, wenn sie genauso schwer geplant sind.
    public static func filled(_ block: ExerciseBlock, from sessions: [StrengthSession]) -> ExerciseBlock {
        let last = progress(for: block.exerciseID, in: sessions).lastSets
        var result = block, carried: [SetKind: (planned: Double, used: Double)] = [:]
        for i in block.sets.indices {
            let set = block.sets[i]
            result.sets[i].done = false
            guard let before = previous(for: set, in: block.sets, last: last) else {
                if let weight = carried[set.kind], weight.planned == set.weightKg { result.sets[i].weightKg = weight.used }
                continue
            }
            carried[set.kind] = (set.weightKg, before.weightKg)
            result.sets[i].weightKg = before.weightKg; result.sets[i].reps = before.reps; result.sets[i].seconds = before.seconds ?? block.sets[i].seconds
        }
        return result
    }
    public static func filled(_ routine: Routine, from sessions: [StrengthSession]) -> Routine {
        var result = routine
        result.blocks = routine.blocks.map { filled($0, from: sessions) }
        return result
    }

    /// Scheiben je Seite, schwerste zuerst. `available` sind die vorhandenen Größen, jede beliebig oft.
    /// Geht das Gewicht nicht genau auf, kommt die nächstkleinere mögliche Beladung heraus.
    public static func plates(for total: Double, bar: Double, available: [Double]) -> [Double] {
        let unit = 0.05
        guard total.isFinite, bar.isFinite, total > bar else { return [] }
        let perSide: Double = min(total - bar, 1000) / 2
        let target = Int((perSide / unit + 1e-6).rounded(.down))
        let sizes = Set(available.filter { $0.isFinite && $0 >= unit }).sorted(by: >).map { (kg: $0, units: Int(($0 / unit).rounded())) }
        guard target > 0, !sizes.isEmpty else { return [] }
        // Wenigste Scheiben je erreichbarem Gewicht, bei Gleichstand die schwerere zuletzt gewählte Scheibe.
        var fewest = [Int](repeating: .max, count: target + 1), choice = [Int](repeating: -1, count: target + 1)
        fewest[0] = 0
        for w in 1...target {
            for (i, s) in sizes.enumerated() where s.units <= w && fewest[w - s.units] != .max && fewest[w - s.units] + 1 < fewest[w] {
                fewest[w] = fewest[w - s.units] + 1; choice[w] = i
            }
        }
        guard var w = fewest.lastIndex(where: { $0 != .max }) else { return [] }
        var result: [Double] = []
        while w > 0 { let s = sizes[choice[w]]; result.append(s.kg); w -= s.units }
        return result.sorted(by: >)
    }
}

enum StrengthSummary {
    static func report(_ sessions: [StrengthSession], days: [DayContext], library: (String) -> Exercise?, now: Date, calendar: Calendar) -> StrengthReport? {
        guard let first = sessions.map(\.start).min() else { return nil }
        let weekAgo = now.addingTimeInterval(-7 * 86_400)
        var weekly: [Muscle: Double] = [:], fatigue: [Muscle: Double] = [:]
        for s in sessions where s.start > now.addingTimeInterval(-14 * 86_400) {
            let hours = max(0, now.timeIntervalSince(s.end ?? s.start) / 3600), effort = Maths.clamp((s.effort ?? 7) / 7, 0.4, 1.4)
            for block in s.blocks {
                guard let e = library(block.exerciseID) else { continue }
                let sets = Double(block.sets.filter { $0.done && $0.kind != .warmup }.count)
                guard sets > 0 else { continue }
                for (muscles, share) in [(e.primary, 1.0), (e.secondary.filter { !e.primary.contains($0) }, 0.5)] {
                    for m in Set(muscles) {
                        if s.start > weekAgo { weekly[m, default: 0] += sets * share }
                        fatigue[m, default: 0] += sets * share * effort * exp(-hours / m.recoveryHours)
                    }
                }
            }
        }
        // Ausdauer belastet Muskeln mit: 40 Rohpunkte entsprechen etwa einem harten Satz.
        for d in days where d.end > now.addingTimeInterval(-14 * 86_400) {
            for item in d.load?.byKind ?? [] {
                let hours = max(0, now.timeIntervalSince(item.end) / 3600)
                for (m, share) in item.kind.muscleShares { fatigue[m, default: 0] += item.points / 40 * share * exp(-hours / m.recoveryHours) }
            }
        }
        let freshness = Dictionary(uniqueKeysWithValues: Muscle.allCases.map { ($0, Maths.clamp(exp(-(fatigue[$0] ?? 0) / 7), 0, 1)) })

        let monday = DayKey(now, calendar: calendar).monday, firstMonday = DayKey(first, calendar: calendar).monday
        var volume: [Int: Double] = [:]
        for s in sessions { volume[DayKey(s.start, calendar: calendar).monday.number, default: 0] += s.volumeKg }
        let weeks = stride(from: max(firstMonday.number, monday.number - 77), through: monday.number, by: 7).map { n in
            Sample(DayKey(number: n).start(calendar), volume[n] ?? 0)
        }
        return StrengthReport(weeklySets: weekly, muscleFreshness: freshness, weeklyVolume: weeks)
    }
}

extension Muscle {
    /// Zeitkonstante der Erholung in Stunden, große Muskeln brauchen länger (eigene Festlegung).
    var recoveryHours: Double { size >= 1 ? 38 : 28 }
}

extension WorkoutKind {
    /// Welche Muskeln eine Ausdauerbelastung mitbeansprucht (Anteil 0…1).
    var muscleShares: [(Muscle, Double)] {
        switch self {
        case .running, .football, .tennis, .hiit: return [(.quads, 1), (.hamstrings, 0.8), (.calves, 1), (.glutes, 0.8)]
        case .walking, .hiking: return [(.quads, 0.6), (.calves, 0.8), (.glutes, 0.6)]
        case .cycling: return [(.quads, 1), (.glutes, 0.8), (.calves, 0.4)]
        case .swimming: return [(.lats, 1), (.shoulders, 1), (.triceps, 0.5), (.upperBack, 0.6)]
        case .rowing: return [(.lats, 0.8), (.upperBack, 0.8), (.quads, 0.8), (.lowerBack, 0.6)]
        case .handball: return [(.quads, 0.9), (.calves, 0.9), (.glutes, 0.7), (.hamstrings, 0.7), (.adductors, 0.7), (.shoulders, 0.7)]
        case .strength, .yoga, .core, .mobility, .other: return []
        }
    }
}
