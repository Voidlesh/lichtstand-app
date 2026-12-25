import Foundation

/// Mitgelieferte Laborwerte mit Einheiten. Faktoren aus den molaren Massen, Quellen in docs/BERECHNUNG.md.
public enum LabCatalog {
    public static let all: [LabMarker] = [blood, differential, sugar, lipids, liver, kidney, minerals, vitamins, inflammation, hormones].flatMap { $0 }
    private static let byID: [String: LabMarker] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    public static func find(_ id: String) -> LabMarker? { byID[id] }

    /// Weitere Wörter, unter denen ein Wert gesucht wird.
    private static let words: [String: String] = [
        "alt": "GPT ALAT", "ast": "GOT ASAT", "glucose": "Blutzucker", "crp": "hsCRP", "alp": "AP ALP",
        "leukocytes": "weiße Blutkörperchen", "thrombocytes": "Blutplättchen",
    ]

    /// So steht ein Wert oft in einem Satz. Name und Kürzel gelten schon von selbst.
    fileprivate static let spoken: [String: [String]] = [
        "alt": ["ALAT"], "ast": ["ASAT"], "cortisol": ["Cortisol"], "calcium": ["Calcium"], "folate": ["Folat"], "esr": ["Blutsenkung"], "estradiol": ["Estradiol"],
        "vitamin-d": ["Vit D", "Vitamin D3"], "vitamin-b12": ["Vit B12", "Vitamin B 12"],
    ]
    /// Diese Kürzel sind im Satz etwas anderes: „Na, wie war mein Schlaf?“, „neu“, „400 Mg“.
    static let everydayShorts: Set<String> = ["Na", "K", "Ca", "Cl", "Mg", "Neu", "Ins", "Mono", "Lip"]
    /// Diese zählen nur genau so geschrieben: „ALT 45“, aber nicht „45 Jahre alt“.
    fileprivate static let exactShorts: Set<String> = ["ALT", "AST", "AP", "HS", "TP", "Fe", "Zn", "Alb", "Fol", "TG", "Glu", "Eos", "Baso"]

    /// Suche über Name, Kürzel und Gruppe, ohne Groß/Klein und Umlaute. Namensanfang vor Kürzel vor Rest.
    public static func search(_ query: String, in markers: [LabMarker]) -> [LabMarker] {
        let needle = fold(query).trimmingCharacters(in: .whitespaces)
        if needle.isEmpty { return markers }
        var ranked: [(rank: Int, other: Int, index: Int, marker: LabMarker)] = []
        for (index, marker) in markers.enumerated() {
            let name = fold(marker.name), short = fold(marker.short)
            let rest = [name, short, fold(marker.group.title), fold(words[marker.id] ?? "")]
            // Innerhalb eines Rangs zuerst das genaue Kürzel: „krea“ meint Kreatinin, nicht die Kreatinkinase.
            let other = short == needle ? 0 : 1
            if name.hasPrefix(needle) { ranked.append((0, other, index, marker)) }
            else if short.hasPrefix(needle) { ranked.append((1, other, index, marker)) }
            else if rest.contains(where: { $0.contains(needle) }) { ranked.append((2, other, index, marker)) }
        }
        return ranked.sorted { ($0.rank, $0.other, $0.index) < ($1.rank, $1.other, $1.index) }.map(\.marker)
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_DE")).lowercased()
    }

    private static func u(_ name: String, _ scale: Double = 1, plus offset: Double = 0) -> LabUnit { LabUnit(name, scale, plus: offset) }
    private static func m(_ id: String, _ name: String, _ short: String, _ group: LabMarker.Group, _ units: [LabUnit],
                          _ limits: ClosedRange<Double>, _ anchor: Double?, _ note: String) -> LabMarker {
        LabMarker(id: id, name: name, short: short, group: group, units: units, low: limits.lowerBound, high: limits.upperBound, anchor: anchor, note: note)
    }

    private static let blood: [LabMarker] = [
        m("leukocytes", "Leukozyten", "WBC", .blood, [u("Tsd./µl"), u("G/l"), u("/nl"), u("10^9/l"), u("/µl", 0.001)], 0...1000, 7, "Weiße Blutkörperchen, ein Teil der Abwehr."),
        m("erythrocytes", "Erythrozyten", "RBC", .blood, [u("Mio./µl"), u("T/l"), u("/pl"), u("10^12/l")], 0.5...12, nil, "Rote Blutkörperchen, sie tragen den Sauerstoff."),
        m("hemoglobin", "Hämoglobin", "Hb", .blood, [u("g/dl"), u("mmol/l", 1.61145), u("g/l", 0.1)], 1...30, 14.5, "Der rote Blutfarbstoff, er bindet den Sauerstoff."),
        m("hematocrit", "Hämatokrit", "Hkt", .blood, [u("%"), u("l/l", 100)], 3...85, 44, "Anteil der Blutzellen am Blut."),
        m("mcv", "Mittleres Zellvolumen", "MCV", .blood, [u("fl")], 30...200, nil, "Durchschnittliche Größe der roten Blutkörperchen."),
        m("mch", "Hämoglobin je Zelle", "MCH", .blood, [u("pg"), u("fmol", 16.1145)], 5...80, 30, "Wie viel Hämoglobin ein rotes Blutkörperchen im Schnitt enthält."),
        m("mchc", "Hämoglobinkonzentration der Zellen", "MCHC", .blood, [u("g/dl"), u("mmol/l", 1.61145), u("g/l", 0.1)], 10...60, 34, "Wie dicht das Hämoglobin in den roten Blutkörperchen gepackt ist."),
        m("rdw", "Verteilungsbreite der Erythrozyten", "RDW", .blood, [u("%")], 5...60, nil, "Wie unterschiedlich groß die roten Blutkörperchen sind. Gemeint ist die Angabe in Prozent (RDW-CV)."),
        m("thrombocytes", "Thrombozyten", "PLT", .blood, [u("Tsd./µl"), u("G/l"), u("/nl"), u("10^9/l"), u("/µl", 0.001)], 0...5000, 260, "Blutplättchen, sie helfen bei der Blutgerinnung."),
    ]
    private static let differential: [LabMarker] = [
        m("lymphocytes", "Lymphozyten", "Lym", .differential, [u("%")], 0...100, nil, "Anteil dieser Abwehrzellen an allen weißen Blutkörperchen. Gemeint ist der Wert in Prozent."),
        m("neutrophils", "Neutrophile", "Neu", .differential, [u("%")], 0...100, nil, "Anteil dieser Abwehrzellen an allen weißen Blutkörperchen."),
        m("monocytes", "Monozyten", "Mono", .differential, [u("%")], 0...100, nil, "Anteil dieser Abwehrzellen an allen weißen Blutkörperchen."),
        m("eosinophils", "Eosinophile", "Eos", .differential, [u("%")], 0...100, nil, "Anteil dieser Abwehrzellen an allen weißen Blutkörperchen."),
        m("basophils", "Basophile", "Baso", .differential, [u("%")], 0...100, nil, "Anteil dieser Abwehrzellen an allen weißen Blutkörperchen."),
    ]
    private static let sugar: [LabMarker] = [
        m("glucose", "Glukose, nüchtern", "Glu", .sugar, [u("mg/dl"), u("mmol/l", 18.0156)], 10...2000, 85, "Zucker im Blut nach mindestens acht Stunden ohne Essen."),
        m("glucose-random", "Glukose, nicht nüchtern", "Glu", .sugar, [u("mg/dl"), u("mmol/l", 18.0156)], 10...2000, 100, "Zucker im Blut zu einer beliebigen Tageszeit."),
        m("hba1c", "Langzeitzucker", "HbA1c", .sugar, [u("%"), u("mmol/mol", 0.09148, plus: 2.152)], 3...25, 5.2, "Anteil des Hämoglobins, an dem Zucker haftet. Er spiegelt etwa die letzten acht bis zwölf Wochen."),
        m("insulin", "Insulin", "Ins", .sugar, [u("mU/l"), u("µU/ml")], 0...5000, nil, "Hormon, das Zucker aus dem Blut in die Zellen bringt."),
    ]
    private static let lipids: [LabMarker] = [
        m("cholesterol", "Gesamtcholesterin", "Chol", .lipids, [u("mg/dl"), u("mmol/l", 38.665)], 15...2500, 195, "Alle Cholesterinanteile im Blut zusammen."),
        m("ldl", "LDL-Cholesterin", "LDL", .lipids, [u("mg/dl"), u("mmol/l", 38.665)], 2...2000, 115, "Cholesterin in den LDL-Teilchen. Welcher Zielwert gilt, hängt vom persönlichen Risiko ab."),
        m("hdl", "HDL-Cholesterin", "HDL", .lipids, [u("mg/dl"), u("mmol/l", 38.665)], 2...300, 45, "Cholesterin in den HDL-Teilchen."),
        m("non-hdl", "Nicht-HDL-Cholesterin", "Non-HDL", .lipids, [u("mg/dl"), u("mmol/l", 38.665)], 5...2300, 145, "Gesamtcholesterin ohne den HDL-Anteil."),
        m("triglycerides", "Triglyzeride", "TG", .lipids, [u("mg/dl"), u("mmol/l", 88.5)], 10...30_000, 150, "Fette im Blut. Der Wert steigt nach dem Essen."),
        m("apo-b", "Apolipoprotein B", "ApoB", .lipids, [u("mg/dl"), u("g/l", 100)], 3...600, 100, "Eiweiß, von dem jedes LDL-Teilchen genau eines trägt."),
        m("lp-a-mass", "Lipoprotein(a) als Masse", "Lp(a)", .lipids, [u("mg/dl"), u("mg/l", 0.1)], 0...600, 30, "Ein überwiegend vererbtes Fettteilchen. Masse und Teilchenzahl lassen sich nicht genau ineinander umrechnen."),
        m("lp-a-molar", "Lipoprotein(a) als Teilchenzahl", "Lp(a)", .lipids, [u("nmol/l")], 0...1500, nil, "Ein überwiegend vererbtes Fettteilchen. Masse und Teilchenzahl lassen sich nicht genau ineinander umrechnen."),
    ]
    private static let liver: [LabMarker] = [
        m("alt", "GPT", "ALT", .liver, [u("U/l"), u("µkat/l", 60)], 0...30_000, 45, "Enzym, das vor allem in Leberzellen vorkommt."),
        m("ast", "GOT", "AST", .liver, [u("U/l"), u("µkat/l", 60)], 0...30_000, 45, "Enzym aus Leber, Herz und Muskeln. Hartes Training kann es vorübergehend erhöhen."),
        m("ggt", "Gamma-GT", "GGT", .liver, [u("U/l"), u("µkat/l", 60)], 0...15_000, 55, "Enzym aus Leber und Gallenwegen."),
        m("alp", "Alkalische Phosphatase", "AP", .liver, [u("U/l"), u("µkat/l", 60)], 1...10_000, 85, "Enzym aus Leber, Gallenwegen und Knochen."),
        m("bilirubin", "Bilirubin, gesamt", "Bili", .liver, [u("mg/dl"), u("µmol/l", 1 / 17.104)], 0.02...80, 1.1, "Abbauprodukt des roten Blutfarbstoffs."),
        m("albumin", "Albumin", "Alb", .liver, [u("g/l"), u("g/dl", 10)], 5...90, 43, "Häufigstes Eiweiß im Blut, es wird in der Leber gebildet. Gemeint ist der Wert in g/l oder g/dl, nicht der Anteil in Prozent."),
        m("total-protein", "Gesamteiweiß", "TP", .liver, [u("g/l"), u("g/dl", 10)], 10...200, 72, "Alle Eiweiße im Blut zusammen."),
        m("lipase", "Lipase", "Lip", .liver, [u("U/l"), u("µkat/l", 60)], 0...50_000, 55, "Enzym aus der Bauchspeicheldrüse, es spaltet Fette."),
        m("ldh", "Laktatdehydrogenase", "LDH", .liver, [u("U/l"), u("µkat/l", 60)], 10...50_000, 220, "Enzym, das in fast allen Zellen vorkommt."),
        m("ck", "Kreatinkinase", "CK", .liver, [u("U/l"), u("µkat/l", 60)], 1...500_000, 180, "Enzym aus den Muskeln. Nach hartem Training steigt es oft für Tage an."),
    ]
    private static let kidney: [LabMarker] = [
        m("creatinine", "Kreatinin", "Krea", .kidney, [u("mg/dl"), u("µmol/l", 1 / 88.402)], 0.1...40, 0.95, "Abbauprodukt aus den Muskeln, das die Nieren ausscheiden."),
        m("egfr", "Filterleistung der Nieren", "eGFR", .kidney, [u("ml/min/1,73 m²")], 1...250, nil, "Geschätzt, wie viel Blut die Nieren je Minute filtern."),
        m("cystatin-c", "Cystatin C", "CysC", .kidney, [u("mg/l")], 0.1...20, nil, "Kleines Eiweiß, das die Nieren filtern."),
        m("urea", "Harnstoff", "Urea", .kidney, [u("mg/dl"), u("mmol/l", 6.0055)], 2...700, 32, "Abbauprodukt von Eiweiß. Gemeint ist Harnstoff, nicht Harnstoff-Stickstoff (BUN)."),
        m("uric-acid", "Harnsäure", "HS", .kidney, [u("mg/dl"), u("µmol/l", 1 / 59.485)], 0.2...40, 5.5, "Abbauprodukt von Purinen aus Zellen und Nahrung."),
    ]
    private static let minerals: [LabMarker] = [
        m("sodium", "Natrium", "Na", .minerals, [u("mmol/l"), u("mval/l")], 80...220, nil, "Mineralstoff, der den Wasserhaushalt regelt."),
        m("potassium", "Kalium", "K", .minerals, [u("mmol/l"), u("mval/l")], 1...12, nil, "Mineralstoff für Nerven, Muskeln und Herz."),
        m("chloride", "Chlorid", "Cl", .minerals, [u("mmol/l"), u("mval/l")], 50...170, nil, "Mineralstoff, der mit Natrium den Wasserhaushalt regelt."),
        m("calcium", "Kalzium", "Ca", .minerals, [u("mmol/l"), u("mg/dl", 1 / 4.0078)], 0.5...6, 2.35, "Mineralstoff für Knochen, Nerven und Muskeln."),
        m("magnesium", "Magnesium", "Mg", .minerals, [u("mmol/l"), u("mg/dl", 1 / 2.4305)], 0.1...8, 0.85, "Mineralstoff für Muskeln und Nerven."),
        m("phosphate", "Phosphat", "PO₄", .minerals, [u("mmol/l"), u("mg/dl", 1 / 3.0974)], 0.1...8, 1.15, "Mineralstoff für Knochen und Energiestoffwechsel."),
        m("iron", "Eisen", "Fe", .minerals, [u("µg/dl"), u("µmol/l", 5.5845)], 1...3000, 105, "Eisen, das gerade im Blut unterwegs ist. Es schwankt stark über den Tag."),
        m("ferritin", "Ferritin", "Ferr", .minerals, [u("µg/l"), u("ng/ml")], 0.5...1_000_000, nil, "Speicherform des Eisens. Bei Entzündungen kann es erhöht sein."),
        m("transferrin", "Transferrin", "Trf", .minerals, [u("mg/dl"), u("g/l", 100)], 20...1000, 280, "Eiweiß, das Eisen durch das Blut trägt."),
        m("transferrin-saturation", "Transferrinsättigung", "TSAT", .minerals, [u("%")], 0...150, nil, "Welcher Anteil des Transferrins mit Eisen beladen ist."),
        m("zinc", "Zink", "Zn", .minerals, [u("µg/dl"), u("µmol/l", 6.538), u("mg/l", 100)], 5...1500, 90, "Spurenelement für Abwehr und Wundheilung."),
    ]
    private static let vitamins: [LabMarker] = [
        m("vitamin-b12", "Vitamin B12", "B12", .vitamins, [u("pg/ml"), u("ng/l"), u("pmol/l", 1.35537)], 20...50_000, 500, "Vitamin für Blutbildung und Nerven."),
        m("holo-tc", "Holotranscobalamin", "Holo-TC", .vitamins, [u("pmol/l")], 1...2000, nil, "Der Teil des Vitamins B12, den die Zellen aufnehmen können."),
        m("folate", "Folsäure", "Fol", .vitamins, [u("ng/ml"), u("µg/l"), u("nmol/l", 0.4414)], 0.2...200, 10, "B-Vitamin für Blutbildung und Zellteilung."),
        m("vitamin-d", "Vitamin D (25-OH)", "25-OH-D", .vitamins, [u("ng/ml"), u("µg/l"), u("nmol/l", 0.40064)], 1...500, 36, "Speicherform des Vitamins D. Die Haut bildet es bei Sonne."),
        m("homocysteine", "Homocystein", "Hcy", .vitamins, [u("µmol/l")], 0.5...500, nil, "Zwischenprodukt im Eiweißstoffwechsel, abhängig von B-Vitaminen."),
    ]
    private static let inflammation: [LabMarker] = [
        m("crp", "C-reaktives Protein", "CRP", .inflammation, [u("mg/l"), u("mg/dl", 10)], 0.01...1000, 5, "Eiweiß, das bei Entzündungen ansteigt, auch bei einem Infekt."),
        m("esr", "Blutsenkung nach 1 Stunde", "BSG", .inflammation, [u("mm")], 0...200, nil, "Wie weit rote Blutkörperchen in einer Stunde absinken."),
    ]
    private static let hormones: [LabMarker] = [
        m("tsh", "TSH", "TSH", .hormones, [u("mU/l"), u("µU/ml"), u("mIU/l")], 0...1000, nil, "Hormon, mit dem das Gehirn die Schilddrüse steuert."),
        m("ft3", "Freies T3", "fT3", .hormones, [u("pg/ml"), u("ng/l"), u("pmol/l", 0.65097)], 0.1...100, 3.2, "Aktives Schilddrüsenhormon."),
        m("ft4", "Freies T4", "fT4", .hormones, [u("ng/dl"), u("ng/l", 0.1), u("pg/ml", 0.1), u("pmol/l", 0.077687)], 0.01...30, 1.3, "Vorstufe des aktiven Schilddrüsenhormons."),
        m("testosterone", "Testosteron", "Testo", .hormones, [u("ng/ml"), u("µg/l"), u("ng/dl", 0.01), u("nmol/l", 0.28842)], 0.01...100, nil, "Geschlechtshormon. Der Wert ist morgens am höchsten."),
        m("estradiol", "Östradiol", "E2", .hormones, [u("pg/ml"), u("ng/l"), u("pmol/l", 0.27238)], 1...20_000, nil, "Geschlechtshormon. Es ändert sich im Lauf des Zyklus stark."),
        m("cortisol", "Kortisol", "Cort", .hormones, [u("µg/dl"), u("µg/l", 0.1), u("ng/ml", 0.1), u("nmol/l", 0.036246)], 0.1...300, 12, "Stresshormon. Es ist morgens am höchsten."),
    ]
}

extension QuestionTopic {
    /// Name eines Laborwerts, zerlegt wie der Text, in dem er gesucht wird. `exact`: Es zählt nur diese Schreibweise.
    struct ReportName: Sendable {
        let words: [String], exact: [String]?
        init(_ name: String, isExact: Bool = false) { let text = MeasuredText(name); words = text.words; exact = isExact ? text.raw : nil }
    }

    /// Aus der Laborliste abgeleitet: Ein neuer Wert dort ist hier sofort bekannt. Dazu Nährstoffe, die auch im Befund stehen.
    static let reportNames: [ReportName] = LabCatalog.all.flatMap { marker -> [ReportName] in
        // „Bilirubin, gesamt“ und „Vitamin D (25-OH)“ nennt niemand ganz.
        let name = String(marker.name.prefix { $0 != "," && $0 != "(" })
        let short = LabCatalog.everydayShorts.contains(marker.short) ? [] : [ReportName(marker.short, isExact: LabCatalog.exactShorts.contains(marker.short))]
        return ([name] + (LabCatalog.spoken[marker.id] ?? [])).map { ReportName($0) } + short
    } + ["Selen", "Jod", "Kupfer"].map { ReportName($0) }
}
