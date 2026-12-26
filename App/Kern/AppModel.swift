import Foundation
import LichtstandAktionen
import LichtstandHealth
import LichtstandKit
import Observation
import UIKit

/// Zentraler Zustand der iPhone-App. Oberflächen lesen hier und rufen die Methoden auf; sie speichern nie selbst.
@MainActor @Observable
final class AppModel {
    enum Phase: Equatable { case loading, ready, failed(String) }

    private(set) var phase: Phase = .loading
    private(set) var isRefreshing = false
    private(set) var lastRefresh: Date?
    /// Apple Health wurde noch nie um Zugriff gebeten. Eigene Einträge funktionieren trotzdem. In den Beispieldaten immer `false`.
    private(set) var needsHealthAccess = false
    /// Letzter Fehler beim Speichern oder Schreiben nach Apple Health; die Oberfläche zeigt ihn als Hinweis.
    var notice: String? { didSet { noticeTitle = nil } }
    /// Überschrift über genau diesem `notice`, sonst „Hinweis“. Nur `tell` setzt sie, jeder weitere Hinweis beginnt ohne.
    private(set) var noticeTitle: String?
    func tell(_ text: String, title: String) { notice = text; noticeTitle = title }
    /// Eine Antwort des Assistenten ist da, und niemand hat sie gesehen. Eigener Hinweis mit einem Knopf dorthin.
    var finishedAnswer: FinishedAnswer?

    /// Eigene Daten und Beispieldaten, streng getrennt. Gespeichert werden nur die eigenen.
    private(set) var userData = UserData()
    var data: UserCollections { userData.shown }
    private(set) var records: [DayKey: DayRecord] = [:]
    private(set) var output = EngineOutput()
    private var days = ShownDays(today: AppModel.startDay)
    var selectedDay: DayKey { get { days.selected } set { days.selected = newValue } }
    /// Der laufende Tag, beobachtet: `DayKey.today` allein zeichnet um Mitternacht nichts neu.
    var day: DayKey { days.today }
    let cycle = ZyklusStand()
    @ObservationIgnored private(set) lazy var actions = ActionRunner(host: self)

    @ObservationIgnored let health: HealthGateway
    @ObservationIgnored private let store: LocalStore
    /// Berichte, Widgets und Uhr. Einträge melden sich nur an, wer frische Werte braucht, wartet mit `settled()`.
    @ObservationIgnored private lazy var recalculation = Recalculation<Calculation, Calculation>(
        read: { [weak self] in self?.calculation }, calculate: { input in await Task.detached(priority: .userInitiated) { await input.run() }.value },
        take: { [weak self] in self?.show($0) })
    /// Messwerte aus Apple Health oder, im Demo-Modus, aus dem Beispiel; ohne die eigenen Einträge.
    /// Beobachtet, damit Tagessummen einen Eintrag sofort zeigen.
    var cache = RecordCache()
    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var isStarting = false
    @ObservationIgnored private var isErasing = false
    @ObservationIgnored private var planReading = PlanReading.none
    @ObservationIgnored private var isServerConnected = false
    @ObservationIgnored private var isSettlingAccess = false
    /// Nummer der letzten Speicherung, damit eine ältere keine neuere überholt.
    @ObservationIgnored private var saveNumber = 0
    @ObservationIgnored private var observer: Task<Void, Never>?
    @ObservationIgnored private var refreshAgain = false
    /// Verweigerte Schreibrechte einmal je App-Start melden, nicht bei jedem Glas Wasser.
    @ObservationIgnored private var toldAboutDenial = false
    /// Im Demo-Modus eingetragene Getränke; nur sie lassen sich dort zurücknehmen.
    @ObservationIgnored private var demoDrinks: [LocalValue] = []
    /// Zuletzt gezeigte Seite, damit „Warum ist der Wert so?“ im Gespräch zur Seite passt.
    @ObservationIgnored var lastPage: ShownPage?

    init(health: HealthGateway = HealthGateway(), store: LocalStore = LocalStore()) { self.health = health; self.store = store }

    private static var startDay: DayKey {
        #if DEBUG
        if Pruefansicht.startsYesterday { return DayKey.today.adding(-1) }
        #endif
        return .today
    }

    /// Um Mitternacht oder beim ersten Öffnen am neuen Tag. Lädt neu, wenn schon etwas geladen ist oder gerade lädt.
    func checkDay() async {
        guard days.move(to: .today), phase != .loading || isRefreshing else { return }
        await refresh()
        if data.settings.weatherEnabled { await WeatherService.shared.refresh() }
    }

    // MARK: Lesen

    var today: DayReport? { output.days[.today] }
    /// Uhrzeit, zu der die gezeigten Werte gehören. Die Beispieldaten reichen immer bis zum Abend.
    var clock: Date {
        #if DEBUG
        if let fixed = Pruefansicht.fixedClock { return fixed }
        #endif
        return userData.isDemo ? DemoData.clock() : Date()
    }
    var selected: DayReport? { output.days[selectedDay] }
    func report(_ day: DayKey) -> DayReport? { output.days[day] }
    func record(_ day: DayKey) -> DayRecord? { records[day] }
    /// Der Tag mit allem bis eben Eingetragenen. `record` und die Berichte folgen erst nach dem Rechnen, bis dahin trüge man sonst doppelt ein.
    func entered(_ day: DayKey) -> DayRecord? { cache.day(day, with: data.localValues) }
    /// Tage aufsteigend, die Daten haben; höchstens `count` bis heute.
    func recentDays(_ count: Int) -> [DayReport] { (0..<count).reversed().compactMap { output.days[DayKey.today.adding(-$0)] } }
    var allWorkouts: [Workout] { records.values.flatMap(\.workouts).sorted { $0.start > $1.start } }
    var exercises: [Exercise] { ExerciseLibrary.all + data.customExercises }
    func exercise(_ id: String) -> Exercise? { ExerciseLibrary.find(id) ?? data.customExercises.first { $0.id == id } }
    func entry(_ tagID: String, on day: DayKey) -> JournalEntry? { data.journal.first { $0.day == day && $0.tagID == tagID } }
    func meals(on day: DayKey) -> [MealEntry] { data.meals.filter { DayKey($0.date) == day }.sorted { $0.date < $1.date } }
    var activePlan: TrainingPlan? { data.plans.first { $0.status == .active } }

    // MARK: Laden

    /// Beliebig oft aufrufbar: Im Hintergrund geweckt und später geöffnet startet die App im selben Prozess zweimal.
    func start() async {
        guard !isStarting else { return }
        // Auch ein Lauf im Hintergrund räumt auf.
        guard !isLoaded else { Gespraeche.shared.prune(self); await refresh(); return }
        isStarting = true; defer { isStarting = false }
        #if DEBUG
        _ = Zuruf.listens
        if Pruefansicht.isFresh { saveNumber += 1; try? await store.erase(number: saveNumber) }
        if Pruefansicht.breaksPlans { await store.breakPlans() }
        #endif
        // Der Wecker richtet sich nur nach einer Sammlung, die wirklich gelesen wurde.
        var isComplete = false
        do { let (own, plans) = try await store.load(); userData = UserData(own: own); planReading = plans; isLoaded = true; isComplete = true }
        catch let problem as FileStore.LoadProblem {
            // Gesperrte Dateien liest der nächste Start noch einmal.
            userData = UserData(own: problem.collections); planReading = problem.plans; isLoaded = problem.locked.isEmpty; notice = problem.localizedDescription
        }
        catch { notice = "Gespeicherte Einträge konnten nicht gelesen werden: \(error.localizedDescription)" }
        // Vor allem anderen: Abgelaufenes ist nie zu sehen, auch nicht, wenn die App lange zu war.
        if userData.prune(at: Gespraeche.now), isLoaded { save() }
        let own = userData.own.wakeAlarm
        if let ownAlarm = Wecker.shared.follow(isComplete || !own.isUntouched ? own : nil), ownAlarm != own { userData.adopt(ownAlarm); if isLoaded { save() } }
        #if DEBUG
        if Pruefansicht.current != nil {
            userData.change(\.settings) { $0.onboardingDone = true; $0.demoMode = !Pruefansicht.usesOwnData; $0.weatherEnabled = Pruefansicht.hasWeather; $0.cycle.isOn = Pruefansicht.hasCycle }
            // Was ein früherer Test im Assistenten eingestellt hat, bliebe sonst liegen.
            userData.change(\.settings) { $0.usesMemory = !Pruefansicht.hasNoMemory; $0.persona = .calm; $0.toneWish = "" }
            if Pruefansicht.hasWeather { WeatherService.shared.show(.init(temperature: 4, symbol: "cloud.fill", text: "Bedeckt", place: "Hamburg")) }
        }
        #endif
        forgetValues()
        connectWatch()
        // Vor dem Server: Sonst hieße es in einem gespeicherten Gespräch kurz, der Assistent dürfe den Kalender nicht mehr lesen.
        KalenderZugang.shared.connect(self)
        await connectServer()
        await recoverActions()
        await refresh()
        observeHealth()
    }

    /// Bringt Unterbrochenes zu Ende. Danach kennt jedes Gespräch, was aus seinen Vorschlägen gemerkt wurde.
    private func recoverActions() async {
        await actions.recover()
        var talks = data.talks
        if talks.catchUp(with: data.changes, memories: data.memories.lines) { update(\.talks, recompute: false) { $0 = talks } }
    }

    // MARK: Assistent

    /// Beispieldaten gehen nie an den Server.
    var isServerBlocked: Bool {
        #if DEBUG
        if NachgestellterServer.isOn { return NachgestellterServer.isDemo }
        #endif
        return data.settings.demoMode
    }

    /// Wer im Gespräch wirklich antwortet. Ohne Server und mit Beispieldaten ist Claude nie dabei.
    var coach: AppSettings.CoachProvider {
        data.settings.coach == .claude && (isServerBlocked || !ServerZugang.shared.isConfigured) ? .rules : data.settings.coach
    }

    private func connectServer() async {
        // Gesperrte Dateien heißt meist auch gesperrter Schlüsselbund. Dann entscheidet der nächste Start.
        guard isLoaded else { return }
        await ServerZugang.shared.connect { [weak self] in self?.isServerBlocked ?? true }
        Abgleich.shared.connect(self)
        #if DEBUG
        // Die Einstellung eines früheren Tests bleibt auf dem Simulator liegen.
        if NachgestellterServer.isOn { userData.change(\.settings) { $0.coach = NachgestellterServer.isSignedIn || NachgestellterServer.isMoved ? .claude : .rules } }
        else if Pruefansicht.current != nil { userData.change(\.settings) { $0.coach = .rules } }
        #endif
        isServerConnected = true
        await settleAccess()
    }

    /// Fehlt der Zugang zu Claude, antwortet Lichtstand selbst und sagt warum. Im Hintergrund wartet das: Dort sähe den Hinweis niemand.
    func settleAccess() async {
        guard isServerConnected, !isSettlingAccess, UIApplication.shared.applicationState != .background else { return }
        isSettlingAccess = true; defer { isSettlingAccess = false }
        let access = await ServerZugang.shared.knownAccess()
        let lost = LostAccess(isClaudeChosen: userData.own.settings.coach == .claude, hasServer: ServerZugang.shared.isConfigured, access: access, hasOldKey: ZugangsTresor.hasOldKey())
        if let note = lost.note {
            userData.change(\.settings) { $0.coach = .rules }
            notice = note
            // Endet die App vor dem Sichern, ist der alte Schlüssel noch da und das nächste Öffnen sagt dasselbe.
            do { try await saveNow() } catch { notice = "Sichern fehlgeschlagen: \(error.localizedDescription)"; return }
        }
        if lost.mayForgetOldKey { ZugangsTresor.removeOldKey() }
    }

    func observeHealth() {
        observer?.cancel()
        let includesCycle = data.settings.cycle.isOn
        observer = Task { [weak self, health] in
            for await _ in health.changes(includingCycle: includesCycle) { await self?.refresh() }
        }
    }

    /// Zeigt den Rechte-Dialog von iOS und lädt danach neu.
    func requestHealthAccess() async {
        do { try await health.requestAuthorization() } catch { notice = error.localizedDescription; return }
        toldAboutDenial = false
        await refresh()
        observeHealth()      // sofort beobachten statt erst beim nächsten Versuch
    }

    private func connectWatch() { PhoneLink.shared.onEvent = { [weak self] event in self?.receive(event) } }

    /// Lädt neu. Kommt währenddessen eine weitere Anfrage, läuft danach genau ein weiterer Durchgang.
    func refresh() async {
        guard !isRefreshing else { refreshAgain = true; return }
        isRefreshing = true; defer { isRefreshing = false }
        repeat { refreshAgain = false; await load() } while refreshAgain
    }

    private func load() async {
        var ticket = cache.ticket
        if userData.isDemo {
            needsHealthAccess = false
            if userData.needsSample(for: .today) {
                let day = DayKey.today
                let demo = await Task.detached(priority: .userInitiated) { DemoData.make() }.value
                guard accept(demo.input.records, for: ticket) else { return }
                userData.show(sample: UserCollections(demo: demo), for: day)
            }
            await recalculation.calculateNow()
        } else if data.settings.onboardingDone {
            let needsAccess = await health.needsAuthorization()
            guard cache.isCurrent(ticket) else { return }
            needsHealthAccess = needsAccess
            #if DEBUG
            if Pruefansicht.hasAskedForHealth { needsHealthAccess = false }
            #endif
            await handOverLocalValues()
            await handOverCycle(reports: false)
            guard cache.isCurrent(ticket) else { return }
            ticket = cache.ticket
            let cycleValues = await loadCycle()
            let cycleTicket = ticket
            do {
                #if DEBUG
                if Pruefansicht.failsLoading { throw HealthProblem.unavailable }
                #endif
                // Ohne Zugriff kommt ein leeres Ergebnis: Dann zählen nur die eigenen Einträge.
                let loaded = try await health.loadRecords(days: data.settings.historyDays, profile: data.profile)
                guard accept(loaded, for: ticket) else { return }
                takeCycle(cycleValues, for: cycleTicket)
                await recalculation.calculateNow()
            } catch {
                // Die eigenen Einträge sind trotzdem da. Ohne sie stünde „Heute noch nichts“, und man trüge alles doppelt ein.
                // Nicht nach der Phase fragen: Auch nach gescheitertem Löschen oder der Einrichtung sind die Berichte noch leer.
                if cache.loaded == nil {
                    var counted: [LocalValue]
                    repeat { counted = data.localValues; await recalculation.calculateNow() } while counted != data.localValues      // kam beim Rechnen etwas dazu?
                }
                guard cache.isCurrent(ticket) else { return }
                takeCycle(cycleValues, for: cycleTicket); finishLoading(.failed(error.localizedDescription))
                if cache.loaded == nil { SnapshotPublisher.clearSample() }
                return
            }
        }
        guard cache.isCurrent(ticket) else { return }
        lastRefresh = Date(); finishLoading(.ready)
        await Reminders.reschedule(settings: data.settings, today: today)
    }

    /// Übernimmt ein Ladeergebnis. Kam währenddessen ein Eintrag dazu, bleibt die Anzeige, wie sie ist, und es wird neu geladen.
    private func accept(_ loaded: [DayKey: DayRecord], for ticket: RecordCache.Ticket) -> Bool {
        switch cache.take(loaded, for: ticket) {
        case .taken: return true
        case .outdated: refreshAgain = true; return false
        case .foreign: return false
        }
    }

    /// Andere Herkunft der Daten: verwirft alle Werte und alles, was gerade noch lädt oder rechnet.
    private func forgetValues() {
        recalculation.discard()
        cache.reset(); demoDrinks = []; cycle.forget()
        records = [:]; output = EngineOutput()
    }

    /// Alles für eine Rechnung, als Kopie: Die Oberfläche läuft währenddessen weiter.
    private struct Calculation: Sendable {
        var input: EngineInput, output = EngineOutput()
        let manualWorkouts: [Workout], localValues: [LocalValue], efforts: [UUID: Double], isDemo: Bool, now: Date
        var isSlow = false

        func run() async -> Calculation {
            #if DEBUG
            if isSlow { try? await Task.sleep(for: .seconds(15)) }
            #endif
            var done = self, merged = input.records
            for workout in manualWorkouts {
                let day = DayKey(workout.start)
                merged[day, default: DayRecord(day: day)].workouts.append(workout)
            }
            for value in localValues { merged.add(value) }
            for (day, var record) in merged {
                for i in record.workouts.indices { if let effort = efforts[record.workouts[i].id] { record.workouts[i].effort = effort } }
                record.workouts.sort { $0.start < $1.start }
                merged[day] = record
            }
            done.input.records = merged
            done.output = Engine.run(done.input, now: now)
            return done
        }
    }

    private var calculation: Calculation {
        var records = cache.records
        #if DEBUG
        Pruefansicht.markBlood(&records)
        #endif
        let input = EngineInput(
            records: records, profile: data.profile, strength: data.sessions.filter { $0.end != nil },
            journal: data.journal, tags: data.tags, meals: data.meals, customExercises: data.customExercises, wakeAlarm: data.wakeAlarm)
        var next = Calculation(input: input, manualWorkouts: data.manualWorkouts, localValues: data.localValues, efforts: data.efforts, isDemo: userData.isDemo, now: clock)
        #if DEBUG
        next.isSlow = Pruefansicht.isSlow && phase == .ready
        #endif
        return next
    }

    private func show(_ done: Calculation) {
        records = done.input.records; output = done.output
        refreshCycle()
        // Ohne Messwerte behalten Widgets und Uhr den letzten vollständigen Stand.
        // Kam beim Rechnen etwas dazu, veröffentlicht erst die nächste Rechnung. `settledNow` gibt es beim ersten Laden noch nicht.
        guard let loaded = cache.loaded, recalculation.isUpToDate else { return }
        let snapshot = Snapshot(output: output, day: .today, record: records[.today], profile: done.input.profile, now: done.now, isDemo: done.isDemo)
        // Mit den Gewichten vom letzten Mal, sonst müsste man sie auf der Uhr jedes Mal neu eindrehen.
        let routines = data.routines.map { StrengthMath.filled($0, from: done.input.strength) }
        SnapshotPublisher.publish(snapshot, from: loaded, routines: routines, exercises: exercises,
                                  maxHeartRate: HeartZones.maxHeartRate(profile: done.input.profile, workouts: allWorkouts, on: done.now))
        Abgleich.shared.changed()
    }

    /// Wartet, bis geladen ist und alles Eingetragene in den Berichten steckt. Ohne diesen Beleg liest der Assistent keine Werte.
    func settled() async throws -> Settled { try await recalculation.settled() }
    /// Beleg ohne zu warten, `nil`, solange noch geladen oder gerechnet wird.
    var settledNow: Settled? { recalculation.settledNow }

    func recalculate() { recalculation.request() }

    /// Jedes Ende des Ladens geht hier durch, sonst wartete `settled()` für immer.
    private func finishLoading(_ result: Phase) { phase = result; recalculation.finishLoading() }

    /// Einziger Weg, eigene Daten zu ändern: ändern, sichern, neu rechnen. `isMarked` setzt nur `apply`: Eine Aktion hat die Herkunft ihrer Texte schon vermerkt.
    func update<Value>(_ path: WritableKeyPath<UserCollections, Value>, recompute: Bool = true, isMarked: Bool = false, _ change: (inout Value) -> Void) {
        let old = data.memories.lines
        userData.change(path, isMarked: isMarked, change)
        save()
        let new = data.memories.lines.filter { !old.contains($0) }
        if !new.isEmpty { Gespraeche.shared.know(new, self) }
        if recompute { recalculation.request(after: .milliseconds(250)) }      // schnelle Eingaben zusammenfassen
    }

    /// Räumt abgelaufene vertrauliche Gespräche weg, auch die eigenen, während die Beispieldaten zu sehen sind.
    func pruneTalks(at now: Date, answering: Set<UUID>) {
        var new = userData      // ohne Fund bleibt alles unberührt, sonst zeichnete sich jede Seite neu
        if new.prune(at: now, answering: answering) { userData = new; save() }
    }

    /// Selbst gelöscht: Auch alte Kopien der Datei verschwinden. `keys`: Namen der Sammlungen.
    func removeCopies(of keys: Set<String>) {
        guard !userData.isDemo else { return }
        Task { do { try await store.removeCopies(of: keys) } catch { notice = "Eine alte Kopie ließ sich nicht löschen: \(error.localizedDescription)" } }
    }

    /// Wie `update`, aber immer für die eigenen Daten, auch wenn ein Eintrag erst im Demo-Modus ankommt.
    func changeUserData(_ change: (inout UserData) -> Void) { change(&userData); save() }

    func save() {
        saveNumber += 1
        Abgleich.shared.changed()      // Pläne und Freigaben im Journal ändern sich, ohne dass neu gerechnet wird.
        KalenderZugang.shared.dataChanged()      // Hier kommt jede Änderung am Plan vorbei, auch vom Assistenten, von der eigenen KI und nach „Rückgängig“.
        let copy = userData, number = saveNumber
        Task {
            do { try await store.save(copy, number: number) } catch { notice = "Sichern fehlgeschlagen: \(error.localizedDescription)" }
        }
    }

    /// Wie `save`, kehrt aber erst zurück, wenn die Dateien geschrieben sind.
    func saveNow() async throws {
        saveNumber += 1
        try await store.save(userData, number: saveNumber)
    }

    // MARK: Aktionen

    var isFullyLoaded: Bool { isLoaded }

    /// Pläne für den Kalender. `nil`, solange die eigenen nicht zu sehen sind: Beispieldaten kommen nie in den echten Kalender,
    /// und ungelesene oder gerade gelöschte Pläne räumen ihn nicht aus. Ob beim Lesen etwas fehlte, steht in `OwnPlans`.
    var calendarPlans: OwnPlans? { isLoaded && !isErasing ? userData.ownPlans(planReading) : nil }

    /// Was ein Sprachmodell erfahren darf.
    func coachValues(_ settled: Settled) -> CoachValues {
        CoachValues(data, settled, records: records, output: output, completed: activePlan.map { completedUnits(in: $0) } ?? [], needsHealthAccess: needsHealthAccess)
    }

    // MARK: Eintragen

    func setEntry(_ tagID: String, on day: DayKey, value: Double?) {
        update(\.journal) { list in
            list.removeAll { $0.day == day && $0.tagID == tagID }
            if let value { list.append(JournalEntry(day: day, tagID: tagID, value: value)) }
        }
    }

    func addWater(_ ml: Double, at date: Date = Date()) async { await enter(LocalValue(kind: .water, amount: ml, date: date)); recalculate() }
    func addCaffeine(_ mg: Double, at date: Date = Date()) async { await enter(LocalValue(kind: .caffeine, amount: mg, date: date)); recalculate() }
    func addWeight(_ kg: Double, at date: Date = Date()) async { await enter(LocalValue(kind: .weight, amount: kg, date: date)); recalculate() }

    /// Schreibt nach Apple Health, im Demo-Modus nur ins Beispiel. Nimmt Health den Wert nicht an, bleibt er in der App.
    /// Kehrt zurück, sobald der Wert dort oder auf der Platte liegt. Neu gerechnet wird danach, darauf wartet hier niemand.
    /// Einen Hinweis gibt es nur, wenn etwas schiefging, nicht wenn nie nach Zugriff gefragt wurde.
    func enter(_ value: LocalValue) async {
        var isWritten = true, problem: Error?
        let ticket = cache.beginWrite()
        if userData.isDemo {
            if value.drink != nil { demoDrinks.append(value) }
        } else {
            do { try await write(value) }
            catch HealthProblem.notAsked { isWritten = false }
            catch { isWritten = false; problem = error }
        }
        guard !isWritten else { cache.endWrite(ticket) { $0.add(value) }; return }
        cache.endWrite(ticket, nil); userData.keep(value)
        do { try await saveNow() } catch { notice = "Sichern fehlgeschlagen: \(error.localizedDescription)"; return }
        if let problem { reportUnsynced("Der Eintrag", problem) }      // zuletzt, damit das offene Blatt ihn gleich abholt
    }

    private func write(_ value: LocalValue) async throws {
        if let drink = value.drink { try await health.save(drink, value.amount, at: value.date, id: value.id) }
        else { try await health.saveWeight(value.amount, at: value.date, id: value.id) }
    }

    /// Nimmt genau dieses Getränk zurück, wo immer es liegt. Ist es schon weg, passiert nichts. Rechnet nicht neu, das meldet der Aufrufer.
    func remove(_ value: LocalValue) async throws {
        guard let drink = value.drink else { return }
        #if DEBUG
        if Pruefansicht.isSlow { try? await Task.sleep(for: .seconds(6)) }
        #endif
        let ticket = cache.beginWrite(), entry = Sample(value.date, value.amount), day = DayKey(value.date)
        if userData.isDemo {
            let isThere = demoDrinks.contains { $0.id == value.id }
            demoDrinks.removeAll { $0.id == value.id }
            if isThere { cache.endWrite(ticket) { $0[day]?.remove(drink, entry) } } else { cache.endWrite(ticket, nil) }
        } else if data.localValues.contains(where: { $0.id == value.id }) {
            cache.endWrite(ticket, nil)
            update(\.localValues, recompute: false) { $0.removeAll { $0.id == value.id } }
        } else {
            let removed: Sample?
            do { removed = try await health.delete(drink, id: value.id) } catch { cache.endWrite(ticket, nil); throw error }
            if let removed { cache.endWrite(ticket) { $0[day]?.remove(drink, removed) } } else { cache.endWrite(ticket, nil) }
        }
    }

    /// Reicht Werte nach, die bisher nur in der App liegen. Was Apple Health nicht annimmt, bleibt hier.
    private func handOverLocalValues() async {
        for value in data.localValues {
            let ticket = cache.beginWrite()
            do { try await write(value) } catch { cache.endWrite(ticket, nil); continue }
            // Inzwischen in der App zurückgenommen: auch in Apple Health wieder entfernen.
            guard userData.own.localValues.contains(where: { $0.id == value.id }) else {
                cache.endWrite(ticket, nil)
                if let drink = value.drink { _ = try? await health.delete(drink, id: value.id) }
                continue
            }
            cache.endWrite(ticket) { $0.add(value) }
            userData.handedOver(value.id); save()
            guard cache.isCurrent(ticket) else { return }
        }
    }

    /// Nimmt den letzten Eintrag des Tages zurück, den diese App gemacht hat. Liefert die Menge oder `nil`, wenn es keinen gibt.
    @discardableResult
    func removeLast(_ drink: Drink, on day: DayKey) async -> Double? {
        let removed: Sample?
        let ticket = cache.beginWrite()
        if userData.isDemo {
            let index = demoDrinks.lastIndex { $0.drink == drink && DayKey($0.date) == day }
            removed = index.map { let entry = demoDrinks.remove(at: $0); return Sample(entry.date, entry.amount) }
        } else if let local = data.localValues.filter({ $0.drink == drink && DayKey($0.date) == day }).max(by: { $0.date < $1.date }) {
            cache.endWrite(ticket, nil)
            userData.change(\.localValues) { $0.removeAll { $0.id == local.id } }
            recalculate()
            do { try await saveNow() } catch { notice = "Sichern fehlgeschlagen: \(error.localizedDescription)" }
            return local.amount
        } else {
            do { removed = try await health.deleteLast(drink, from: day.start(), to: day.adding(1).start()) }
            catch { cache.endWrite(ticket, nil); notice = "Der Eintrag ließ sich nicht löschen: \(error.localizedDescription)"; return nil }
        }
        guard let removed else {
            cache.endWrite(ticket, nil)
            notice = "An diesem Tag gibt es keinen \(drink.title)-Eintrag aus Lichtstand. Einträge anderer Apps löschst du in Apple Health."
            return nil
        }
        cache.endWrite(ticket) { $0[day]?.remove(drink, removed) }
        recalculate()
        return removed.value
    }

    func reportUnsynced(_ what: String, _ error: Error) {
        if case HealthProblem.writeDenied = error {
            guard !toldAboutDenial else { return }
            toldAboutDenial = true
        }
        notice = "\(what) ist gespeichert, aber nur in Lichtstand. \(error.localizedDescription)"
    }

    func addMeal(_ meal: MealEntry) {
        update(\.meals) { $0.append(meal) }
        update(\.foods, recompute: false) { $0.use(meal.food) }
        guard !userData.isDemo else { return }
        Task { do { try await health.saveMeal(meal) } catch { reportUnsynced("Die Mahlzeit", error) } }
    }
    func deleteMeal(_ meal: MealEntry) {
        update(\.meals) { $0.removeAll { $0.id == meal.id } }
        guard !userData.isDemo else { return }
        Task { try? await health.deleteMeals([meal.id]) }
    }

    func addManualWorkout(_ workout: Workout) { update(\.manualWorkouts) { $0.append(workout) } }
    func deleteManualWorkout(_ id: UUID) { update(\.manualWorkouts) { $0.removeAll { $0.id == id } } }
    func setEffort(_ effort: Double, for workout: Workout) {
        if workout.isManual { update(\.manualWorkouts) { list in if let i = list.firstIndex(where: { $0.id == workout.id }) { list[i].effort = effort } } }
        else { update(\.efforts) { $0[workout.id] = effort } }
    }
    /// Beendetes Krafttraining sichern und als Training nach Apple Health schreiben.
    func finishSession(_ session: StrengthSession) async {
        var done = session; if done.end == nil { done.end = Date() }
        update(\.sessions) { list in list.removeAll { $0.id == done.id }; list.append(done) }
        guard !userData.isDemo else { return }
        do { try await health.saveStrengthSession(done, bodyWeightKg: records.values.sorted { $0.day > $1.day }.lazy.compactMap(\.weightKg).first) }
        catch { reportUnsynced("Das Training", error) }
        await refresh()
    }

    /// Sichert zuerst das eigene Profil, damit es nach den Beispieldaten schon da ist.
    func finishOnboarding(profile: UserProfile, demo: Bool, weather: Bool) async {
        update(\.profile, recompute: false) { $0 = profile }
        update(\.settings, recompute: false) { $0.onboardingDone = true; $0.demoMode = demo; $0.weatherEnabled = weather }
        recalculation.discard()      // bis zum Ende des ersten Ladens gibt es keinen Beleg
        if demo { phase = .loading }
        await refresh()
    }
    func setDemoMode(_ on: Bool) async {
        Gespraeche.shared.forgetAll(keepsPlan: false)      // Eine laufende Antwort gehört zu den anderen Daten.
        update(\.settings, recompute: false) { $0.demoMode = on }
        forgetValues(); phase = .loading
        if !on { await recoverActions() }
        await refresh()
        if !on { connectWatch() }      // liefert nach, was die Uhr im Demo-Modus geschickt hat
    }
    func eraseAll() async {
        isErasing = true; defer { isErasing = false }
        // Zuerst: Endet die App mitten im Löschen, fände der nächste Start keinen Plan und nähme die Trainings aus dem Kalender.
        KalenderZugang.shared.forget()
        let before = userData
        userData = UserData(); forgetValues(); needsHealthAccess = false; finishLoading(.ready)
        observeHealth()      // ohne die Zyklusdaten weiter beobachten
        saveNumber += 1
        do { try await store.erase(number: saveNumber); WeatherService.shared.stop() }
        catch {
            userData = before; save(); recalculation.discard()
            await refresh()
            notice = "Löschen fehlgeschlagen: \(error.localizedDescription)"
        }
    }
}
