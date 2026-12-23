import Foundation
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

    private(set) var data = UserCollections()
    private(set) var records: [DayKey: DayRecord] = [:]
    private(set) var output = EngineOutput()
    var selectedDay = DayKey.today

    @ObservationIgnored let health: HealthGateway
    @ObservationIgnored private let store: LocalStore
    @ObservationIgnored private var computeTask: Task<Void, Never>?
    @ObservationIgnored private var healthRecords: [DayKey: DayRecord] = [:]
    /// Stand auf der Festplatte. Im Demo-Modus wird `data` aus Beispieldaten gefüllt und nur `settings` gesichert.
    @ObservationIgnored private var disk = UserCollections()
    @ObservationIgnored private var demoLoadedFor: DayKey?
    @ObservationIgnored private var observer: Task<Void, Never>?
    @ObservationIgnored private var refreshAgain = false
    /// Verweigerte Schreibrechte einmal je App-Start melden, nicht bei jedem Glas Wasser.
    @ObservationIgnored private var toldAboutDenial = false
    /// Zählt Berechnungen, damit eine langsame ältere kein neueres Ergebnis überschreibt.
    @ObservationIgnored private var computeRun = 0
    /// Im Demo-Modus eingetragene Getränke; nur sie lassen sich dort zurücknehmen.
    @ObservationIgnored private var demoDrinks: [(drink: Drink, amount: Double, date: Date)] = []

    init(health: HealthGateway = HealthGateway(), store: LocalStore = LocalStore()) { self.health = health; self.store = store }

    // MARK: Lesen

    var today: DayReport? { output.days[.today] }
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

    func start() async {
        #if DEBUG
        if Pruefansicht.isFresh { try? await store.erase() }
        #endif
        do { disk = try await store.load(); data = disk }
        catch let problem as LocalStore.LoadProblem { disk = problem.collections; data = disk; notice = problem.localizedDescription }
        catch { notice = "Gespeicherte Einträge konnten nicht gelesen werden: \(error.localizedDescription)" }
        #if DEBUG
        if Pruefansicht.current != nil { data.settings.onboardingDone = true; data.settings.demoMode = true; disk.settings = data.settings }
        #endif
        connectWatch()
        await refresh()
        observeHealth()
    }

    private func observeHealth() {
        observer?.cancel()
        observer = Task { [weak self, health] in
            for await _ in health.changes() { await self?.refresh() }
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
        if data.settings.demoMode {
            needsHealthAccess = false
            if demoLoadedFor != .today { await loadDemo() }
            await compute()
        } else if data.settings.onboardingDone {
            needsHealthAccess = await health.needsAuthorization()
            await handOverLocalValues()
            do {
                // Ohne Zugriff kommt ein leeres Ergebnis: Dann zählen nur die eigenen Einträge.
                healthRecords = try await health.loadRecords(days: data.settings.historyDays, profile: data.profile)
                await compute()
            } catch { phase = .failed(error.localizedDescription); return }
        }
        lastRefresh = Date(); phase = .ready
        await Reminders.reschedule(settings: data.settings, today: today)
    }

    private func loadDemo() async {
        let demo = await Task.detached(priority: .userInitiated) { DemoData.make() }.value
        healthRecords = demo.input.records
        var sample = UserCollections()
        sample.settings = disk.settings; sample.profile = demo.input.profile; sample.tags = demo.input.tags
        sample.journal = demo.input.journal; sample.meals = demo.input.meals; sample.sessions = demo.input.strength
        sample.routines = demo.routines; sample.plans = [demo.plan]
        data = sample; demoLoadedFor = .today
    }

    private func compute() async {
        computeRun += 1
        let run = computeRun
        var merged = healthRecords
        for workout in data.manualWorkouts {
            let day = DayKey(workout.start)
            merged[day, default: DayRecord(day: day)].workouts.append(workout)
        }
        for value in data.localValues {
            let day = DayKey(value.date)
            if let drink = value.drink { merged[day, default: DayRecord(day: day)].add(drink, value.amount, at: value.date) }
            else { merged[day, default: DayRecord(day: day)].weightKg = value.amount }
        }
        for (day, var record) in merged {
            for i in record.workouts.indices { if let effort = data.efforts[record.workouts[i].id] { record.workouts[i].effort = effort } }
            record.workouts.sort { $0.start < $1.start }
            merged[day] = record
        }
        let input = EngineInput(
            records: merged, profile: data.profile, strength: data.sessions.filter { $0.end != nil },
            journal: data.journal, tags: data.tags, meals: data.meals, customExercises: data.customExercises)
        let now = data.settings.demoMode ? DemoData.clock() : Date()
        let result = await Task.detached(priority: .userInitiated) { Engine.run(input, now: now) }.value
        guard run == computeRun else { return }
        records = merged; output = result
        let snapshot = Snapshot(output: result, day: .today, record: merged[.today], profile: input.profile, now: now)
        SnapshotPublisher.publish(snapshot, routines: data.routines, exercises: exercises,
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
        change(&data[keyPath: path])
        if data.settings.demoMode { disk.settings = data.settings } else { disk = data }
        let copy = disk
        Task {
            do { try await store.save(copy) } catch { notice = "Speichern fehlgeschlagen: \(error.localizedDescription)" }
        }
        if recompute { scheduleCompute() }
    }

    // MARK: Eintragen

    func setEntry(_ tagID: String, on day: DayKey, value: Double?) {
        update(\.journal) { list in
            list.removeAll { $0.day == day && $0.tagID == tagID }
            if let value { list.append(JournalEntry(day: day, tagID: tagID, value: value)) }
        }
    }

    func addWater(_ ml: Double, at date: Date = Date()) async { await add(.water, ml, at: date) }
    func addCaffeine(_ mg: Double, at date: Date = Date()) async { await add(.caffeine, mg, at: date) }
    func addWeight(_ kg: Double, at date: Date = Date()) async {
        if await wroteToHealth({ try await $0.saveWeight(kg, at: date) }) { healthRecords[DayKey(date), default: DayRecord(day: DayKey(date))].weightKg = kg }
        else { keep(.weight, kg, at: date) }
        await compute()
    }

    private func add(_ drink: Drink, _ amount: Double, at date: Date) async {
        if data.settings.demoMode { demoDrinks.append((drink, amount, date)) }
        if await wroteToHealth({ try await $0.save(drink, amount, at: date) }) { healthRecords[DayKey(date), default: DayRecord(day: DayKey(date))].add(drink, amount, at: date) }
        else { keep(drink == .water ? .water : .caffeine, amount, at: date) }
        await compute()
    }

    private func keep(_ kind: LocalValue.Kind, _ amount: Double, at date: Date) {
        update(\.localValues, recompute: false) { $0.append(LocalValue(kind: kind, amount: amount, date: date)) }
    }

    /// Reicht Werte nach, die bisher nur in der App liegen. Was Apple Health nicht annimmt, bleibt hier.
    private func handOverLocalValues() async {
        for value in data.localValues {
            do {
                if let drink = value.drink { try await health.save(drink, value.amount, at: value.date) }
                else { try await health.saveWeight(value.amount, at: value.date) }
            } catch { continue }
            update(\.localValues, recompute: false) { $0.removeAll { $0.id == value.id } }
        }
    }

    /// Nimmt den letzten Eintrag des Tages zurück, den diese App gemacht hat. Liefert die Menge oder `nil`, wenn es keinen gibt.
    @discardableResult
    func removeLast(_ drink: Drink, on day: DayKey) async -> Double? {
        let removed: Sample?
        if data.settings.demoMode {
            let index = demoDrinks.lastIndex { $0.drink == drink && DayKey($0.date) == day }
            removed = index.map { let entry = demoDrinks.remove(at: $0); return Sample(entry.date, entry.amount) }
        } else if let local = data.localValues.filter({ $0.drink == drink && DayKey($0.date) == day }).max(by: { $0.date < $1.date }) {
            update(\.localValues, recompute: false) { $0.removeAll { $0.id == local.id } }
            await compute()
            return local.amount
        } else {
            do { removed = try await health.deleteLast(drink, from: day.start(), to: day.adding(1).start()) }
            catch { notice = "Der Eintrag ließ sich nicht löschen: \(error.localizedDescription)"; return nil }
        }
        guard let removed else { notice = "An diesem Tag gibt es keinen \(drink.title)-Eintrag aus Lichtstand. Einträge anderer Apps löschst du in Apple Health."; return nil }
        healthRecords[day]?.remove(drink, removed)
        await compute()
        return removed.value
    }

    /// Schreibt nach Apple Health; im Demo-Modus nicht. `false`: Der Wert muss in der App bleiben.
    /// Einen Hinweis gibt es nur, wenn etwas schiefging, nicht wenn nie nach Zugriff gefragt wurde.
    private func wroteToHealth(_ write: (HealthGateway) async throws -> Void) async -> Bool {
        guard !data.settings.demoMode else { return true }
        do { try await write(health); return true }
        catch HealthProblem.notAsked { return false }
        catch { reportUnsynced("Der Eintrag", error); return false }
    }

    private func reportUnsynced(_ what: String, _ error: Error) {
        if case HealthProblem.writeDenied = error {
            guard !toldAboutDenial else { return }
            toldAboutDenial = true
        }
        notice = "\(what) ist gespeichert, aber nur in Lichtstand. \(error.localizedDescription)"
    }

    func addMeal(_ meal: MealEntry) {
        update(\.meals) { $0.append(meal) }
        update(\.foods, recompute: false) { $0.removeAll { $0.id == meal.food.id }; $0.insert(meal.food, at: 0); $0 = Array($0.prefix(200)) }
        guard !data.settings.demoMode else { return }
        Task { do { try await health.saveMeal(meal) } catch { reportUnsynced("Die Mahlzeit", error) } }
    }
    func deleteMeal(_ meal: MealEntry) {
        update(\.meals) { $0.removeAll { $0.id == meal.id } }
        guard !data.settings.demoMode else { return }
        Task { try? await health.deleteMeal(meal.id) }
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
        guard !data.settings.demoMode else { return }
        do { try await health.saveStrengthSession(done, bodyWeightKg: records.values.sorted { $0.day > $1.day }.lazy.compactMap(\.weightKg).first) }
        catch { reportUnsynced("Das Training", error) }
        await refresh()
    }

    func finishOnboarding(profile: UserProfile, demo: Bool) async {
        if !demo { update(\.profile, recompute: false) { $0 = profile } }
        update(\.settings, recompute: false) { $0.onboardingDone = true; $0.demoMode = demo }
        await refresh()
    }
    func setDemoMode(_ on: Bool) async {
        update(\.settings, recompute: false) { $0.demoMode = on }
        if !on { data = disk }
        demoLoadedFor = nil; demoDrinks = []
        healthRecords = [:]; records = [:]; output = EngineOutput(); phase = .loading
        await refresh()
        if !on { connectWatch() }      // liefert nach, was die Uhr im Demo-Modus geschickt hat
    }
    func eraseAll() async {
        do { try await store.erase(); data = UserCollections(); disk = data; demoLoadedFor = nil; healthRecords = [:]; records = [:]; output = EngineOutput(); needsHealthAccess = false; phase = .ready }
        catch { notice = "Löschen fehlgeschlagen: \(error.localizedDescription)" }
    }
}
