import Foundation
import Testing
@testable import LichtstandKit

/// Eigene Daten und Beispieldaten: Was gespeichert, gezeigt und exportiert wird.
@Suite struct DatenhaltungTests {
    /// Die App bleibt über Mitternacht offen, oder sie wird Tage später wieder geöffnet.
    @Test func tageswechsel() {
        let evening = DayKey(at(lastDay, 23.99), calendar: berlin), morning = DayKey(at(lastDay, 24.01), calendar: berlin), chosen = lastDay.adding(-1)
        #expect(evening == lastDay && morning == lastDay.adding(1))
        #expect(evening.following(from: evening, to: morning) == morning)
        #expect(evening.following(from: evening, to: lastDay.adding(3)) == lastDay.adding(3))
        #expect(chosen.following(from: evening, to: morning) == chosen)
    }

    /// iOS startet die App am Vorabend im Hintergrund, geöffnet wird sie erst am Morgen: Schon der erste Blick muss den neuen Tag bringen.
    @Test func startAmVorabend() {
        let morning = lastDay.adding(1)
        var days = ShownDays(today: lastDay)
        // `#expect` nimmt keinen Aufruf, der etwas ändert.
        let same = days.move(to: lastDay), moved = days.move(to: morning)
        #expect(!same && moved && days.today == morning && days.selected == morning)
        let again = days.move(to: morning)
        days.selected = lastDay.adding(-3)
        let later = days.move(to: lastDay.adding(2))
        #expect(!again && later && days.today == lastDay.adding(2) && days.selected == lastDay.adding(-3))
    }

    /// Trainingsblatt um 23:50 Uhr geöffnet, am Morgen die Dauer geändert: Das Training bleibt am alten Tag.
    @Test func trainingsblattUeberMitternacht() {
        let opened = at(lastDay, 23.0 + 50.0 / 60), first = lastDay.trainingStart(minutes: 60, now: opened, keeping: opened, calendar: berlin)
        #expect(first == opened.addingTimeInterval(-3600))
        #expect(lastDay.trainingStart(minutes: 45, now: opened.addingTimeInterval(300), keeping: first, calendar: berlin) == opened.addingTimeInterval(300 - 2700))
        #expect(lastDay.trainingStart(minutes: 45, now: at(lastDay.adding(1), 7), keeping: first, calendar: berlin) == first)
    }

    /// Die App sieht kurz nach Mitternacht selbst nach, auch an den Tagen mit Zeitumstellung.
    @Test func naechsterBlickAufDenTag() {
        for day in [lastDay, DayKey(year: 2026, month: 3, day: 29), DayKey(year: 2026, month: 10, day: 25), DayKey(year: 2026, month: 12, day: 31)] {
            let midnight = day.adding(1, calendar: berlin).start(berlin)
            for left in [0.5, 90, 1800] {
                let now = midnight.addingTimeInterval(-left), wait = DayKey.nextCheck(after: now, calendar: berlin)
                #expect(abs(wait - left - 1) < 0.01)
                #expect(DayKey(now, calendar: berlin) == day && DayKey(now.addingTimeInterval(wait), calendar: berlin) == day.adding(1, calendar: berlin))
            }
            #expect(DayKey.nextCheck(after: midnight, calendar: berlin) == 3600)
            #expect(DayKey.nextCheck(after: midnight.addingTimeInterval(-7200), calendar: berlin) == 3600)
        }
    }

    private let noon = at(lastDay, 12)

    private func meal(_ name: String) -> MealEntry { MealEntry(date: noon, slot: .lunch, food: Food(id: name, name: name, per100g: Nutrients(kcal: 100)), grams: 100) }

    /// Inhalt der Dateien, so wie `LocalStore` ihn schreibt.
    private func files(_ data: UserData) throws -> [String: Data] {
        try Dictionary(uniqueKeysWithValues: UserCollections.files.map { ($0.file, try $0.encode(data.own)) })
    }

    private func ownData() -> UserData {
        var data = UserData()
        data.change(\.settings) { $0.onboardingDone = true }
        data.change(\.profile) { $0.name = "Eigen"; $0.waterGoalMl = 3000 }
        data.change(\.journal) { $0.append(JournalEntry(day: lastDay, tagID: "alcohol", value: 2, updated: self.noon)) }
        data.change(\.meals) { $0.append(self.meal("Eigenes")) }
        data.change(\.sessions) { $0.append(session()) }
        data.change(\.labResults) { $0.save([LabResult(markerID: "ldl", day: lastDay, value: 99, unit: "mg/dl")]) }
        return data
    }

    private func startDemo(_ data: inout UserData) {
        data.change(\.settings) { $0.demoMode = true }
        let demo = DemoData.make(days: 20, now: at(lastDay, 19), calendar: berlin)
        data.show(sample: UserCollections(demo: demo), for: lastDay)
    }

    @Test func eigeneDatenUeberlebenDenDemoModus() throws {
        var data = ownData()
        let before = try files(data)
        startDemo(&data)
        #expect(data.isDemo && data.shown.meals.count > 1 && !data.shown.meals.contains { $0.food.name == "Eigenes" })
        // Im Beispiel eintragen und löschen.
        data.change(\.meals) { $0 = [self.meal("Beispiel")] }
        data.change(\.journal) { $0.removeAll() }
        data.change(\.sessions) { $0.removeAll() }
        data.change(\.profile) { $0.name = "Beispiel" }
        data.change(\.labResults) { $0.save([LabResult(markerID: "hdl", day: lastDay, value: 60, unit: "mg/dl")]) }
        #expect(data.shown.meals.map(\.food.name) == ["Beispiel"] && data.shown.profile.name == "Beispiel")
        for (name, content) in try files(data) where name != "einstellungen.json" { #expect(content == before[name], "\(name) wurde im Demo-Modus verändert") }

        data.change(\.settings) { $0.demoMode = false }
        #expect(!data.isDemo && data.shown.meals.map(\.food.name) == ["Eigenes"] && data.shown.profile.name == "Eigen")
        #expect(data.shown.journal.count == 1 && data.shown.sessions.count == 1)
        #expect(try files(data) == before)
        // Beim nächsten Einschalten ist das alte Beispiel vergessen.
        data.change(\.settings) { $0.demoMode = true }
        #expect(data.needsSample(for: lastDay) && data.shown.meals.isEmpty)
    }

    @Test func einstellungenGeltenInBeidenFaellen() {
        var data = ownData()
        startDemo(&data)
        data.change(\.settings) { $0.weatherEnabled = true; $0.historyDays = 90 }
        #expect(data.shown.settings.weatherEnabled && data.own.settings.weatherEnabled)
        data.change(\.settings) { $0.demoMode = false }
        #expect(data.shown.settings.weatherEnabled && data.shown.settings.historyDays == 90 && data.shown.settings.onboardingDone)
    }

    /// Erster Start mit Beispieldaten: Das eingegebene Profil ist nach dem Ausschalten da.
    @Test func profilAusDemEinstiegBleibt() {
        var data = UserData()
        data.change(\.profile) { $0.heightCm = 171 }
        data.change(\.settings) { $0.onboardingDone = true; $0.demoMode = true }
        #expect(data.needsSample(for: lastDay))
        startDemo(&data)
        #expect(data.shown.profile.heightCm != 171 && !data.needsSample(for: lastDay) && data.needsSample(for: lastDay.adding(1)))
        data.change(\.settings) { $0.demoMode = false }
        #expect(data.shown.profile.heightCm == 171)
    }

    /// Zweiter Start im selben Prozess: frisch gelesene Daten im Demo-Modus brauchen neue Beispieldaten und zeigen nie die eigenen.
    @Test func neuGeleseneDatenMischenSichNicht() {
        var data = ownData()
        startDemo(&data)
        let again = UserData(own: data.own)
        #expect(again.isDemo && again.needsSample(for: lastDay) && again.shown.meals.isEmpty)
        #expect(again.own.meals.map(\.food.name) == ["Eigenes"])
    }

    /// Lehnt Apple Health einen echten Eintrag erst ab, wenn der Demo-Modus schon läuft, geht er nicht verloren.
    @Test func echterEintragBleibtEigen() {
        var data = ownData()
        startDemo(&data)
        let water = LocalValue(kind: .water, amount: 250, date: noon)
        data.keep(water)
        #expect(data.own.localValues == [water] && data.shown.localValues.isEmpty)
        data.handedOver(water.id)
        #expect(data.own.localValues.isEmpty)
    }

    /// Schlägt an, wenn eine neue Sammlung in `UserCollections.files` fehlt: Sie würde weder gespeichert noch exportiert.
    @Test func jedeSammlungWirdGespeichertUndExportiert() throws {
        let names = Mirror(reflecting: UserCollections()).children.compactMap(\.label)
        // Die Änderungen liegen in zwei Dateien: Körbe vertraulicher Gespräche stehen für sich.
        #expect(Set(UserCollections.files.map(\.key)) == Set(names + ["confidentialBaskets"])); #expect(UserCollections.files.count == names.count + 1)
        #expect(Set(UserCollections.files.map(\.file)).count == names.count + 1)

        var data = ownData()
        data.change(\.recipes) { $0 = [Recipe(name: "Eintopf", ingredients: [Recipe.Ingredient(food: self.meal("Linsen").food, grams: 200)])] }
        data.change(\.localValues) { $0 = [LocalValue(kind: .weight, amount: 80, date: self.noon)] }
        let id = UUID()
        data.change(\.efforts) { $0[id] = 7 }
        var read = UserCollections()
        for file in UserCollections.files { try file.decode(try file.encode(data.own), &read) }
        #expect(try files(UserData(own: read)) == files(data)); #expect(read.recipes == data.own.recipes && read.localValues == data.own.localValues)

        let json = try #require(try JSONSerialization.jsonObject(with: UserExport(data, records: [lastDay: record(lastDay)]).json()) as? [String: Any])
        // Vertrauliche Gespräche und ihre Körbe sind die einzige Ausnahme.
        #expect(UserCollections.files.filter(\.isConfidential).map(\.key) == ["confidential", "confidentialBaskets"] && json["confidential"] == nil && json["confidentialBaskets"] == nil)
        #expect(Set(names).subtracting(["confidential"]).isSubset(of: json.keys)); #expect((json["efforts"] as? [String: Double]) == [id.uuidString: 7])
        #expect((json["days"] as? [Any])?.count == 1 && (json["recipes"] as? [Any])?.count == 1 && (json["localValues"] as? [Any])?.count == 1)
    }

    /// Der Export enthält auch im Demo-Modus nur Eigenes.
    @Test func exportOhneBeispieldaten() throws {
        var data = ownData()
        startDemo(&data)
        let text = String(decoding: try UserExport(data, records: [lastDay: record(lastDay)]).json(), as: UTF8.self)
        #expect(text.contains("Eigenes") && !text.contains("\"days\""))
    }

    @Test func aeltereEinstellungenBleibenLesbar() throws {
        let old = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"onboardingDone":true,"coach":"unbekannt"}"#.utf8))
        #expect(old.onboardingDone && !old.demoMode && old.historyDays == 365 && old.coach == .rules)
    }

    // MARK: Laden und Eintragen gleichzeitig

    private func loaded(water: Double?) -> [DayKey: DayRecord] { var r = DayRecord(day: lastDay); r.waterMl = water; return [lastDay: r] }

    @Test func eintragWaehrendDesLadensBleibt() {
        var cache = RecordCache()
        let load = cache.ticket, write = cache.beginWrite()
        cache.endWrite(write) { $0 = self.loaded(water: 250) }
        #expect(cache.take(loaded(water: nil), for: load) == .outdated); #expect(cache.records[lastDay]?.waterMl == 250)
        #expect(cache.take(loaded(water: 250), for: cache.ticket) == .taken); #expect(cache.records[lastDay]?.waterMl == 250)
    }

    /// Das Schreiben beginnt vor dem Laden und endet danach: Das Ergebnis kennt den Wert vielleicht schon und würde ihn doppelt zählen.
    @Test func offenesSchreibenVerwirftDasErgebnis() {
        var cache = RecordCache()
        let write = cache.beginWrite(), load = cache.ticket
        #expect(cache.take(loaded(water: 250), for: load) == .outdated)
        cache.endWrite(write, nil)
        #expect(cache.take(loaded(water: 250), for: load) == .taken)
    }

    @Test func nachDemUmschaltenZaehltNichtsAltesMehr() {
        var cache = RecordCache()
        let load = cache.ticket, write = cache.beginWrite()
        cache.reset()
        cache.endWrite(write) { $0 = self.loaded(water: 250) }
        #expect(cache.records.isEmpty && !cache.isCurrent(load)); #expect(cache.take(loaded(water: 500), for: load) == .foreign)
        #expect(cache.records.isEmpty); #expect(cache.take(loaded(water: 100), for: cache.ticket) == .taken)
    }

    /// Die Tagessumme zeigt einen Eintrag sofort, ob er in Apple Health oder nur in der App liegt, und vergisst ihn ebenso schnell.
    @Test func tagessummeWartetNichtAufDieRechnung() {
        var cache = RecordCache()
        #expect(cache.day(lastDay, with: []) == nil)
        #expect(cache.take(loaded(water: 250), for: cache.ticket) == .taken)
        let noon = lastDay.start().addingTimeInterval(12 * 3600)
        let glass = LocalValue(kind: .water, amount: 300, date: noon), old = LocalValue(kind: .water, amount: 100, date: noon.addingTimeInterval(-86400))
        #expect(cache.day(lastDay, with: [glass, old])?.waterMl == 550 && cache.records[lastDay]?.waterMl == 250)
        #expect(cache.day(lastDay, with: [old])?.waterMl == 250)
        cache.endWrite(cache.beginWrite()) { $0.add(glass) }
        #expect(cache.day(lastDay, with: [])?.waterMl == 550)
    }

    /// Nur ein gelungenes Laden darf Widgets und Uhr überschreiben, nicht ein Eintrag nach einem Ladefehler.
    @Test func veroeffentlichtWirdErstNachDemLaden() {
        var cache = RecordCache()
        let early = cache.ticket, write = cache.beginWrite()
        #expect(cache.take(loaded(water: nil), for: early) == .outdated && cache.loaded == nil)
        cache.endWrite(write) { $0 = self.loaded(water: 250) }
        #expect(cache.loaded == nil && cache.records[lastDay]?.waterMl == 250)
        #expect(cache.take(loaded(water: 250), for: cache.ticket) == .taken && cache.loaded != nil)
        let old = cache.ticket
        cache.reset()
        #expect(cache.loaded == nil && cache.take(loaded(water: 1), for: old) == .foreign && cache.loaded == nil)
    }

    @Test func beispielHatEinVollstaendigesGericht() {
        let demo = UserCollections(demo: DemoData.make(days: 10, now: noon))
        #expect(demo.recipes.first?.ingredients.count == 4 && !demo.meals.isEmpty && demo.plans.count == 1)
    }

    @Test func eigeneLebensmittelFallenNieAusDerListe() {
        let own = Food(id: "own", name: "Linsensuppe", per100g: Nutrients(kcal: 80))
        var foods = [own]
        for i in 0..<5 { foods.use(Food(id: "off-\(i)", name: "Produkt \(i)", per100g: Nutrients(kcal: 100)), limit: 3) }
        #expect(foods.map(\.id) == ["off-4", "off-3", "off-2", "own"])
        foods.use(own, limit: 3)
        #expect(foods.map(\.id) == ["own", "off-4", "off-3"])
    }

    // MARK: Austausch

    @Test func standAusAeltererVersionBleibtLesbar() throws {
        let full = Snapshot(day: lastDay, updated: noon, sleep: 81, recovery: 70, energyCurve: [Sample(noon, 50)], headline: "Gut", waterMl: 500, bedtime: noon, tonightNeedMinutes: 480, isDemo: true)
        let data = try JSONEncoder().encode(full)
        #expect(try JSONDecoder().decode(Snapshot.self, from: data) == full)
        var old = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        old["isDemo"] = nil
        var expected = full; expected.isDemo = false
        #expect(try JSONDecoder().decode(Snapshot.self, from: JSONSerialization.data(withJSONObject: old)) == expected)
    }

    @Test func spaeteBewertungKommtAn() throws {
        let id = UUID(), message = try WireFormat.encode(WatchEvent.strengthEffort(sessionID: id, value: 8))
        guard case .strengthEffort(let session, let value)? = try WireFormat.decode(WatchEvent.self, from: message) else { Issue.record("falsches Ereignis"); return }
        #expect(session == id && value == 8)
    }
}
