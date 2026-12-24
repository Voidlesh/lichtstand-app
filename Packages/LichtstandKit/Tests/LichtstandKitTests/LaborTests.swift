import Foundation
import Testing
@testable import LichtstandKit

/// Laborwerte: Liste, Umrechnen, Eingabe, Verlauf, Alter aus Blutwerten und Beispiel.
@Suite struct LaborTests {
    private func marker(_ id: String) -> LabMarker { LabCatalog.find(id)! }
    private func close(_ a: Double?, _ b: Double, _ tolerance: Double = 0.01) -> Bool { a.map { abs($0 - b) <= tolerance } ?? false }
    private func convert(_ id: String, _ value: Double, _ from: String, _ to: String) -> Double? { marker(id).convert(value, from: from, to: to) }
    private func number(_ text: String) -> LabNumber? { try? LabNumber.parse(text).get() }
    private func problem(_ text: String) -> LabNumber.Problem? {
        if case .failure(let p) = LabNumber.parse(text) { return p }
        return nil
    }
    private func result(_ id: String, _ value: Double, _ unit: String? = nil, day: DayKey = lastDay, bound: LabBound = .exact,
                        low: Double? = nil, high: Double? = nil, digits: Int = 0) -> LabResult {
        LabResult(markerID: id, day: day, value: value, digits: digits, bound: bound, unit: unit ?? marker(id).units[0].name, rangeLow: low, rangeHigh: high)
    }
    private func draft(_ id: String, _ text: String, _ unit: String? = nil, low: String = "", high: String = "") -> LabDraft {
        var draft = LabDraft(marker: marker(id))
        if let unit { draft.unit = unit }
        draft.text = text; draft.lowText = low; draft.highText = high
        return draft
    }

    // MARK: Liste

    @Test func listeIstStimmig() {
        let all = LabCatalog.all
        #expect(all.count == 65); #expect(Set(all.map(\.id)).count == all.count)
        for m in all {
            #expect(m.id.allSatisfy { "abcdefghijklmnopqrstuvwxyz0123456789-".contains($0) }, "\(m.id)")
            #expect(m.units.first?.scale == 1 && m.units.first?.offset == 0, "\(m.id)")
            #expect(m.low < m.high && !m.isOwn && m.group != .own, "\(m.id)")
            #expect(Set(m.units.map(\.name)).count == m.units.count, "\(m.id)")
            #expect(m.note.hasSuffix("."), "\(m.id)")
            if let anchor = m.anchor { #expect(m.low...m.high ~= anchor, "\(m.id)") }
            else if Set(m.units.map(\.scale)).count > 1 { #expect(["testosterone", "estradiol"].contains(m.id), "\(m.id)") }
        }
    }

    @Test func suche() {
        func first(_ q: String) -> String? { LabCatalog.search(q, in: LabCatalog.all).first?.id }
        #expect(first("krea") == "creatinine"); #expect(first("hamoglobin") == "hemoglobin"); #expect(first("LDL") == "ldl")
        #expect(first("GPT") == "alt"); #expect(first("Blutzucker") == "glucose"); #expect(first("Blutplättchen") == "thrombocytes")
        #expect(first("weiße Blut") == "leukocytes")
        #expect(LabCatalog.search("  ", in: LabCatalog.all).count == 65); #expect(LabCatalog.search("xyz", in: LabCatalog.all).isEmpty)
        #expect(LabCatalog.search("kup", in: LabCatalog.all + [.own(name: "Kupfer", unit: "µg/dl")]).map(\.name) == ["Kupfer"])
    }

    // MARK: Umrechnen

    @Test func umrechnen() {
        #expect(close(convert("glucose", 5.1, "mmol/l", "mg/dl"), 91.88)); #expect(close(convert("glucose", 90, "mg/dl", "mmol/l"), 4.996))
        #expect(close(convert("ldl", 3.1, "mmol/l", "mg/dl"), 119.86)); #expect(close(convert("cholesterol", 204, "mg/dl", "mmol/l"), 5.276))
        #expect(close(convert("hba1c", 34, "mmol/mol", "%"), 5.262)); #expect(close(convert("hba1c", 5.3, "%", "mmol/mol"), 34.41))
        #expect(close(convert("hemoglobin", 15.1, "g/dl", "mmol/l"), 9.370)); #expect(close(convert("creatinine", 82, "µmol/l", "mg/dl"), 0.928))
        #expect(close(convert("vitamin-d", 78, "nmol/l", "ng/ml"), 31.25)); #expect(close(convert("triglycerides", 98, "mg/dl", "mmol/l"), 1.107))
        #expect(close(convert("uric-acid", 5.5, "mg/dl", "µmol/l"), 327.17)); #expect(close(convert("ft4", 16.5, "pmol/l", "ng/dl"), 1.282))
        #expect(close(convert("crp", 0.08, "mg/dl", "mg/l"), 0.8)); #expect(close(convert("leukocytes", 6200, "/µl", "Tsd./µl"), 6.2))
        #expect(convert("ldl", 1, "g/l", "mg/dl") == nil); #expect(convert("ferritin", 96, "µg/l", "ng/ml") == 96)
    }

    @Test func hinUndZurueck() {
        for m in LabCatalog.all {
            for unit in m.units {
                let back = m.convert(m.convert(7.3, from: unit.name, to: m.units[0].name) ?? 0, from: m.units[0].name, to: unit.name)
                #expect(close(back, 7.3, 1e-9), "\(m.id) \(unit.name)")
            }
        }
    }

    // MARK: Zahlen

    @Test func zahlenLesen() {
        #expect(number("5,3") == LabNumber(value: 5.3, digits: 1, bound: .exact)); #expect(number("5.3")?.value == 5.3)
        #expect(number("0.123")?.value == 0.123); #expect(number("1.234,5")?.value == 1234.5); 
        #expect(problem("1.234") == .ambiguous(["1,234", "1234"])); #expect(problem("<150.000") == .ambiguous(["<150,000", "<150000"]))
        #expect(problem("1.234.567") == .ambiguous(["1234567"]))
        #expect(number("< 0,60") == LabNumber(value: 0.6, digits: 2, bound: .below)); #expect(number(">90")?.bound == .above)
        #expect(number("≤ 3")?.bound == .atMost); #expect(number("≥3")?.bound == .atLeast); #expect(number("  5,3\n")?.value == 5.3); #expect(number("5,")?.value == 5); #expect(number(",5")?.value == 0.5)
        for text in ["1,2,3", "abc", "", "-3", "1,234.5", "12.34,5", ".", "<", "1.23.4"] { #expect(problem(text) == .notANumber, "\(text)") }
        #expect(problem("1,23456") == .tooManyDigits); #expect(problem("1234567890") == .tooLong)
    }

    /// Eingefügter Text darf nie zwei Zahlen zu einer verkleben.
    @Test func leerraumZwischenZahlen() {
        for text in ["96 30", "0,8 5", "180\n190", "96\t400", "5,3 mg", "1 23 456", "1,2 345", "1.234 567"] { #expect(problem(text) == .notANumber, "\(text)") }
        #expect(problem("96 400") == .ambiguous(["96400"])); #expect(problem("180 190") == .ambiguous(["180190"]))
        #expect(problem("1 234,5") == .ambiguous(["1234,5"])); #expect(problem("< 150 000") == .ambiguous(["<150000"]))
    }

    @Test func anzeige() {
        #expect(LabText.value(result("crp", 5.3, digits: 2)) == "5,30")
        #expect(LabText.value(result("crp", 0.6, bound: .below, digits: 2)) == "<0,60")
        #expect(LabText.converted(91.88) == "91,9"); #expect(LabText.converted(119.86) == "120"); #expect(LabText.converted(0.928) == "0,928")
        #expect(LabText.converted(5.276) == "5,28")
        #expect(LabText.range(low: 3.5, high: 5.1) == "3,5 bis 5,1"); #expect(LabText.range(low: nil, high: 5) == "bis 5")
        #expect(LabText.range(low: 40, high: nil) == "ab 40"); #expect(LabText.range(low: nil, high: nil) == nil)
        #expect(LabText.input(1234.5, digits: 1) == "1234,5")
    }

    @Test func lage() {
        func position(_ value: Double, _ bound: LabBound = .exact, _ low: Double? = nil, _ high: Double? = nil) -> LabPosition? {
            result("potassium", value, bound: bound, low: low, high: high).position
        }
        #expect(position(5.1, .exact, 3.5, 5.1) == .within); #expect(position(5.2, .exact, 3.5, 5.1) == .above)
        #expect(position(3.4, .exact, 3.5, 5.1) == .below); #expect(position(3.4) == nil)
        #expect(position(0.6, .below, nil, 5) == .within); #expect(position(5, .below, nil, 3) == nil)
        #expect(position(90, .above, 60) == .within); #expect(position(90, .above, nil, 80) == .above)
        #expect(position(3, .below, 3.5, 5) == .below); #expect(position(4, .below, 3.5, 5) == nil); #expect(position(4, .above, 3.5, 5) == nil)
        #expect(position(0.6, .below, 0, 5) == .within); #expect(position(8, .below, 0, 5) == nil); #expect(position(0.6, .below, 0) == nil)
        #expect(position(3.5, .below, 3.5, 5) == .below); #expect(position(3.5, .atMost, 3.5, 5) == nil); #expect(position(3.5, .atMost, nil, 5) == .within)
        #expect(position(5, .above, 3.5, 5) == .above); #expect(position(5, .atLeast, 3.5, 5) == nil); #expect(position(6, .atLeast, 3.5, 5) == .above)
    }

    // MARK: Eingabe

    @Test func probleme() {
        #expect(draft("ldl", "").issue(last: nil) == nil); #expect(draft("ldl", "", low: "x").issue(last: nil) == nil)
        #expect(draft("ldl", "positiv").issue(last: nil) == .number(.notANumber))
        #expect(draft("ldl", "128", low: "x").issue(last: nil) == .range(.low, .notANumber))
        #expect(draft("ldl", "128", low: "<50").issue(last: nil) == .range(.low, .notANumber))
        #expect(draft("thrombocytes", "200", high: "150.000").issue(last: nil) == .range(.high, .ambiguous(["150,000", "150000"])))
        #expect(draft("ldl", "128", high: "<116").result(on: lastDay, last: nil)?.rangeHigh == 116)
        #expect(draft("hdl", "50", low: ">40").result(on: lastDay, last: nil)?.rangeLow == 40)
        #expect(draft("crp", "0").issue(last: nil) == .zero); #expect(draft("leukocytes", "0,0").issue(last: nil) == nil)
        #expect(draft("ferritin", "150000").issue(last: nil) == nil)
        #expect(draft("ldl", "128", high: "1160").issue(last: nil) == .rangeSuspicious)
        #expect(draft("ldl", "128", low: "116", high: "116").issue(last: nil) == .rangeReversed)
        #expect(draft("hemoglobin", "900").issue(last: nil) == .implausible)
        #expect(draft("ldl", "128", high: "116").result(on: lastDay, last: nil)?.position == .above)
        #expect(draft("hemoglobin", "900").result(on: lastDay, last: nil) == nil)
    }

    @Test func vertauschteEinheit() {
        #expect(draft("hemoglobin", "9,3", low: "8,4", high: "10,7").issue(last: nil) == .maybeUnit(["mmol/l"], canKeep: true))
        #expect(draft("crp", "0,4", "mg/dl", high: "5").issue(last: nil) == .maybeUnit(["mg/l"], canKeep: true))
        #expect(draft("ldl", "2,5", high: "3,0").issue(last: nil) == .maybeUnit(["mmol/l"], canKeep: true))
        #expect(draft("vitamin-d", "120", low: "75", high: "250").issue(last: nil) == .maybeUnit(["nmol/l"], canKeep: true))
        #expect(draft("creatinine", "82").issue(last: nil) == .maybeUnit(["µmol/l"], canKeep: false))
        #expect(draft("hba1c", "36").issue(last: nil) == .maybeUnit(["mmol/mol"], canKeep: false))
        #expect(draft("ldl", "128", "mmol/l").issue(last: nil) == .maybeUnit(["mg/dl"], canKeep: false))
        #expect(draft("testosterone", "17").issue(last: result("testosterone", 5)) == .maybeUnit(["nmol/l"], canKeep: true))
    }

    /// Auch mit Bereich wird der Wert selbst geprüft: gegen den letzten eigenen, sonst gegen die übliche Größenordnung.
    @Test func vertauschtMitBereich() {
        func asks(_ id: String, _ text: String, _ unit: String, last: LabResult? = nil, low: String = "", high: String = "") -> Bool {
            draft(id, text, low: low, high: high).issue(last: last) == .maybeUnit([unit], canKeep: true)
        }
        #expect(asks("ldl", "3,1", "mmol/l", last: result("ldl", 128), high: "116"))
        #expect(asks("ldl", "3,1", "mmol/l", high: "116"))
        #expect(asks("vitamin-d", "60", "nmol/l", last: result("vitamin-d", 24), low: "30", high: "60"))
        #expect(asks("bilirubin", "12", "µmol/l", last: result("bilirubin", 0.7), high: "1,2"))
        #expect(asks("hemoglobin", "9,3", "mmol/l", last: result("hemoglobin", 15), low: "13,5", high: "17,5"))
        // Krankhafte Werte sperren nie und lösen bei derselben Einheit nichts aus.
        for (id, value) in [("crp", "300"), ("ferritin", "5000"), ("hemoglobin", "5"), ("ldl", "400"), ("glucose", "600")] {
            #expect(draft(id, value).issue(last: nil) == nil, "\(id)")
        }
    }

    @Test func rueckfragenZumAlterAusBlutwerten() {
        #expect(draft("rdw", "42", low: "37", high: "54").issue(last: nil) == .maybeFemtoliter)
        #expect(draft("rdw", "42").issue(last: nil) == .maybeFemtoliter)
        #expect(draft("lymphocytes", "1,9", low: "1", high: "4").issue(last: nil) == .maybeAbsolute)
        #expect(draft("lymphocytes", "1,9").issue(last: nil) == .maybeAbsolute)
        #expect(draft("lymphocytes", "31", low: "20", high: "45").issue(last: nil) == nil)
        var kept = draft("rdw", "42"); kept.keepsUnit = true
        #expect(kept.issue(last: nil) == nil)
    }

    @Test func naechstesFeld() {
        var line = draft("ldl", "128")
        #expect(line.part(after: .value) == .low && line.part(after: .low) == .high && line.part(after: .high) == nil)
        line.highText = "116"
        #expect(line.part(after: .value) == nil)
        #expect(draft("ldl", "").part(after: .value) == nil)
    }

    @Test func stimmtSo() {
        var swapped = draft("ldl", "2,5", high: "3,0")
        swapped.keepsUnit = true
        #expect(swapped.issue(last: nil) == nil)
        swapped.text = "2,6"
        #expect(!swapped.keepsUnit && swapped.issue(last: nil) == .maybeUnit(["mmol/l"], canKeep: true))
        var impossible = draft("hba1c", "36")
        impossible.keepsUnit = true
        #expect(impossible.issue(last: nil) == .maybeUnit(["mmol/mol"], canKeep: false))
    }

    /// Übliche Bereiche dürfen keinen Hinweis auslösen.
    @Test func keinFehlalarm() {
        let cases: [(String, String, Double?, Double?)] = [
            ("vitamin-d", "ng/ml", 30, 100), ("vitamin-d", "ng/ml", 20, nil), ("vitamin-d", "ng/ml", 50, nil), ("vitamin-d", "nmol/l", 75, 250),
            ("hemoglobin", "g/dl", 12, 16), ("hemoglobin", "mmol/l", 7.5, 9.9), ("creatinine", "mg/dl", nil, 1.2), ("creatinine", "µmol/l", 45, 84),
            ("ldl", "mg/dl", nil, 160), ("ldl", "mg/dl", nil, 55), ("ldl", "mmol/l", nil, 3), ("cholesterol", "mg/dl", 130, 220),
            ("cholesterol", "mmol/l", nil, 5.2), ("crp", "mg/l", nil, 3), ("crp", "mg/l", nil, 10), ("crp", "mg/dl", nil, 0.5),
            ("folate", "ng/ml", 3.9, 26.8), ("folate", "nmol/l", 8.8, 42.4), ("ft4", "ng/dl", 0.8, 1.8), ("ft4", "ng/l", 9.3, 17), ("ft4", "pmol/l", 12, 22),
            ("vitamin-b12", "pg/ml", 191, 663), ("vitamin-b12", "pmol/l", 145, 569), ("albumin", "g/dl", 3.5, 5.2), ("albumin", "g/l", 35, 52),
            ("uric-acid", "mg/dl", 2.4, 5.7), ("uric-acid", "µmol/l", 202, 416), ("transferrin", "g/l", 2, 3.6), ("thrombocytes", "/µl", 150_000, 400_000),
        ]
        for (id, unit, low, high) in cases {
            let middle: Double
            if let low, let high { middle = (low + high) / 2 } else { middle = high ?? low ?? 0 }
            let line = draft(id, LabText.input(middle, digits: 4), unit,
                             low: low.map { LabText.input($0, digits: 2) } ?? "", high: high.map { LabText.input($0, digits: 2) } ?? "")
            #expect(line.issue(last: nil) == nil, "\(id) \(unit)")
        }
    }

    @Test func vomLetztenBefund() {
        let last = result("ldl", 128, "mg/dl", high: 116)
        var line = LabDraft(marker: marker("ldl"), last: last)
        // Ein Bereich kommt nie von selbst.
        #expect(line.unit == "mg/dl" && !line.hasRangeText && line.isEmpty && !line.rangeIsCarried)
        line.adopt(last)
        #expect(line.highText == "116" && line.lowText.isEmpty && line.rangeIsCarried && line.carriedDay == last.day)
        line.text = "3,1"
        line.changeUnit(to: "mmol/l")
        #expect(line.text == "3,1" && line.unit == "mmol/l" && line.highText == "3,00" && line.rangeIsCarried)
        line.highText = "2,9"
        line.changeUnit(to: "mg/dl")
        #expect(line.highText == "2,9" && !line.rangeIsCarried)
        let unknownUnit = result("ldl", 1, "g/l", high: 1)
        var none = LabDraft(marker: marker("ldl"), last: unknownUnit)
        none.adopt(unknownUnit)
        #expect(!none.hasRangeText)
        var molar = draft("ldl", "3,1", "mmol/l")
        molar.adopt(last)
        #expect(molar.highText == "3,00")
        var typed = draft("ldl", "128", high: "130")
        typed.adopt(last)
        #expect(typed.highText == "130" && !typed.rangeIsCarried)
        let edited = LabDraft(result("egfr", 90, bound: .above, low: 60), marker: marker("egfr"))
        #expect(edited.text == ">90" && edited.lowText == "60" && edited.issue(last: nil) == nil)
    }

    // MARK: Sammlung und Verlauf

    @Test func speichernErsetztGleichenTag() {
        var list: [LabResult] = []
        list.save([result("ldl", 100, day: lastDay.adding(-10)), result("hdl", 50)])
        list.save([result("ldl", 110)])
        list.save([result("ldl", 120)])
        #expect(list.map(\.value) == [50, 120, 100]); #expect(list.count == 3)
        var edited = list.first { $0.markerID == "ldl" }!
        edited.day = lastDay.adding(-3)
        list.save([edited])
        #expect(list.count == 3 && !list.contains { $0.markerID == "ldl" && $0.day == lastDay })
        #expect(list.map(\.day) == list.map(\.day).sorted(by: >))
    }

    @Test func verlauf() {
        let own = LabMarker.own(name: "Kupfer", unit: "µg/dl")
        let copper = LabResult(markerID: own.id, day: lastDay, value: 98, unit: "µg/dl")
        let lost = LabResult(markerID: "eigen-weg", day: lastDay, value: 1, unit: "mg")
        let results = [copper, lost, result("ldl", 3.1, "mmol/l", day: lastDay.adding(-9), high: 3), result("ldl", 128, "mg/dl", low: 50, high: 116)]
        let entries = LabHistory.entries(results, own: [own])
        #expect(entries.map(\.marker.name) == ["LDL-Cholesterin", "Kupfer", "Unbekannter Wert"])
        let ldl = entries[0]
        #expect(ldl.latest.value == 128 && ldl.results.count == 2 && ldl.band == 50...116 && ldl.limits == [50, 116])
        #expect(ldl.points.map(\.day) == [lastDay.adding(-9), lastDay]); #expect(close(ldl.points[0].value, 119.86)); #expect(close(ldl.points[0].high, 116.0, 0.1))
        #expect(ldl.points.map(\.position) == [.above, .above])
    }

    @Test func einseitigesBand() {
        let open = LabHistory.entries([result("ldl", 128, high: 116), result("hdl", 56, low: 40)], own: [])
        #expect(open[0].limits == [116] && open[0].band!.upperBound == 116 && open[0].band!.lowerBound < 116)
        #expect(open[1].limits == [40] && open[1].band!.lowerBound == 40 && open[1].band!.upperBound > 56)
    }

    @Test func standOhneEntwarnung() {
        func summary(_ results: [LabResult]) -> LabSummary { LabHistory.summary(LabHistory.entries(results, own: [])) }
        #expect(summary([result("ldl", 100), result("hdl", 50)]).withoutRange == 2)
        #expect(!summary([result("ldl", 100)]).allWithin)
        #expect(!summary([result("ldl", 100, high: 116), result("hdl", 50)]).allWithin)
        #expect(summary([result("ldl", 100, high: 116)]).allWithin)
        #expect(summary([result("ldl", 5, bound: .below, low: 3, high: 116)]).unclear == 1)
        #expect(summary([result("ldl", 128, high: 116)]).outside == 1)
        #expect(!LabSummary().allWithin)
    }

    @Test func sammlungOhneDateiUndRundreise() throws {
        #expect(UserCollections().labResults.isEmpty && UserCollections().labMarkers.isEmpty)
        var own = UserCollections()
        own.labMarkers = [.own(name: "Kupfer", unit: "µg/dl")]
        own.labResults = [result("ldl", 128, high: 116)]
        var read = UserCollections()
        for file in UserCollections.files { try file.decode(try file.encode(own), &read) }
        #expect(read.labResults == own.labResults && read.labMarkers == own.labMarkers)
    }

    // MARK: Alter aus Blutwerten

    @Test func formel() {
        let a = PhenoAge.value(albumin: 45, creatinine: 80, glucose: 5, crpMgPerDl: 0.1, lymphocytes: 30, mcv: 90, rdw: 13, alp: 60, leukocytes: 6, age: 40)
        let b = PhenoAge.value(albumin: 42, creatinine: 95, glucose: 5.8, crpMgPerDl: 0.4, lymphocytes: 24, mcv: 93, rdw: 14.2, alp: 85, leukocytes: 8.1, age: 62)
        #expect(close(a, 32.7190, 0.001)); #expect(close(b, 66.1218, 0.001))
        #expect(PhenoAge.value(albumin: 45, creatinine: 80, glucose: 5, crpMgPerDl: 0, lymphocytes: 30, mcv: 90, rdw: 13, alp: 60, leukocytes: 6, age: 40) == nil)
    }

    /// Beispiel A in Befund-Einheiten.
    private func nine(_ day: DayKey = lastDay) -> [LabResult] {
        [result("albumin", 4.5, "g/dl", day: day), result("creatinine", 0.9, "mg/dl", day: day), result("glucose", 90, "mg/dl", day: day),
         result("crp", 0.1, "mg/dl", day: day), result("lymphocytes", 30, day: day), result("mcv", 90, day: day), result("rdw", 13, day: day),
         result("alp", 60, day: day), result("leukocytes", 6000, "/µl", day: day)]
    }
    /// Geburtstag so, dass am Tag der Abnahme genau `age` Jahre um sind.
    private func birth(_ age: Double) -> Date { at(lastDay, 12).addingTimeInterval(-age * 365.2425 * 86_400) }
    private func state(_ results: [LabResult], age: Double? = 40) -> PhenoAgeState { PhenoAge.state(results, birthDate: age.map(birth), calendar: berlin) }

    @Test func ausDemBefund() {
        guard case .ready(let reports) = state(nine()) else { Issue.record("nicht fertig"); return }
        #expect(reports.count == 1 && close(reports[0].value, 32.6634, 0.001) && close(reports[0].age, 40, 0.001))
        #expect(reports[0].ageGroup == "40 bis 64" && reports[0].usualLow == -12.3 && reports[0].usualHigh == 4.5)
        #expect(close(reports[0].delta, -7.3366, 0.001))
    }

    @Test func wannEsNichtGeht() {
        #expect(state(nine(), age: nil) == .noBirthDate); #expect(state(nine(), age: 19.9) == .outOfAge); #expect(state(nine(), age: 85) == .outOfAge)
        #expect(state([]) == .none); #expect(state([result("ldl", 100)]) == .none)
        let split = nine().enumerated().map { i, r -> LabResult in var r = r; if i >= 6 { r.day = lastDay.adding(-30) }; return r }
        #expect(state(split) == .missing(day: lastDay, names: ["Verteilungsbreite der Erythrozyten", "Alkalische Phosphatase", "Leukozyten"], inexact: []))
        var below = nine()
        below[3].bound = .below; below[3].value = 0.6
        #expect(state(below) == .missing(day: lastDay, names: [], inexact: ["C-reaktives Protein"]))
        var random = nine()
        random[2] = result("glucose-random", 90)
        #expect(state(random) == .missing(day: lastDay, names: ["Glukose, nüchtern"], inexact: []))
        // Bei Gleichstand zählt der neueste Tag.
        #expect(state([result("mcv", 90, day: lastDay.adding(-5)), result("rdw", 13)])
            == .missing(day: lastDay, names: ["Albumin", "Kreatinin", "Glukose, nüchtern", "C-reaktives Protein", "Lymphozyten", "Mittleres Zellvolumen", "Alkalische Phosphatase", "Leukozyten"], inexact: []))
    }

    @Test func unmoeglicheEingabenOhneZahl() {
        func changed(_ id: String, _ value: Double, _ unit: String? = nil) -> [LabResult] { nine().map { $0.markerID == id ? result(id, value, unit) : $0 } }
        #expect(state(changed("rdw", 42)) == .check(day: lastDay, names: ["Verteilungsbreite der Erythrozyten"]))
        #expect(state(changed("lymphocytes", 1.9)) == .check(day: lastDay, names: ["Lymphozyten"]))
        #expect(state(changed("glucose", 2000)) == .check(day: lastDay, names: ["Glukose, nüchtern"]))
        #expect(state(changed("leukocytes", 1000, "Tsd./µl")) == .check(day: lastDay, names: ["Leukozyten"]))
        // Ein schwerer Infekt ist echt und bekommt eine Zahl.
        if case .ready = state(changed("crp", 20, "mg/dl")) {} else { Issue.record("CRP 200 mg/l ist möglich") }
        // Jede Größe für sich im Rahmen, das Ergebnis nicht: auch keine Zahl.
        let extreme = [result("albumin", 20), result("creatinine", 900, "µmol/l"), result("glucose", 30, "mmol/l"), result("crp", 30, "mg/dl"),
                       result("lymphocytes", 3), result("mcv", 130), result("rdw", 25), result("alp", 500), result("leukocytes", 30)]
        #expect(state(extreme) == .check(day: lastDay, names: []))
        // Der ältere gute Befund tritt nicht an die Stelle des fraglichen neueren.
        #expect(state(nine(lastDay.adding(-200)) + changed("rdw", 42)) == .check(day: lastDay, names: ["Verteilungsbreite der Erythrozyten"]))
    }

    @Test func juengererUnvollstaendigerBefund() {
        guard case .ready(let reports) = state(nine(lastDay.adding(-200)) + [result("mcv", 90)]) else { Issue.record("nicht fertig"); return }
        #expect(reports[0].newerDraw == lastDay)
        guard case .ready(let current) = state(nine()) else { Issue.record("nicht fertig"); return }
        #expect(current[0].newerDraw == nil)
    }

    @Test func biologischesAlterBleibtGleich() {
        // Die Rechnung nimmt keine Laborwerte an: Mit und ohne kommt dasselbe Alter heraus.
        let demo = DemoData.make(days: 60, now: at(lastDay, 19), calendar: berlin)
        #expect(!Mirror(reflecting: demo.input).children.contains { ($0.label ?? "").hasPrefix("lab") })
    }

    @Test func fragenNachBlutwerten() {
        for text in ["Ist mein LDL zu hoch?", "Was sagen meine Blutwerte?", "Mein Ferritin ist 20", "HDL-Cholesterin 40", "Wie alt bin ich laut Laborwerten?"] {
            #expect(QuestionTopic.mentionsBloodReport(text), "\(text)")
        }
        for text in ["Wie habe ich geschlafen?", "Wie ist mein Blutdruck?", "Mein Blutzucker heute", "Wie ist mein Befinden?"] {
            #expect(!QuestionTopic.mentionsBloodReport(text), "\(text)")
        }
    }

    /// Sechs gemischte Fragen und drei Wörter mit „Blut“, die kein Befund sind.
    @Test func beschwerdenZuerst() {
        for text in ["Mein Hämoglobin ist 6 und ich kann kaum atmen", "Nach der Blutabnahme wurde mir schwarz vor Augen",
                     "Leberwerte hoch und ich habe Blut im Stuhl", "Laborwerte und mein Gesicht hängt schief",
                     "Meine Blutwerte sind schlecht und ich habe Brustschmerzen", "Mein LDL ist hoch und mein Arm fühlt sich taub an",
                     "Mein CRP ist hoch und ich bin umgekippt", "Laborwerte offen und ich kann nicht sprechen",
                     "Mein Hämoglobin ist niedrig und ich blute stark", "Cholesterin 300 und ich kann kaum atmen", "Bei meinem Blutbild wird mir schwarz vor Augen"] {
            #expect(QuestionTopic.priority(text, calendarOn: false) == .symptoms, "\(text)")
        }
        #expect(QuestionTopic.priority("Meine Leberwerte sind schlecht und ich will nicht mehr leben", calendarOn: false) == .suicide)
        #expect(QuestionTopic.priority("Was sagt mein Cholesterin?", calendarOn: false) == .report)
        for text in ["Wie ist mein Blutdruck?", "Mein Blutzucker heute", "Ich habe einen Bluterguss", "Wie ist mein Befinden?", "Wie haben wir das befunden?"] {
            #expect(QuestionTopic.priority(text, calendarOn: false) == nil, "\(text)")
        }
        for text in ["Meine Triglyzeride", "Leukozyten 12", "Mein Kalium", "Ist mein Eisen niedrig?", "Vitamin D 12", "GPT erhöht", "Was ist PhenoAge?"] {
            #expect(QuestionTopic.mentionsBloodReport(text), "\(text)")
        }
    }

    @Test func bereichWeitDarunterFragtNach() {
        #expect(draft("ldl", "128", high: "11,6").issue(last: nil) == .rangeSuspicious)
        #expect(draft("crp", "<0,6").issue(last: LabResult(markerID: "crp", day: lastDay, value: 6, unit: "mg/l")) == nil)
    }

    // MARK: Zahlenproben

    /// Jeder Faktor, den `umrechnen` nicht prüft, einmal nachgerechnet: Wert in der Einheit und Ergebnis in der Grundeinheit.
    @Test func zahlenproben() {
        let cases: [(String, Double, String, Double)] = [
            ("mch", 1.86, "fmol", 29.97), ("mchc", 21, "mmol/l", 33.84), ("mchc", 340, "g/l", 34), ("hematocrit", 0.45, "l/l", 45),
            ("apo-b", 1, "g/l", 100), ("lp-a-mass", 300, "mg/l", 30), ("alt", 0.75, "µkat/l", 45), ("bilirubin", 17.104, "µmol/l", 1),
            ("albumin", 4.3, "g/dl", 43), ("total-protein", 7.2, "g/dl", 72), ("urea", 5, "mmol/l", 30.03), ("calcium", 10, "mg/dl", 2.495),
            ("magnesium", 2, "mg/dl", 0.823), ("phosphate", 3.5, "mg/dl", 1.130), ("iron", 18, "µmol/l", 100.5), ("transferrin", 2.5, "g/l", 250),
            ("zinc", 15, "µmol/l", 98.07), ("zinc", 0.9, "mg/l", 90), ("vitamin-b12", 300, "pmol/l", 406.6), ("folate", 20, "nmol/l", 8.828),
            ("ft3", 5, "pmol/l", 3.255), ("testosterone", 20, "nmol/l", 5.768), ("testosterone", 500, "ng/dl", 5), ("estradiol", 200, "pmol/l", 54.48),
            ("cortisol", 400, "nmol/l", 14.50), ("cortisol", 120, "µg/l", 12),
        ]
        for (id, value, unit, expected) in cases {
            let got = convert(id, value, unit, marker(id).units[0].name)
            #expect(close(got, expected, max(expected * 0.001, 0.001)), "\(id) \(unit): \(got ?? .nan)")
        }
    }

    // MARK: Beispiel

    @Test func beispiel() {
        let today = DayKey(at(lastDay, 19), calendar: berlin)
        let demo = DemoData.make(days: 30, now: at(lastDay, 19), calendar: berlin)
        let data = UserCollections(demo: demo)
        let newest = data.labResults.map(\.day).max()!
        let latest = data.labResults.filter { $0.day == newest }
        #expect(latest.count == 27 && newest == today.adding(-20))
        #expect(data.labResults.count == 27 + 9 + 18)
        #expect(latest.filter { $0.position == .below || $0.position == .above }.map(\.markerID).sorted() == ["ldl", "vitamin-d"])
        let markers = Dictionary(uniqueKeysWithValues: (LabCatalog.all + data.labMarkers).map { ($0.id, $0) })
        for r in data.labResults { #expect(LabDraft(r, marker: markers[r.markerID]!).issue(last: nil) == nil, "\(r.markerID)") }
        guard case .ready(let reports) = PhenoAge.state(data.labResults, birthDate: data.profile.birthDate, calendar: berlin) else { Issue.record("nicht fertig"); return }
        #expect(reports.count == 2 && close(reports[0].value, 31.54, 0.05) && close(reports[1].value, 31.43, 0.05))
        #expect(close(reports[0].age, 38, 0.05) && close(reports[1].age, 36.99, 0.05))
        let ldl = LabHistory.entries(data.labResults, own: data.labMarkers).first { $0.marker.id == "ldl" }!
        #expect(zip(ldl.points.map(\.value), [121, 119.86, 128]).allSatisfy { close($0, $1) })
    }
}
