#if DEBUG
import LichtstandKit
import SwiftUI

/// Nur im Debug-Build: öffnet eine Ansicht direkt mit Beispieldaten, damit die CI jede Seite fotografieren kann.
/// Start: `-pruefansicht schlaf`
enum Pruefansicht: String, CaseIterable {
    case heute, tagebuch, training, koerper, start, eintrag, assistent, einstellungen
    case schlaf, erholung, belastung, stress, energie, vitalwerte, ernaehrung, einblicke, verlauf, trainingsdetail, essen, nachtragen
    case plaene, plan, vorlage, planBearbeiten, routinen, routineBearbeiten, uebungen, uebung, eigeneUebung, muskeln, marker, katalog, puls, altersverlauf
    case startEnde, gemischt, verwalten, menge, lebensmittel, ziele, mahlzeit, gericht, schaetzung, scheiben, barcode
    case wecker, weckerStellen
    case labor, laborwert, laborwechsel, blutalter, laborEintrag, laborlang, laborpunkt, laborgeburt
    case zyklus, zyklusEintrag, zyklusEinstellungen, zyklusFaelle, zyklusWillkommen, zyklusLadefehler, zyklusMehr, kanarie
    /// Sucht im Speicher der App nach Fotos.
    case fotospuren
    case aenderungen, aenderungenVoll, assistentAktion
    case coach, einrichtung
    case eigeneKI
    case gespraeche, gespraecheLeer, gespraecheVoll, gespraecheUnlesbar, gespraech, gespraechsprobe, gedaechtnis, gedaechtnisLeer, gedaechtnisAus, gedaechtnisVoll, persoenlichkeit, diagramme
    case textLeer, textLang, textOhneClaude, textAus
    case recherche
    case kalender, kalenderZustimmung, kalenderEcht
    case checkIns, checkInsLeer, gespraecheCheckIns
    /// Schätzseite ohne und mit auffälligen Werten in jeder geschützten Datenart, zum Vergleich der gesendeten Anfrage.
    case schaetzungOhneWerte, schaetzungMitWerten

    /// Nur im Simulator: Auf einem echten iPhone dürfen Tests weder Daten löschen noch den Demo-Modus einschalten.
    static let arguments: [String] = {
        #if targetEnvironment(simulator)
        return ProcessInfo.processInfo.arguments
        #else
        return []
        #endif
    }()

    /// Gedächtnis ausgeschaltet.
    static let hasNoMemory = [.gedaechtnisAus, .textAus].contains(current)

    static let current: Pruefansicht? = {
        let args = arguments
        guard let i = args.firstIndex(of: "-pruefansicht"), args.indices.contains(i + 1) else { return nil }
        return Pruefansicht(rawValue: args[i + 1])
    }()

    /// `-frisch`: eigene Daten vor dem Start löschen, wie nach einer Neuinstallation.
    static let isFresh = arguments.contains("-frisch")

    /// `-wetter`: Wetter eingeschaltet, mit festen Werten.
    static let hasWeather = arguments.contains("-wetter")

    /// `-ladefehler`: Apple Health liefert nichts, sondern meldet einen Fehler.
    static let failsLoading = arguments.contains("-ladefehler")

    /// `-zugriffgefragt`: Der Dialog von Apple Health gilt als beantwortet.
    static let hasAskedForHealth = arguments.contains("-zugriffgefragt")

    /// `-rollzaehler`: zählt mit, wie oft das Gespräch neu entscheidet, wohin es rollt.
    static let countsScrolling = arguments.contains("-rollzaehler")

    /// `-umbruch`: meldet Seiten, auf denen Texte mit „…“ enden könnten.
    static let watchesText = arguments.contains("-umbruch")

    /// `-silbentrennung`: lässt den Schutz dagegen weg, als Gegenprobe.
    static let keepsHyphens = arguments.contains("-silbentrennung")

    /// `-uhr <Minuten>`: stellt die Uhr der Gespräche vor, damit vertrauliche ablaufen.
    static let clockShift: TimeInterval = {
        guard let i = arguments.firstIndex(of: "-uhr"), arguments.indices.contains(i + 1) else { return 0 }
        return (Double(arguments[i + 1]) ?? 0) * 60
    }()

    /// `-eigene`: eigene Daten statt der Beispiele, damit ein zweiter Start sie wiederfindet.
    static let usesOwnData = arguments.contains("-eigene")

    /// `-ohne-modell`: Apples Sprachmodell gilt als nicht verfügbar, auch wenn der Simulator es hat.
    static let lacksModel = arguments.contains("-ohne-modell")

    /// `-angehalten`: Nach dem ersten Laden wartet jedes Rechnen auf `Halt.rechnen`, jedes Zurücknehmen auf `Halt.zuruecknehmen`.
    static let isHeld = arguments.contains("-angehalten")

    /// `-vortag`: Die App läuft seit gestern, als hätte iOS sie am Vorabend im Hintergrund gestartet.
    static let startsYesterday = arguments.contains("-vortag")

    /// `-weckerprobe <zustand>`: ersetzt die Wecker des Systems, siehe `WeckerProbe`.
    static let alarmProbe: String? = {
        guard let i = arguments.firstIndex(of: "-weckerprobe"), arguments.indices.contains(i + 1) else { return nil }
        return arguments[i + 1]
    }()
    /// Die Plandatei ist beim Start beschädigt.
    static let breaksPlans = arguments.contains("-plaene-defekt")
    /// `-kalender <fall>`: was im nachgestellten Kalender steht, siehe `NachgestellterKalender`.
    static let calendarSample: String? = {
        guard let i = arguments.firstIndex(of: "-kalender"), arguments.indices.contains(i + 1) else { return nil }
        return arguments[i + 1]
    }()
    /// `-zyklus` oder eine Zyklus-Ansicht: Zykluskalender eingeschaltet.
    static let hasCycle = arguments.contains("-zyklus") || current.map { [.zyklus, .zyklusEintrag, .zyklusEinstellungen, .zyklusFaelle, .zyklusLadefehler].contains($0) } == true

    /// Für die Kanarienprobe: Die Uhr der Beispieldaten läuft ab 19 Uhr mit. Steht sie nicht, unterscheiden sich zwei Texte schon durch die Uhrzeit.
    @MainActor static var fixedClock: Date?

    /// Für die Kanarienprobe: Blutdruck und Blutzucker aller Beispieltage auffällig (`true`) oder nicht gemessen (`false`).
    @MainActor static var blood: Bool?

    @MainActor static func markBlood(_ records: inout [DayKey: DayRecord]) {
        guard let isMarked = blood else { return }
        for day in records.keys { records[day]?.markBlood(isMarked) }
    }

    var section: AppRouter.Section? {
        switch self { case .heute: .heute; case .tagebuch: .tagebuch; case .training: .training; case .koerper: .koerper; default: nil }
    }

    @MainActor @ViewBuilder func view(_ model: AppModel) -> some View {
        switch self {
        case .start: StartView()
        case .startEnde: StartView(step: .finish)
        case .eintrag: SchnellEintragSheet()
        case .assistent: AssistentView()
        case .gespraech: GespraechBeispiel()
        case .gespraechsprobe: Gespraechsprobe()
        case .recherche: RechercheBeispiel()
        case .assistentAktion: AssistentView().task(id: model.phase == .ready) { if model.phase == .ready { await Gespraeche.shared.current.showEntryWithNote(model) } }
        case .einstellungen: EinstellungenView()
        case .zyklusEintrag: ZyklusEintragBlatt(day: .today)
        case .essen: EssenEintragenView(slot: .lunch, day: .today)
        case .nachtragen: TrainingEintragenView()
        case .planBearbeiten: if let plan = model.data.plans.first { PlanEditor(plan: plan) }
        case .routineBearbeiten: if let routine = model.data.routines.first { RoutineEditor(routine: routine) }
        case .uebungen: UebungsAuswahl(title: "Übungen", allowsMany: true) { _ in }
        case .verwalten: TagebuchVerwaltenView()
        case .menge: if let tag = model.data.tags.first(where: { $0.id == "alcohol" }) { TagebuchMengeSheet(tag: tag, day: .today) }
        case .lebensmittel: EssenEigenesView(name: "Linsensuppe") { _ in }
        case .ziele: ErnaehrungZieleSheet()
        case .mahlzeit: if let meal = model.data.meals.last { ErnaehrungMengeAendern(meal: meal) }
        case .gericht: if let recipe = model.data.recipes.first { EssenGerichtView(recipe: recipe) { _ in } }
        case .schaetzung: EssenSchaetzungView(slot: .lunch, day: .today) { _ in }
        case .scheiben: ScheibenRechner(weight: 92.5)
        case .barcode: EssenBarcodeView { _ in }
        case .einrichtung: ClaudeEinrichtung()
        case .schaetzungOhneWerte: KanarienSchaetzung(isMarked: false)
        case .schaetzungMitWerten: KanarienSchaetzung(isMarked: true)
        case .weckerStellen: WeckerStellenSheet()
        case .laborEintrag: LaborEintragView()
        case .kanarie: KanarienView()
        case .fotospuren: FotospurenView()
        case .kalenderZustimmung: KalenderZustimmung {}
        case .kalenderEcht: KalenderEchtprobe()
        default: NavigationStack(path: .constant([self])) { Color.clear.navigationDestination(for: Pruefansicht.self) { $0.detail(model) } }.environment(TrainingAblauf())
        }
    }

    @MainActor @ViewBuilder private func detail(_ model: AppModel) -> some View {
        switch self {
        case .schlaf: SchlafView()
        case .erholung: ErholungView()
        case .belastung: BelastungView()
        case .stress: StressView()
        case .energie: EnergieView()
        case .vitalwerte: VitalwerteView()
        case .ernaehrung: ErnaehrungView()
        case .einblicke: EinblickeView()
        case .verlauf: VerlaufView(metric: .hrv)
        case .trainingsdetail:
            if let workout = model.allWorkouts.first(where: { !$0.heartRate.isEmpty }) { TrainingDetailView(workout: workout) } else { Text("kein Training mit Puls") }
        case .plaene: PlaeneView()
        case .plan: if let plan = model.data.plans.first { PlanDetailView(planID: plan.id) }
        case .vorlage: if let plan = StarterPlans.all(start: .today).first { PlanVorlageView(template: plan) }
        case .routinen: RoutinenView()
        case .uebung: if let id = model.data.routines.first?.blocks.first?.exerciseID { UebungDetailView(exerciseID: id) }
        case .eigeneUebung: EigeneUebungView { _ in }
        case .katalog: UebungenView()
        case .puls: PulsView()
        case .altersverlauf: if let report = model.output.bioAge { AltersVerlaufView(report: report) }
        case .wecker: WeckerView()
        case .zyklus: ZyklusView()
        case .zyklusEinstellungen, .zyklusWillkommen: ZyklusEinstellungenView()
        case .zyklusLadefehler: ZyklusView().task { model.cycle.show(problem: "Die Zyklusdaten aus Apple Health ließen sich nicht lesen.") }
        case .zyklusFaelle: ZyklusFaelle()
        case .zyklusMehr: ZyklusFaelle.Weitere()
        case .muskeln: if let report = model.output.strength { TrainingMuskelnView(report: report) }
        case .gemischt: BiomarkerGruppeView(group: .sleep, markers: Self.mixed(model.output.bioAge?.markers ?? []))
        case .marker: if let marker = model.output.bioAge?.markers.first(where: \.isMeasured) { MarkerDetailView(marker: marker) }
        case .labor: LaborwerteView()
        case .laborwert: LaborWertView("ldl")
        case .laborwechsel: LaborWertView("ferritin")
        case .blutalter: BlutalterView()
        case .coach: CoachEinstellungenView()
        case .eigeneKI: EigeneKIView()
        case .aenderungen: AenderungenView()
        case .gespraeche: GespraecheBeispiel()
        case .gespraecheLeer: GespraecheView { _ in }
        case .gespraecheVoll: GespraecheBeispiel(isNearlyFull: true)
        case .checkIns, .checkInsLeer: CheckInsView()
        case .gespraecheCheckIns: GespraecheBeispiel(hasRuns: true)
        case .gespraecheUnlesbar: GespraecheBeispiel(hasUnreadable: true)
        case .gedaechtnisAus: GedaechtnisBeispiel()
        case .gedaechtnisVoll: GedaechtnisBeispiel(isFull: true)
        case .diagramme: DiagrammBeispiele()
        case .textLeer, .textOhneClaude, .textAus: GedaechtnisImport()
        case .textLang: GedaechtnisImport(text: String(repeating: "Du läufst gern am See entlang.\n", count: 260))
        case .gedaechtnis: GedaechtnisBeispiel()
        case .gedaechtnisLeer: GedaechtnisView()
        case .persoenlichkeit: PersoenlichkeitView()
        case .aenderungenVoll: AenderungenBeispiel()
        case .laborlang: LaborWertView("crp")
        case .laborpunkt: LaborWertView("ferritin", preselects: true)
        case .kalender: KalenderView()
        case .laborgeburt: BlutalterView().task { model.update(\.profile) { $0.birthDate = nil } }
        default: EmptyView()
        }
    }

    /// Ein Bereich mit allen vier Ringfarben. In den Beispieldaten kommt er nicht vor.
    private static func mixed(_ markers: [BioAgeReport.Marker]) -> [BioAgeReport.Marker] {
        zip(markers, [-0.8, -0.4, 0.6, 0, 0]).enumerated().map { index, pair in
            var marker = pair.0; marker.years = pair.1; marker.isMeasured = index < 4; return marker
        }
    }
}
#endif
