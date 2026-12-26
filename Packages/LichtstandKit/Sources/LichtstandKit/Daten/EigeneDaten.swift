import Foundation

/// Alles, was der Nutzer selbst einträgt. Liegt als eine JSON-Datei je Sammlung in der App Group.
/// Eine neue Sammlung braucht einen Eintrag in `files`; ein Test meldet, wenn er fehlt.
public struct UserCollections: Sendable {
    public var profile = UserProfile()
    public var settings = AppSettings()
    public var tags = DefaultTags.all
    public var journal: [JournalEntry] = []
    public var meals: [MealEntry] = []
    public var foods: [Food] = []                 // eigene und zuletzt benutzte
    public var recipes: [Recipe] = []             // eigene Gerichte
    public var routines = StarterRoutines.all
    public var customExercises: [Exercise] = []
    public var sessions: [StrengthSession] = []
    public var plans: [TrainingPlan] = []
    public var manualWorkouts: [Workout] = []     // nachgetragen, z. B. Training ohne Uhr
    public var efforts: [UUID: Double] = [:]      // Anstrengung zu Trainings aus Apple Health
    public var localValues: [LocalValue] = []     // noch nicht in Apple Health, weil der Zugriff fehlt
    public var wakeAlarm = WakeAlarm()
    public var labResults: [LabResult] = []       // Laborwerte mit Datum und Bereich aus dem Befund
    public var labMarkers: [LabMarker] = []       // nur selbst angelegte Werte
    public var cycle: [CycleEntry] = []           // noch nicht in Apple Health
    public var memories = MemoryBook()            // was der Assistent sich merkt
    public var conversations = ConversationList() // Gespräche mit dem Assistenten
    public var confidential = ConversationList()  // vertrauliche, sie laufen ab und werden nie exportiert
    public var changes: [ChangeRecord] = []       // was der Assistent oder eine KI geändert hat
    public var checkIns: [CheckIn] = []           // Aufgaben zu festen Zeiten
    public init() {}
}

public extension UserCollections {
    /// Der Teil, den Aktionen ändern dürfen.
    var editable: EditableData {
        get { EditableData(journal: journal, meals: meals, workouts: manualWorkouts, routines: routines, plans: plans, values: localValues, memories: memories, checkIns: checkIns) }
        set {
            journal = newValue.journal; meals = newValue.meals; manualWorkouts = newValue.workouts
            routines = newValue.routines; plans = newValue.plans; localValues = newValue.values; memories = newValue.memories; checkIns = newValue.checkIns
        }
    }
}

public extension UserCollections {
    /// Jeder Text einer verbundenen KI, der noch irgendwo steht.
    var foreignTexts: Set<String> { editable.foreignTexts.union(sessions.flatMap(\.foreignTexts)).union(foods.flatMap(\.foreignTexts)) }
}

public extension UserCollections {
    /// Alle Gespräche zusammen.
    var talks: ConversationBook {
        get { ConversationBook(kept: conversations, confidential: confidential) }
        set { conversations = newValue.kept; confidential = newValue.confidential }
    }

    /// Was in der normalen Datei steht. Die Oberfläche kennt nur `changes`, getrennt wird erst beim Sichern.
    internal var lastingChanges: [ChangeRecord] {
        get { changes.filter { !$0.staysInTalk } }
        set { let new = Set(newValue.map(\.id)); changes = changes.filter { $0.staysInTalk && !new.contains($0.id) } + newValue }
    }
    /// Körbe vertraulicher Gespräche. Steht dieselbe Änderung auch in der normalen Datei, hat die Person inzwischen zugestimmt: Dann gilt die.
    internal var confidentialBaskets: [ChangeRecord] {
        get { changes.filter(\.staysInTalk) }
        set { let old = lastingChanges, known = Set(old.map(\.id)); changes = newValue.filter { $0.staysInTalk && !known.contains($0.id) } + old }
    }

    /// Ändert etwas und nimmt die Körbe der Gespräche mit, die dabei wegfallen, egal auf welchem Weg.
    /// `isMarked`: Die Änderung kommt von einer Aktion, `ActionEngine` hat die Herkunft schon vermerkt.
    internal mutating func change<Value>(_ path: WritableKeyPath<UserCollections, Value>, isMarked: Bool = false, _ change: (inout Value) -> Void) {
        let foreign = isMarked ? [] : foreignTexts, earlier = foreign.isEmpty ? nil : self
        defer { if let earlier { keepOrigin(of: Set(foreign.compactMap(TextKey.init)), since: earlier) } }
        // Endet ein vertrauliches Gespräch, während sein Korb noch entsteht, bliebe der sonst bis zum nächsten Start liegen.
        defer { dropOrphans() }
        guard changes.contains(where: \.isBasket) else { change(&self[keyPath: path]); return }
        let stamps = [conversations.stamp, confidential.stamp], before = talkIDs
        change(&self[keyPath: path])
        guard [conversations.stamp, confidential.stamp] != stamps else { return }
        let gone = before.subtracting(talkIDs)
        if !gone.isEmpty { changes.removeAll { $0.isBasket && $0.chat.map(gone.contains) == true } }
    }
    /// Übernimmt die App oder die Uhr einen Text einer verbundenen KI in einen anderen Eintrag, geht seine Herkunft mit. Jede Änderung kommt
    /// hier vorbei, deshalb gibt es keine Kopie ohne sie.
    private mutating func keepOrigin(of foreign: Set<TextKey>, since before: UserCollections) {
        keepOrigin(\.meals, of: foreign, since: before); keepOrigin(\.foods, of: foreign, since: before)
        keepOrigin(\.manualWorkouts, of: foreign, since: before); keepOrigin(\.sessions, of: foreign, since: before)
        keepOrigin(\.routines, of: foreign, since: before); keepOrigin(\.plans, of: foreign, since: before)
    }
    private mutating func keepOrigin<Item: TextOrigin & Identifiable & Equatable>(_ path: WritableKeyPath<UserCollections, [Item]>, of foreign: Set<TextKey>, since before: UserCollections) {
        guard self[keyPath: path] != before[keyPath: path] else { return }
        let old = Dictionary(before[keyPath: path].map { ($0.id, $0) }) { first, _ in first }
        self[keyPath: path] = self[keyPath: path].map { item in
            guard item != old[item.id] else { return item }
            var copy = item
            copy.mark(since: old[item.id]) { TextKey($0).map(foreign.contains) == true }
            return copy
        }
    }
    /// Körbe vertraulicher Gespräche, die es nicht mehr gibt.
    private mutating func dropOrphans() {
        guard changes.contains(where: \.staysInTalk) else { return }
        let left = Set(confidential.all.map(\.id))
        func isOrphan(_ record: ChangeRecord) -> Bool { record.staysInTalk && !(record.chat.map(left.contains) ?? false) }
        if changes.contains(where: isOrphan) { changes.removeAll(where: isOrphan) }
    }
    private var talkIDs: Set<UUID> { Set((conversations.all + confidential.all).map(\.id)) }

    /// Gemerktes, das gerade hinausdarf.
    var sharedMemories: [Memory] { settings.usesMemory ? memories.shareable : [] }

    /// Nach dem Lesen aller Dateien. War das Gedächtnis beschädigt, kennen alte Gespräche und Änderungen noch Nummern daraus. „Vergiss m2“ träfe sonst
    /// eine andere Zeile.
    mutating func settle() {
        confidential.dropUnreadable()
        dropOrphans()
        let known = (conversations.all + confidential.all).flatMap { $0.chat?.memories ?? [] }.map(\.number)
            + changes.flatMap(\.edits).compactMap { if case .memory(let before, let after) = $0 { (after ?? before)?.number } else { nil } }
        memories.reserve(upTo: known.max() ?? 0)
    }
}

/// Getränk oder Gewicht, das nur in der App liegt. Sobald Apple Health es annimmt, zieht es dorthin um.
public struct LocalValue: Codable, Sendable, Identifiable, Hashable {
    public enum Kind: String, Codable, Sendable { case water, caffeine, weight }
    public var id: UUID, kind: Kind, amount: Double, date: Date
    public init(id: UUID = UUID(), kind: Kind, amount: Double, date: Date) { self.id = id; self.kind = kind; self.amount = amount; self.date = date }

    public var drink: Drink? { switch kind { case .water: .water; case .caffeine: .caffeine; case .weight: nil } }
}

public extension [DayKey: DayRecord] {
    /// Rechnet einen Eintrag in die Messwerte seines Tages ein.
    mutating func add(_ value: LocalValue) {
        let day = DayKey(value.date)
        if let drink = value.drink { self[day, default: DayRecord(day: day)].add(drink, value.amount, at: value.date) }
        else { self[day, default: DayRecord(day: day)].weightKg = value.amount }
    }
}

public extension UserCollections {
    /// Die Einträge des Beispiels, dazu ein eigenes Gericht.
    init(demo: (input: EngineInput, routines: [Routine], plan: TrainingPlan)) {
        self.init()
        profile = demo.input.profile; tags = demo.input.tags; journal = demo.input.journal
        meals = demo.input.meals; sessions = demo.input.strength
        routines = demo.routines; plans = [demo.plan]
        let amounts = [("reis-gekocht", 600.0), ("haehnchenbrust", 400), ("brokkoli", 400), ("olivenoel", 20)]
        let ingredients = amounts.compactMap { name, grams in
            BasicFoods.all.first { $0.id == "basic-" + name }.map { Recipe.Ingredient(food: $0, grams: grams) }
        }
        recipes = [Recipe(name: "Reispfanne", portions: 3, ingredients: ingredients)]
        wakeAlarm.weekdays = Array(1...7); wakeAlarm = wakeAlarm.armed(at: Date())
        (labResults, labMarkers) = DemoData.labResults(today: demo.input.records.keys.max() ?? .today)
        if let last = demo.input.records.keys.max() { cycle = DemoCycle.entries(today: last) }
    }
}

public extension [Food] {
    /// Setzt ein gegessenes Lebensmittel an den Anfang. Fremde fallen nach `limit` weg, selbst angelegte bleiben immer.
    mutating func use(_ food: Food, limit: Int = 200) {
        removeAll { $0.id == food.id }
        insert(food, at: 0)
        self = enumerated().filter { $0.offset < limit || $0.element.origin == .own }.map(\.element)
    }
}

public struct AppSettings: Codable, Sendable, Equatable {
    public var onboardingDone = false
    public var demoMode = false
    public var historyDays = 365
    public var notifyMorning = false
    public var notifyBedtime = false
    /// Mitteilung, wenn die eigene KI etwas geändert hat oder ändern möchte.
    public var notifyOwnAI = false
    public var weatherEnabled = false
    public var coach: CoachProvider = .rules
    /// „Gründlich“ statt „Standard“ im Gespräch mit Claude.
    public var thoroughModel = false
    /// Ob der Assistent sich etwas merkt und Gemerktes benutzt.
    public var usesMemory = true
    /// Gilt ab dem nächsten Gespräch.
    public var persona: Persona = .calm
    /// „So sollst du mit mir reden“, höchstens `Persona.longestWish` Zeichen.
    public var toneWish = ""
    /// So lange bleibt ein vertrauliches Gespräch ohne Nutzung, und ob es Gemerktes kennt.
    public var confidentialLifetime: Conversation.Lifetime = .hour
    public var confidentialUsesMemory = false
    public var cycle = CycleSettings()
    /// „Karten vom Assistenten“ auf Übersicht und Fitness. Aus, bis die Person es einschaltet, denn dann fragt die App von selbst.
    public var assistantCards = false

    public enum CoachProvider: String, Codable, Sendable, CaseIterable { case rules, onDevice, claude }

    public init() {}
    // Fehlende Schlüssel dürfen ältere Dateien nicht unlesbar machen.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self); let d = AppSettings()
        onboardingDone = try c.decodeIfPresent(Bool.self, forKey: .onboardingDone) ?? d.onboardingDone
        demoMode = try c.decodeIfPresent(Bool.self, forKey: .demoMode) ?? d.demoMode
        historyDays = try c.decodeIfPresent(Int.self, forKey: .historyDays) ?? d.historyDays
        notifyMorning = try c.decodeIfPresent(Bool.self, forKey: .notifyMorning) ?? d.notifyMorning
        notifyBedtime = try c.decodeIfPresent(Bool.self, forKey: .notifyBedtime) ?? d.notifyBedtime
        notifyOwnAI = try c.decodeIfPresent(Bool.self, forKey: .notifyOwnAI) ?? d.notifyOwnAI
        weatherEnabled = try c.decodeIfPresent(Bool.self, forKey: .weatherEnabled) ?? d.weatherEnabled
        coach = (try? c.decodeIfPresent(CoachProvider.self, forKey: .coach)) ?? d.coach
        thoroughModel = try c.decodeIfPresent(Bool.self, forKey: .thoroughModel) ?? Self.wasThorough(decoder, coach)
        usesMemory = try c.decodeIfPresent(Bool.self, forKey: .usesMemory) ?? d.usesMemory
        persona = (try? c.decodeIfPresent(Persona.self, forKey: .persona)) ?? d.persona
        toneWish = try c.decodeIfPresent(String.self, forKey: .toneWish) ?? d.toneWish
        confidentialLifetime = (try? c.decodeIfPresent(Conversation.Lifetime.self, forKey: .confidentialLifetime)) ?? d.confidentialLifetime
        confidentialUsesMemory = try c.decodeIfPresent(Bool.self, forKey: .confidentialUsesMemory) ?? d.confidentialUsesMemory
        cycle = try c.decodeIfPresent(CycleSettings.self, forKey: .cycle) ?? d.cycle
        assistantCards = try c.decodeIfPresent(Bool.self, forKey: .assistantCards) ?? d.assistantCards
    }

    /// Fassung 1.0 merkte sich den Namen des Modells. Opus war dort voreingestellt, deshalb zählt es nur, wenn Claude auch gewählt war.
    private static func wasThorough(_ decoder: Decoder, _ coach: CoachProvider) -> Bool {
        enum OldKey: String, CodingKey { case claudeModel }
        let name = try? decoder.container(keyedBy: OldKey.self).decodeIfPresent(String.self, forKey: .claudeModel)
        return coach == .claude && name?.contains("opus") == true
    }
}

/// Hält eigene Daten und Beispieldaten getrennt. Gespeichert und exportiert wird nur `own`; im Demo-Modus landen
/// Änderungen im Beispiel. Einzige Ausnahme sind die Einstellungen, sie gelten in beiden Fällen.
public struct UserData: Sendable {
    public private(set) var own: UserCollections
    /// Nur im Demo-Modus vorhanden, danach vergessen.
    private var sample: UserCollections?
    private var sampleDay: DayKey?

    public init(own: UserCollections = UserCollections()) { self.own = own; align() }

    public var isDemo: Bool { own.settings.demoMode }
    /// Was die Oberfläche zeigt.
    public var shown: UserCollections { sample ?? own }

    /// `isMarked`: siehe `UserCollections.change`.
    public mutating func change<Value>(_ path: WritableKeyPath<UserCollections, Value>, isMarked: Bool = false, _ change: (inout Value) -> Void) {
        if sample != nil {
            sample!.change(path, isMarked: isMarked, change)
            own.settings = sample!.settings
        } else {
            own.change(path, isMarked: isMarked, change)
        }
        align()
    }

    /// Echter Eintrag, den Apple Health nicht annahm. Bleibt auch dann erhalten, wenn inzwischen der Demo-Modus begann.
    public mutating func keep(_ value: LocalValue) { if !own.localValues.contains(where: { $0.id == value.id }) { own.localValues.append(value) } }
    /// Einziger Weg, den echten Wecker auch im Demo-Modus nachzuziehen.
    public mutating func adopt(_ alarm: WakeAlarm) { own.wakeAlarm = alarm }
    /// Entfernt abgelaufene vertrauliche Gespräche, auch die eigenen, während die Beispieldaten zu sehen sind. `answering`: Dort läuft noch eine Antwort, das zählt
    /// als Nutzung. Liefert, ob sich etwas geändert hat.
    @discardableResult
    public mutating func prune(at now: Date, answering: Set<UUID> = []) -> Bool {
        func cleared(_ old: ConversationBook) -> ConversationBook? {
            guard old.confidential.all.contains(where: { $0.isExpired(at: now) }) else { return nil }
            var talks = old
            for id in answering { talks.change(id) { $0.touch(now) } }
            talks.prune(at: now)
            return talks
        }
        var isGone = false
        if let talks = cleared(own.talks) { own.change(\.talks) { $0 = talks }; isGone = true }
        if let old = sample?.talks, let talks = cleared(old) { sample?.change(\.talks) { $0 = talks }; isGone = true }
        return isGone
    }
    /// Der Wert steht jetzt in Apple Health.
    public mutating func handedOver(_ id: UUID) { own.localValues.removeAll { $0.id == id } }
    /// Nur, wenn sich der Eintrag inzwischen nicht geändert hat.
    public mutating func handedOver(_ entry: CycleEntry) { own.cycle.removeAll { $0 == entry } }

    /// Ob der Demo-Modus für diesen Tag noch Beispieldaten braucht.
    public func needsSample(for day: DayKey) -> Bool { isDemo && sampleDay != day }

    public mutating func show(sample new: UserCollections, for day: DayKey) {
        guard isDemo else { return }
        sample = new; sampleDay = day
        align()
    }

    private mutating func align() {
        guard isDemo else { sample = nil; sampleDay = nil; return }
        var current = sample ?? UserCollections()
        current.settings = own.settings
        sample = current
    }
}
