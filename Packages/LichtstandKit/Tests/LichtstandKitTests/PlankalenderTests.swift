import Foundation
import Testing
@testable import LichtstandAktionen
@testable import LichtstandKit

/// Nachgestellter Kalender. Hält sich wie der echte nur an Kennungen und kennt auch fremde Einträge.
@MainActor private final class FakeStore: PlanCalendarStore {
    struct Broken: Error {}
    struct Entry: Equatable { var unit: UUID?, day: DayKey, title: String, isPlain = true }
    var access = CalendarAccess.granted
    /// Kalender nach Kennung, darin Einträge nach Kennung.
    var calendars: [String: [String: Entry]] = ["fremd": ["f1": Entry(unit: nil, day: lastDay.adding(1), title: "Zahnarzt")]]
    var created = 0, commits = 0, number = 0, asked: [String] = []
    /// Abbruch: vor dem Anlegen, danach oder beim Eintragen.
    var failsBefore = false, failsAfter = false, failsToApply = false, failsToDelete = false
    /// Der Kalenderdienst vergisst die Kennungen oder ändert Titel.
    var losesUnits = false, changesTitles = false

    /// Eben in einer anderen App gelöscht: Bis zum frischen Blick steht der Kalender noch da, aber leer.
    var ghosts: Set<String> = []
    func hasCalendar(_ id: String) -> Bool { calendars[id] != nil || ghosts.contains(id) }
    /// iOS meldet auch, was die App selbst auslöst.
    var hasReport = false
    func reload() { ghosts = []; hasReport = true }
    func deleteElsewhere(_ id: String) { calendars[id] = nil; ghosts.insert(id) }
    func createCalendar(_ remember: (String) throws -> Void) throws -> String {
        let id = "neu\(created + 1)"
        try remember(id)
        if failsBefore { throw Broken() }
        created += 1; calendars[id] = [:]
        if failsAfter { throw Broken() }
        return id
    }
    func entries(in id: String, from: Date) throws -> [StoredEntry] {
        asked.append(id)
        return (calendars[id] ?? [:]).filter { $0.value.day.start(berlin) >= from }.map { StoredEntry(id: $0.key, unit: $0.value.unit, day: $0.value.day, title: $0.value.title, isPlain: $0.value.isPlain) }
    }
    func apply(_ steps: CalendarSteps, in id: String) throws {
        hasReport = true
        if failsToApply { throw Broken() }
        commits += 1
        for entry in steps.new { number += 1; calendars[id]?["e\(number)"] = Entry(unit: losesUnits ? nil : entry.unit, day: entry.day, title: entry.title) }
        for change in steps.changed { calendars[id]?[change.id] = Entry(unit: change.entry.unit, day: change.entry.day, title: changesTitles ? "anders" : change.entry.title) }
        for gone in steps.gone { calendars[id]?[gone] = nil }
    }
    func contents(of id: String) -> CalendarContents {
        let all = (calendars[id] ?? [:]).values
        return CalendarContents(planned: all.count(where: { $0.unit != nil }), others: all.count(where: { $0.unit == nil }))
    }
    func deleteCalendar(_ id: String) throws { if failsToDelete { throw Broken() }; calendars[id] = nil }
}
@MainActor private final class FakeMemory: PlanCalendarMemory {
    struct Locked: Error {}
    var record: PlanCalendarRecord?, isLocked = false
    func load() throws -> PlanCalendarRecord? { if isLocked { throw Locked() }; return record }
    func save(_ record: PlanCalendarRecord) throws { if isLocked { throw Locked() }; self.record = record }
}

private extension PlanCalendar {
    func sync(_ plans: [TrainingPlan]) { sync(OwnPlans(plans)) }
    func retry(_ plans: [TrainingPlan]) { retry(OwnPlans(plans)) }
    func turnOn(_ plans: [TrainingPlan]) { turnOn(OwnPlans(plans)) }
}

/// Geplante Trainings im eigenen Kalender: nichts doppelt, nichts Fremdes angefasst, nichts Geschütztes darin.
@MainActor @Suite struct PlankalenderTests {
    private let store = FakeStore(), memory = FakeMemory()
    /// Wie nach einem Neustart der App: derselbe Kalender, derselbe Schlüsselbund.
    private func start() -> PlanCalendar { PlanCalendar(store: store, memory: memory, clock: { at(lastDay, 19) }, calendar: { berlin }) }
    private let plans = planWorld().own.plans
    private func titles(_ id: String = "neu1") -> [String] { (store.calendars[id] ?? [:]).values.sorted { $0.day < $1.day }.map { "\($0.day) \($0.title)" } }

    /// Der laufende Plan begann letzte Woche. Ab heute stehen fünf Läufe drin, vergangene kommen nicht nach.
    @Test func laufenderPlanAbHeute() {
        let own = start()
        own.turnOn(plans)
        #expect(own.state == .on && own.problem == nil && memory.record == PlanCalendarRecord(calendar: "neu1", isOn: true))
        #expect(titles() == ["2026-06-18 Lauf 2b, 30 Minuten", "2026-06-22 Lauf 3a, 30 Minuten", "2026-06-25 Lauf 3b, 30 Minuten", "2026-06-29 Lauf 4a, 30 Minuten", "2026-07-02 Lauf 4b, 30 Minuten"])
        #expect(store.calendars["fremd"]?.count == 1 && Set(store.asked) == ["neu1"], "Fremde Kalender liest die App dafür nicht einmal")
        own.sync(plans)
        #expect(store.commits == 1, "Ohne Änderung wird nichts geschrieben")
    }

    /// Verschieben, umbenennen, streichen, dazunehmen, pausieren und wieder zurück. Egal, wer den Plan ändert.
    @Test func aenderungenZiehenNach() throws {
        let own = start()
        own.turnOn(plans)
        let before = titles(), ids = Set(try #require(store.calendars["neu1"]).keys)
        var changed = plans
        changed[0].weeks[1][1].weekday = 6; changed[0].weeks[2][0].title = "Intervalle"; changed[0].weeks[3].remove(at: 0)
        changed[0].weeks[3].append(PlannedWorkout(weekday: 7, title: "Langer Lauf", kind: .running, targetMinutes: 60))
        own.sync(changed)
        #expect(titles() == ["2026-06-20 Lauf 2b, 30 Minuten", "2026-06-22 Intervalle, 30 Minuten", "2026-06-25 Lauf 3b, 30 Minuten", "2026-07-02 Lauf 4b, 30 Minuten", "2026-07-05 Langer Lauf, 60 Minuten"])
        #expect(Set(try #require(store.calendars["neu1"]).keys).intersection(ids).count == 4, "Geändertes behält seinen Eintrag")
        own.sync(plans)      // Rückgängig
        #expect(titles() == before)
        var paused = plans
        paused[0].status = .paused
        own.sync(paused)
        #expect(titles().isEmpty)
        paused[1].status = .active
        own.sync(paused)
        #expect(titles() == [], "Dienstag dieser Woche ist schon vorbei")
        own.sync(plans)
        #expect(titles() == before)
    }

    /// Mit Beispieldaten sind die eigenen Pläne nicht zu sehen. Dann passiert nichts, auch kein Löschen.
    @Test func beispieldatenFassenNichtsAn() {
        let own = start()
        own.turnOn(plans)
        let before = store.calendars
        own.sync(nil)
        #expect(store.calendars == before && store.commits == 1)
    }

    /// Neustart, Abbruch beim Anlegen und beim Eintragen: Es bleibt bei einem Kalender und einem Eintrag je Training.
    @Test func nichtsDoppelt() {
        start().turnOn(plans)
        for _ in 0..<3 { start().sync(plans) }
        #expect(store.created == 1 && store.commits == 1 && titles().count == 5)
        // Doppelt eingetragen, zum Beispiel aus einer Sicherung: Eins davon geht wieder.
        let twin = store.calendars["neu1"]!.values.first!
        store.calendars["neu1"]!["zz"] = twin
        start().sync(plans)
        #expect(titles().count == 5 && store.calendars["neu1"]!["zz"] == nil)
    }

    /// In der Kalender-App gelöscht, während Lichtstand offen ist: Die App trägt nichts mehr ein, auch nicht ein einziges Mal, und legt keinen neuen an.
    @Test func vonHandGeloescht() {
        let own = start()
        own.turnOn(plans)
        store.deleteElsewhere("neu1")
        own.sync(plans)
        #expect(own.state == .missing && own.problem == nil && store.commits == 1 && store.created == 1 && store.calendars["neu1"] == nil)
        // Auch beim Wiedereinschalten. Einen neuen gibt es erst nach dem zweiten Blick, und nur einen.
        let other = start()
        store.ghosts = ["neu1"]
        other.turnOn(plans)
        #expect(other.state == .missing && store.commits == 1 && store.created == 1)
        other.turnOn(plans)
        #expect(other.state == .on && store.created == 2 && titles("neu2").count == 5)
    }

    /// Löscht jemand nur die Einträge, steht der Kalender noch da und wird wieder gefüllt, jedes Training genau einmal.
    @Test func nurGeleert() {
        let own = start()
        own.turnOn(plans)
        store.calendars["neu1"] = [:]
        own.sync(plans); own.sync(plans)
        #expect(own.state == .on && store.commits == 2 && titles().count == 5)
    }

    @Test func abbruchHinterlaesstKeinenUnbekanntenKalender() {
        store.failsBefore = true
        let first = start()
        first.turnOn(plans)
        #expect(first.state == .off && first.problem != nil && store.created == 0)
        store.failsBefore = false; store.failsAfter = true
        let second = start()
        second.turnOn(plans)
        // Er ist da, und die App weiß es: Er lässt sich weiter benutzen oder löschen.
        #expect(second.state == .left && store.created == 1)
        store.failsAfter = false
        let third = start()
        third.check()
        #expect(third.state == .left)
        third.turnOn(plans)
        #expect(third.state == .on && store.created == 1 && titles().count == 5)

        store.failsToApply = true
        third.sync([])
        #expect(third.problem != nil && titles().count == 5)
        store.failsToApply = false
        start().sync([])
        #expect(titles().isEmpty)
    }

    /// Lässt sich die Kennung nicht sichern, entsteht kein Kalender. Ohne lesbaren Stand passiert gar nichts.
    @Test func gesperrterSchluesselbund() {
        let own = start()
        own.check()
        memory.isLocked = true
        own.turnOn(plans)
        #expect(store.created == 0 && own.problem != nil)
        let locked = start()
        locked.turnOn(plans); locked.sync(plans); locked.turnOff(deletes: true)
        #expect(locked.state == .unknown && store.created == 0 && store.calendars.keys.sorted() == ["fremd"])
    }

    /// Gelöscht wird nur der Kalender mit der gespeicherten Kennung, nie einer, der bloß so heißt oder daneben liegt.
    @Test func geloeschtWirdNurDerEigene() {
        store.calendars["gleicherName"] = ["x": .init(unit: UUID(), day: lastDay, title: "Lauf")]
        let stranger = start()
        stranger.turnOff(deletes: true)
        #expect(store.calendars.count == 2 && stranger.contents == nil, "Ohne Kennung wird nichts gelöscht")
        memory.record = PlanCalendarRecord(calendar: "gibtEsNicht", isOn: true)
        let lost = start()
        lost.check()
        #expect(lost.state == .missing && lost.contents == nil)
        lost.sync(plans); lost.turnOff(deletes: true)
        #expect(store.calendars.count == 2 && store.created == 0 && store.commits == 0 && lost.state == .off)

        let own = start()
        own.turnOn(plans)
        store.calendars["neu1"]?["eigener"] = .init(unit: nil, day: lastDay.adding(3), title: "Trikots waschen")
        own.sync(plans)
        #expect(store.calendars["neu1"]?["eigener"] != nil && own.contents == CalendarContents(planned: 5, others: 1))
        own.turnOff(deletes: true)
        #expect(own.state == .off && store.calendars.keys.sorted() == ["fremd", "gleicherName"] && memory.record == PlanCalendarRecord())
    }

    @Test func ausschaltenOhneLoeschen() {
        let own = start()
        own.turnOn(plans)
        own.turnOff(deletes: false)
        own.sync([])
        #expect(own.state == .left && titles().count == 5 && own.ownCalendar == "neu1")
        store.failsToDelete = true
        own.turnOff(deletes: true)
        #expect(own.state == .left && own.problem != nil && own.ownCalendar == "neu1")
        store.failsToDelete = false
        own.turnOff(deletes: true)
        #expect(own.state == .off && store.calendars["neu1"] == nil)
    }

    /// Recht entzogen, Kalender von Hand gelöscht: Die App sagt es, legt nichts von selbst neu an und macht nach der Rückkehr weiter.
    @Test func rechtUndKalenderVerschwinden() {
        let own = start()
        own.turnOn(plans)
        store.access = .denied
        own.sync([])
        #expect(own.state == .noPermission && titles().count == 5)
        own.turnOff(deletes: true)
        #expect(own.state == .off && own.ownCalendar == "neu1" && store.calendars["neu1"] != nil, "Ohne Recht bleibt er, und die App weiß es noch")
        store.access = .granted
        own.check()
        #expect(own.state == .left)
        own.turnOn(plans)
        #expect(own.state == .on && store.created == 1)
        let saved = store.calendars.removeValue(forKey: "neu1")
        own.sync(plans)
        #expect(own.state == .missing && store.created == 1)
        store.calendars["neu1"] = saved
        own.sync(plans)
        #expect(own.state == .on && titles().count == 5)
        store.calendars["neu1"] = nil
        own.turnOn(plans)
        #expect(own.state == .on && store.created == 2 && titles("neu2").count == 5)
    }

    /// Behält ein Kalenderdienst Kennung oder Titel nicht, entstehen trotzdem keine Kopien, und die App schreibt nicht endlos.
    @Test func eigenwilligerKalenderdienst() {
        store.losesUnits = true
        let own = start()
        own.turnOn(plans)
        for _ in 0..<5 { own.sync(plans) }
        #expect(titles().count == 5 && store.commits == 1)

        store.losesUnits = false; store.calendars["neu1"] = [:]
        own.sync(plans)
        store.changesTitles = true
        var renamed = plans
        renamed[0].weeks[2][0].title = "Intervalle"
        let before = store.commits
        for _ in 0..<9 { own.sync(renamed) }
        #expect(store.commits == before + 3 && own.problem != nil)
    }

    /// Meldet iOS auch, was die App selbst ausgelöst hat, endet der Abgleich trotzdem, egal warum etwas fehlt. „Erneut versuchen“ schreibt wieder.
    @Test func eigeneMeldungenLaufenNichtImKreis() {
        let own = start()
        var changed = plans
        /// Wie die App: Jede Meldung führt zu einem weiteren Abgleich.
        func rounds() -> Int {
            var count = 0
            while store.hasReport, count < 50 { store.hasReport = false; own.sync(OwnPlans(changed), isReport: true); count += 1 }
            return count
        }
        own.turnOn(plans)
        #expect(rounds() <= 2 && own.problem == nil)

        // Der Kalender behält etwas nicht.
        store.changesTitles = true; changed[0].weeks[2][0].title = "Intervalle"
        var before = store.commits
        own.sync(changed)
        #expect(rounds() <= 4 && store.commits == before + 3 && own.problem?.contains("behält die Trainings nicht") == true)
        own.sync(changed)
        #expect(rounds() == 0 && store.commits == before + 3, "Aufgegeben ist aufgegeben")
        own.retry(changed)
        #expect(store.commits == before + 4, "Der Knopf tut nichts")
        #expect(rounds() <= 4 && own.problem?.contains("behält die Trainings nicht") == true)
        store.changesTitles = false
        own.retry(changed)
        #expect(rounds() <= 2 && own.problem == nil && titles().contains { $0.contains("Intervalle") })

        // Das Sichern scheitert. Die eigene Meldung versucht es nicht neu, das nächste Öffnen schon, und eine echte Änderung auch.
        store.failsToApply = true; changed[0].weeks[2][0].title = "Bergauf"
        own.sync(changed)
        #expect(rounds() <= 2 && own.problem?.contains("ließen sich nicht eintragen") == true)
        store.failsToApply = false; before = store.commits
        own.sync(OwnPlans(changed), isReport: true)
        #expect(store.commits == before && own.problem != nil)
        own.sync(changed)
        #expect(store.commits == before + 1 && rounds() <= 2 && own.problem == nil && titles().contains { $0.contains("Bergauf") })
    }

    /// Der Kalender kann in iCloud liegen und auf anderen Geräten erscheinen.
    @Test func nichtsGeschuetztesImKalender() {
        let names = ["Lauf in der Periode", "Nach der Blutabnahme locker", "Laborwerte abwarten", "Weckerlauf", "Meine Tage"]
        var units = names.map { PlannedWorkout(weekday: 5, title: $0, kind: .running, targetMinutes: 30) }
        units.append(PlannedWorkout(weekday: 5, title: " \n", kind: .strength, targetMinutes: 0))
        var plan = TrainingPlan(name: "Zyklusplan", goal: "Ferritin 12", start: lastDay.monday, weeks: [units], status: .active)
        let shown = PlanEntry.all([plan], from: lastDay)
        #expect(shown.map(\.title) == Array(repeating: "Laufen, 30 Minuten", count: 5) + [WorkoutKind.strength.name])
        let all = shown.map { $0.title + $0.link + $0.note }.joined()
        #expect(!["Zyklus", "Periode", "Ferritin", "Blut", "Labor", "Tage"].contains { all.contains($0) })
        plan.weeks[0][0].title = String(repeating: "lang ", count: 60)
        #expect((PlanEntry.all([plan], from: lastDay).first?.title.count ?? 999) < 110)
    }

    @Test func kennungAusLinkOderNotiz() {
        let entry = PlanEntry(unit: UUID(), day: lastDay, title: "Lauf")
        #expect(PlanEntry.unit(link: entry.link, note: nil) == entry.unit && PlanEntry.unit(link: nil, note: entry.note) == entry.unit)
        #expect(PlanEntry.unit(link: "https://example.org", note: "Turnschuhe mitnehmen") == nil && PlanEntry.unit(link: nil, note: nil) == nil && PlanEntry.unit(link: nil, note: "Kennung: abc") == nil)
        #expect(URL(string: entry.link)?.absoluteString == entry.link)
    }

    @Test func rueckfrageNenntWasVerschwindet() {
        func text(_ planned: Int, _ others: Int) -> String { CalendarContents(planned: planned, others: others).text.replacingOccurrences(of: "\u{A0}", with: " ") }
        #expect(text(12, 0).hasPrefix("Löschst du den Kalender, verschwinden 12 Trainings. ") && text(1, 0).contains("verschwindet ein Training. "))
        #expect(text(12, 2).contains("12 Trainings und 2 Einträge, die nicht von Lichtstand stammen. ") && text(3, 1).contains("verschwinden 3 Trainings und ein Eintrag, der nicht von Lichtstand stammt. "))
        #expect(text(0, 1).contains("verschwindet ein Eintrag, der nicht von Lichtstand stammt. ") && text(0, 0).contains("steht gerade nichts"))
    }

    // MARK: Funde der ersten Prüfung

    /// Ein Fehler ist kein Versuch, den der Kalender nicht behalten hat. Danach geht es ohne Neustart weiter.
    @Test func fehlerZaehltNichtAlsVersuch() {
        let own = start()
        own.turnOn([])
        store.failsToApply = true
        for _ in 0..<5 {
            own.sync(plans)
            #expect(own.problem?.contains("ließen sich nicht eintragen") == true, "\(own.problem ?? "kein Hinweis")")
        }
        store.failsToApply = false
        own.sync(plans)
        #expect(own.problem == nil && titles().count == 5)
    }

    /// „Noch nicht gefragt“ ist kein Nein.
    @Test func nochNichtGefragt() {
        let own = start()
        own.turnOn(plans)
        store.access = .notAsked
        own.sync([])
        #expect(own.state == .notAsked && titles().count == 5)
        store.access = .granted
        own.sync(plans)
        #expect(own.state == .on && titles().count == 5)
    }

    /// Eine verpasste Einheit, die auf einen späteren Tag rückt, steht danach nur dort. Vergangenes ohne neuen Tag bleibt.
    @Test func verpassteEinheitNimmtIhrenEintragMit() {
        let own = start()
        own.turnOn(plans)
        var late = plans, earlier = plans[0].weeks[1][0]
        let done = plans[0].weeks[0][1]
        store.calendars["neu1"]!["verpasst"] = .init(unit: earlier.id, day: lastDay.adding(-2), title: "Lauf 2a, 30 Minuten")
        store.calendars["neu1"]!["erledigt"] = .init(unit: done.id, day: lastDay.adding(-6), title: "Lauf 1b, 30 Minuten")
        own.sync(plans)
        #expect(titles().count == 7, "Vergangenes bleibt, wie es war")
        earlier.weekday = 5
        late[0].weeks[1][0] = earlier
        own.sync(late)
        #expect(store.calendars["neu1"]!["verpasst"]?.day == lastDay.adding(2) && store.calendars["neu1"]!["erledigt"]?.day == lastDay.adding(-6) && titles().count == 7)
    }

    /// Eine beschädigte Plandatei räumt den Kalender nicht aus, auch nicht beim Start danach, wenn die leere Liste längst als heile Datei daliegt.
    @Test func beschaedigterPlanRaeumtNichtsAus() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("plan-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: home) }
        func files() -> FileStore { FileStore(folder: home, confidentialFolder: home.appendingPathComponent("vertraulich")) }
        var first = files(), own = UserCollections()
        own.plans = plans
        try first.save(UserData(own: own))
        start().turnOn(plans)
        try Data("kaputt".utf8).write(to: home.appendingPathComponent("plaene.json"))
        for _ in 0..<2 {
            var next = files(), read = UserCollections(), reading = PlanReading.none
            do { read = try next.load(); reading = next.plans } catch let problem as FileStore.LoadProblem { read = problem.collections; reading = problem.plans }
            let own = start(), data = UserData(own: read)
            own.sync(data.ownPlans(reading))
            try next.save(data)
            #expect(read.plans.isEmpty && titles().count == 5 && own.isWaiting && own.problem == nil)
        }
        // Läuft wieder ein Plan, folgt der Kalender ihm wie sonst, auch wenn er noch in derselben Sitzung endet.
        let later = start()
        later.sync(OwnPlans([], isPartial: true))
        #expect(later.isWaiting)
        var new = plans
        new[0].weeks = [[], [], [PlannedWorkout(weekday: 3, title: "Neu", kind: .running, targetMinutes: 20)]]
        later.sync(OwnPlans(new, isPartial: true))
        #expect(titles() == ["2026-06-24 Neu, 20 Minuten"] && !later.isWaiting)
        later.sync(OwnPlans([], isPartial: true))
        #expect(titles().isEmpty && !later.isWaiting)
    }

    /// Gesperrt oder noch nicht gelesen heißt: nichts anfassen. Beispieldaten auch.
    @Test func ungelesenesUndBeispieldatenSindKeinePlaene() throws {
        var own = UserCollections()
        own.plans = plans
        let whole = PlanReading(isRead: true, isPartial: false)
        #expect(UserData(own: own).ownPlans(.none) == nil && UserData(own: own).ownPlans(whole) == OwnPlans(plans))
        own.settings.demoMode = true
        #expect(UserData(own: own).ownPlans(whole) == nil)
    }

    /// Nach einer Neuinstallation kennt die App ihren Kalender noch, aber keinen Plan. Einschalten allein löscht nichts.
    @Test func einschaltenOhnePlanLoeschtNichts() {
        start().turnOn(plans)
        memory.record = PlanCalendarRecord(calendar: "neu1")
        let own = start()
        own.turnOn([])
        #expect(own.state == .on && own.isWaiting && titles().count == 5)
        start().sync([])
        #expect(titles().count == 5, "Auch nach einem Neustart")
        own.sync(plans)
        #expect(!own.isWaiting && titles().count == 5)
        own.sync([])
        #expect(titles().isEmpty)
    }

    /// Ganztägiges endet je nach Kalenderdienst anders, auch am Tag der Zeitumstellung mit 23 oder 25 Stunden.
    @Test func letzterTagEinesGanztaegigen() {
        for day in [lastDay, DayKey(year: 2026, month: 3, day: 29), DayKey(year: 2026, month: 10, day: 25)] {
            let start = day.start(berlin), next = day.adding(1).start(berlin)
            #expect([start, next, next.addingTimeInterval(-1)].allSatisfy { DayKey(lastOf: start, $0, calendar: berlin) == day })
            #expect(DayKey(lastOf: start, next.addingTimeInterval(1), calendar: berlin) == day.adding(1))
        }
    }

    // MARK: Funde der Nachprüfung

    /// Fällt der Abgleich gerade in dem Start aus, der den Schaden bemerkt, weiß es der nächste trotzdem noch.
    @Test(arguments: ["Beispieldaten", "andere Datei gesperrt", "beendet vor dem ersten Abgleich"]) func verlustBleibtBekannt(_ way: String) throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("plan-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: home) }
        func files() -> FileStore { FileStore(folder: home, confidentialFolder: home.appendingPathComponent("vertraulich")) }
        func read(_ files: inout FileStore) throws -> (UserData, PlanReading, isLocked: Bool) {
            do { return (UserData(own: try files.load()), files.plans, false) } catch let problem as FileStore.LoadProblem { return (UserData(own: problem.collections), problem.plans, !problem.locked.isEmpty) }
        }
        var first = files(), own = UserCollections()
        own.plans = plans; own.settings.demoMode = way == "Beispieldaten"
        try first.save(UserData(own: own))
        start().turnOn(plans)
        try Data("kaputt".utf8).write(to: home.appendingPathComponent("plaene.json"))
        // Ein Ordner an der Stelle der Datei lässt sich nicht lesen, wie eine gesperrte Datei.
        let meals = home.appendingPathComponent("mahlzeiten.json")
        if way == "andere Datei gesperrt" { try FileManager.default.removeItem(at: meals); try FileManager.default.createDirectory(at: meals, withIntermediateDirectories: true) }

        var second = files()
        var (data, reading, isLocked) = try read(&second)
        #expect(isLocked == (way == "andere Datei gesperrt"))
        if way == "Beispieldaten" { #expect(data.ownPlans(reading) == nil); try second.save(data) }
        if isLocked { try FileManager.default.removeItem(at: meals) }

        var third = files()
        (data, reading, isLocked) = try read(&third)
        data.change(\.settings) { $0.demoMode = false }
        let calendar = start()
        calendar.sync(data.ownPlans(reading))
        #expect(!isLocked && data.own.plans.isEmpty && titles().count == 5 && calendar.isWaiting)

        // Mit einem neuen Plan ist der Verlust vorbei, auch für spätere Starts.
        data.change(\.plans) { $0 = self.plans }
        try third.save(data)
        calendar.sync(data.ownPlans(reading))
        #expect(!calendar.isWaiting)
        data.change(\.plans) { $0 = [] }
        try third.save(data)
        var fourth = files()
        (data, reading, isLocked) = try read(&fourth)
        start().sync(data.ownPlans(reading))
        #expect(titles().isEmpty)
    }

    /// Geht ein pausierter Plan weiter, rückt auch Erledigtes auf einen neuen Tag. Was vergangen ist, bleibt trotzdem stehen.
    @Test func erledigtesWandertNicht() {
        let own = start()
        own.turnOn(plans)
        var moved = plans
        moved[0].weeks[1][0].isDone = true; moved[0].weeks[1][0].weekday = 5
        store.calendars["neu1"]!["erledigt"] = .init(unit: plans[0].weeks[1][0].id, day: lastDay.adding(-2), title: "Lauf 2a, 30 Minuten")
        for _ in 0..<2 { own.sync(moved) }
        #expect(store.calendars["neu1"]!["erledigt"]?.day == lastDay.adding(-2) && store.commits == 2)
    }

    /// „Alles löschen“ hält auch, wenn der Schlüsselbund nichts annimmt oder den Stand erst danach hergibt.
    @Test func vergessenGiltAuchOhneSichern() {
        start().turnOn(plans)
        let own = start(), late = start()
        own.sync(plans)
        memory.isLocked = true
        own.forget(); late.forget()
        own.sync([])
        memory.isLocked = false
        own.sync([]); late.sync([])
        #expect(titles().count == 5 && own.state == .left && late.state == .left && own.problem == nil)
        own.turnOn(plans)
        own.sync([])
        #expect(own.state == .on && titles().isEmpty, "Nach dem Einschalten folgt er wieder dem Plan")
    }
}
