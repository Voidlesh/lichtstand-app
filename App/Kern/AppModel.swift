import Foundation
import LichtstandAktionen
import LichtstandHealth
import LichtstandKit
import Observation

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
    var notice: String?

    /// Eigene Daten und Beispieldaten, streng getrennt. Gespeichert werden nur die eigenen.
    private(set) var userData = UserData()
    var data: UserCollections { userData.shown }
    private(set) var records: [DayKey: DayRecord] = [:]
    private(set) var output = EngineOutput()
    var selectedDay = DayKey.today
    let cycle = ZyklusStand()
    @ObservationIgnored private(set) lazy var actions = ActionRunner(host: self)

    @ObservationIgnored let health: HealthGateway
    @ObservationIgnored private let store: LocalStore
    @ObservationIgnored private var computeTask: Task<Void, Never>?
    /// Messwerte aus Apple Health oder, im Demo-Modus, aus dem Beispiel; ohne die eigenen Einträge.
    @ObservationIgnored var cache = RecordCache()
    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var isStarting = false
    /// Nummer der letzten Speicherung, damit eine ältere keine neuere überholt.
    @ObservationIgnored private var saveNumber = 0
    @ObservationIgnored private var observer: Task<Void, Never>?
    @ObservationIgnored private var refreshAgain = false
    /// Verweigerte Schreibrechte einmal je App-Start melden, nicht bei jedem Glas Wasser.
    @ObservationIgnored private var toldAboutDenial = false
    /// Zählt Berechnungen, damit eine langsame ältere kein neueres Ergebnis überschreibt.
    @ObservationIgnored private var computeRun = 0
    /// Im Demo-Modus eingetragene Getränke; nur sie lassen sich dort zurücknehmen.
    @ObservationIgnored private var demoDrinks: [LocalValue] = []
    /// Zuletzt gezeigte Seite, damit „Warum ist der Wert so?“ im Gespräch zur Seite passt.
    @ObservationIgnored var lastPage: ShownPage?

    init(health: HealthGateway = HealthGateway(), store: LocalStore = LocalStore()) { self.health = health; self.store = store }

    // MARK: Lesen

    var today: DayReport? { output.days[.today] }
    /// Uhrzeit, zu der die gezeigten Werte gehören. Die Beispieldaten reichen immer bis zum Abend.
    var clock: Date { userData.isDemo ? DemoData.clock() : Date() }
    var selected: DayReport? { output.days[selectedDay] }
    func report(_ day: DayKey) -> DayReport? { output.days[day] }
    func record(_ day: DayKey) -> DayRecord? { records[day] }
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
        guard !isLoaded else { await refresh(); return }
        isStarting = true; defer { isStarting = false }
        #if DEBUG
        if Pruefansicht.isFresh { saveNumber += 1; try? await store.erase(number: saveNumber) }
        #endif
        do { userData = UserData(own: try await store.load()); isLoaded = true }
        catch let problem as LocalStore.LoadProblem {
            // Gesperrte Dateien liest der nächste Start noch einmal.
            userData = UserData(own: problem.collections); isLoaded = problem.locked.isEmpty; notice = problem.localizedDescription
        }
        catch { notice = "Gespeicherte Einträge konnten nicht gelesen werden: \(error.localizedDescription)" }
        #if DEBUG
        if Pruefansicht.current != nil {
            userData.change(\.settings) { $0.onboardingDone = true; $0.demoMode = true; $0.weatherEnabled = Pruefansicht.hasWeather; $0.cycle.isOn = Pruefansicht.hasCycle }
            if Pruefansicht.hasWeather { WeatherService.shared.show(.init(temperature: 4, symbol: "cloud.fill", text: "Bedeckt", place: "Hamburg")) }
        }
        #endif
        forgetValues()
        connectWatch()
        await connectServer()
        await actions.recover()
        await refresh()
        observeHealth()
    }

    // MARK: Assistent

    /// Beispieldaten gehen nie an den Server.
    var isServerBlocked: Bool {
        #if DEBUG
        if NachgestellterServer.isOn { return false }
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
        let server = ServerZugang.shared
        ZugangsTresor.removeOldKey()
        await server.connect { [weak self] in self?.isServerBlocked ?? true }
        #if DEBUG
        // Die Einstellung eines früheren Tests bleibt auf dem Simulator liegen.
        if NachgestellterServer.isOn { userData.change(\.settings) { $0.coach = NachgestellterServer.isSignedIn ? .claude : .rules } }
        #endif
        guard userData.own.settings.coach == .claude, server.access == .none else { return }
        // Bis Fassung 1.0 fragte die App mit dem eigenen Schlüssel des Nutzers.
        changeUserData { $0.change(\.settings) { $0.coach = .rules } }
        notice = "Dein eigener API-Schlüssel wird nicht mehr benutzt, deshalb antwortet Lichtstand wieder ohne Sprachmodell. Ändern kannst du das in den Einstellungen unter „Assistent“."
    }

    /// Wartet, bis nach der letzten Eingabe fertig gerechnet ist.
    func settle() async {
        var seen: Task<Void, Never>?
        while let task = computeTask, task != seen { await task.value; seen = task }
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
            await compute()
        } else if data.settings.onboardingDone {
            let needsAccess = await health.needsAuthorization()
            guard cache.isCurrent(ticket) else { return }
            needsHealthAccess = needsAccess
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
                await compute()
            } catch {
                // Die eigenen Einträge sind trotzdem da. Ohne sie stünde „Heute noch nichts“, und man trüge alles doppelt ein.
                if phase == .loading {
                    var counted: [LocalValue]
                    repeat { counted = data.localValues; await compute() } while counted != data.localValues      // kam beim Rechnen etwas dazu?
                }
                guard cache.isCurrent(ticket) else { return }
                phase = .failed(error.localizedDescription); takeCycle(cycleValues, for: cycleTicket)
                if cache.loaded == nil { SnapshotPublisher.clearSample() }
                return
            }
        }
        guard cache.isCurrent(ticket) else { return }
        lastRefresh = Date(); phase = .ready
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
        computeTask?.cancel(); computeRun += 1
        cache.reset(); demoDrinks = []; cycle.forget()
        records = [:]; output = EngineOutput()
    }

    private func compute() async {
        computeRun += 1
        let run = computeRun
        var merged = cache.records
        #if DEBUG
        Pruefansicht.markBlood(&merged)
        #endif
        for workout in data.manualWorkouts {
            let day = DayKey(workout.start)
            merged[day, default: DayRecord(day: day)].workouts.append(workout)
        }
        for value in data.localValues { merged.add(value) }
        for (day, var record) in merged {
            for i in record.workouts.indices { if let effort = data.efforts[record.workouts[i].id] { record.workouts[i].effort = effort } }
            record.workouts.sort { $0.start < $1.start }
            merged[day] = record
        }
        let input = EngineInput(
            records: merged, profile: data.profile, strength: data.sessions.filter { $0.end != nil },
            journal: data.journal, tags: data.tags, meals: data.meals, customExercises: data.customExercises)
        let isDemo = userData.isDemo, now = clock
        let result = await Task.detached(priority: .userInitiated) { Engine.run(input, now: now) }.value
        guard run == computeRun else { return }
        records = merged; output = result
        refreshCycle()
        // Ohne Messwerte behalten Widgets und Uhr den letzten vollständigen Stand.
        guard let loaded = cache.loaded else { return }
        let snapshot = Snapshot(output: result, day: .today, record: merged[.today], profile: input.profile, now: now, isDemo: isDemo)
        // Mit den Gewichten vom letzten Mal, sonst müsste man sie auf der Uhr jedes Mal neu eindrehen.
        let routines = data.routines.map { StrengthMath.filled($0, from: input.strength) }
        SnapshotPublisher.publish(snapshot, from: loaded, routines: routines, exercises: exercises,
                                  maxHeartRate: HeartZones.maxHeartRate(profile: input.profile, workouts: allWorkouts, on: now))
    }

    /// Rechnet nach Eingaben neu, zusammengefasst nach kurzer Pause.
    private func scheduleCompute() {
        computeTask?.cancel()
        computeTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self else { return }
            await self.compute()
        }
    }

    /// Einziger Weg, eigene Daten zu ändern: ändern, sichern, neu rechnen.
    func update<Value>(_ path: WritableKeyPath<UserCollections, Value>, recompute: Bool = true, _ change: (inout Value) -> Void) {
        userData.change(path, change)
        save()
        if recompute { scheduleCompute() }
    }

    /// Wie `update`, aber immer für die eigenen Daten, auch wenn ein Eintrag erst im Demo-Modus ankommt.
    func changeUserData(_ change: (inout UserData) -> Void) { change(&userData); save() }

    func save() {
        saveNumber += 1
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

    /// Was ein Sprachmodell erfahren darf.
    var coachValues: CoachValues {
        CoachValues(data, records: records, output: output, completed: activePlan.map { completedUnits(in: $0) } ?? [], needsHealthAccess: needsHealthAccess)
    }

    // MARK: Eintragen

    func setEntry(_ tagID: String, on day: DayKey, value: Double?) {
        update(\.journal) { list in
            list.removeAll { $0.day == day && $0.tagID == tagID }
            if let value { list.append(JournalEntry(day: day, tagID: tagID, value: value)) }
        }
    }

    func addWater(_ ml: Double, at date: Date = Date()) async { await enter(LocalValue(kind: .water, amount: ml, date: date)) }
    func addCaffeine(_ mg: Double, at date: Date = Date()) async { await enter(LocalValue(kind: .caffeine, amount: mg, date: date)) }
    func addWeight(_ kg: Double, at date: Date = Date()) async { await enter(LocalValue(kind: .weight, amount: kg, date: date)) }

    /// Schreibt nach Apple Health, im Demo-Modus nur ins Beispiel. Nimmt Health den Wert nicht an, bleibt er in der App.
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
        if isWritten { cache.endWrite(ticket) { $0.add(value) } } else { cache.endWrite(ticket, nil); userData.keep(value); save() }
        await computeIfLoaded()
        if let problem { reportUnsynced("Der Eintrag", problem) }      // zuletzt, damit das offene Blatt ihn gleich abholt
    }

    /// Vor dem ersten Laden fehlen die Messwerte. Dann rechnet erst das Laden, sonst sähen Widgets kurz leere Werte.
    private func computeIfLoaded() async { if phase != .loading { await compute() } }

    private func write(_ value: LocalValue) async throws {
        if let drink = value.drink { try await health.save(drink, value.amount, at: value.date, id: value.id) }
        else { try await health.saveWeight(value.amount, at: value.date, id: value.id) }
    }

    /// Nimmt genau dieses Getränk zurück, wo immer es liegt. Ist es schon weg, passiert nichts.
    func remove(_ value: LocalValue) async throws {
        guard let drink = value.drink else { return }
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
        await computeIfLoaded()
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
            update(\.localValues, recompute: false) { $0.removeAll { $0.id == local.id } }
            await compute()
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
        await compute()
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
        if demo { phase = .loading }
        await refresh()
    }
    func setDemoMode(_ on: Bool) async {
        update(\.settings, recompute: false) { $0.demoMode = on }
        forgetValues(); phase = .loading
        if !on { await actions.recover() }
        await refresh()
        if !on { connectWatch() }      // liefert nach, was die Uhr im Demo-Modus geschickt hat
    }
    func eraseAll() async {
        let before = userData
        userData = UserData(); forgetValues(); needsHealthAccess = false; phase = .ready
        observeHealth()      // ohne die Zyklusdaten weiter beobachten
        saveNumber += 1
        do { try await store.erase(number: saveNumber); WeatherService.shared.stop() }
        catch {
            userData = before; save()
            await refresh()
            notice = "Löschen fehlgeschlagen: \(error.localizedDescription)"
        }
    }
}
