import LichtstandKit
import LichtstandUI
import SwiftUI

/// Eingabefeld, das gerade offen ist.
struct LaborFocus: Hashable {
    let id: String, part: LabPart
}

/// Ein Wert beim Eintragen: Zahl und Einheit, darunter der Bereich aus dem Befund und was nicht stimmt.
struct LaborFeld: View {
    @Binding var draft: LabDraft
    /// Letzter genauer Eintrag, gegen den auf vertauschte Einheiten geprüft wird.
    let last: LabResult?
    /// Eintrag desselben Tages, den das Sichern ersetzt.
    var replaces: LabResult? = nil
    let focus: FocusState<LaborFocus?>.Binding
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            line
            if !draft.isEmpty {
                if let replaces {
                    Text("Ersetzt \(LabText.value(replaces)) \(replaces.unit)").font(.footnote).foregroundStyle(Theme.textSoft)
                }
                range
                if let issue = Self.visibleIssue(draft, last: last, focus: focus.wrappedValue) { problem(issue) }
            }
        }
        // Aufgeklappt steht sonst Text am Trennstrich.
        .padding(.bottom, draft.isEmpty ? 0 : Theme.Space.s)
    }

    /// Ein Problem erscheint erst, wenn das Feld dazu verlassen ist.
    static func visibleIssue(_ draft: LabDraft, last: LabResult?, focus: LaborFocus?) -> LabIssue? {
        guard let issue = draft.issue(last: last) else { return nil }
        guard let focus, focus.id == draft.id else { return issue }
        switch issue {
        case .range, .rangeReversed, .rangeSuspicious: return focus.part == .value ? issue : nil
        default: return focus.part == .value ? nil : issue
        }
    }

    private var line: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: Theme.Space.s))
        return layout {
            Text("\(draft.marker.name)\(Text(draft.marker.printedCode.map { " \($0)" } ?? "").font(.footnote).foregroundStyle(Theme.textSoft))")
                .foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
                .onTapGesture { focus.wrappedValue = LaborFocus(id: draft.id, part: .value) }
                .accessibilityHidden(true)
            HStack(spacing: Theme.Space.s) {
                TextField(leise: "–", text: $draft.text)
                    .keyboardType(.decimalPad).multilineTextAlignment(.trailing).font(.body.monospacedDigit())
                    .focused(focus, equals: LaborFocus(id: draft.id, part: .value))
                    .padding(.horizontal, 10).frame(minHeight: 36).background(Theme.cardStrong, in: .rect(cornerRadius: Theme.Radius.small))
                    .frame(minWidth: 72, maxWidth: typeSize.isAccessibilitySize ? .infinity : 84, minHeight: 44)
                    // Auch der Rand des sichtbaren Felds setzt den Cursor.
                    .contentShape(.rect).onTapGesture { focus.wrappedValue = LaborFocus(id: draft.id, part: .value) }
                    .accessibilityLabel(draft.marker.name).accessibilityIdentifier("labor-\(draft.id)")
                unit.frame(width: typeSize.isAccessibilitySize ? nil : 76, alignment: .trailing)
            }
        }
    }

    @ViewBuilder private var unit: some View {
        if draft.marker.units.count > 1 {
            Menu {
                Picker("Einheit", selection: Binding(get: { draft.unit }, set: { draft.changeUnit(to: $0) })) {
                    ForEach(draft.marker.units, id: \.name) { Text($0.name).tag($0.name) }
                }
            } label: {
                MenueWert(text: draft.unit).font(.subheadline).lineLimit(1).minimumScaleFactor(0.6)
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing).contentShape(.rect)
            }
            .buttonStyle(.borderless).accessibilityLabel("Einheit \(draft.marker.name)").accessibilityValue(draft.unit)
        } else {
            Text(draft.unit).font(.subheadline).foregroundStyle(Theme.textSoft).lineLimit(1).minimumScaleFactor(0.6)
                .frame(minHeight: 44, alignment: .trailing)
        }
    }

    private var range: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Bereich laut Befund").font(.footnote).foregroundStyle(Theme.textSoft)
            HStack(spacing: Theme.Space.s) {
                limit("von", text: $draft.lowText, part: .low)
                limit("bis", text: $draft.highText, part: .high)
            }
            if draft.rangeIsCarried, let day = draft.carriedDay {
                Text("Übernommen vom \(LaborFormat.day(day)). Passt er noch?").font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
            }
            if let result = draft.result(on: .today, last: last) { LaborLage(result) }
        }
    }

    private func limit(_ title: String, text: Binding<String>, part: LabPart) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.subheadline).foregroundStyle(Theme.textSoft).accessibilityHidden(true)
            TextField(leise: "–", text: text)
                .keyboardType(.decimalPad).font(.body.monospacedDigit())
                .focused(focus, equals: LaborFocus(id: draft.id, part: part))
                .padding(.horizontal, 10).frame(minHeight: 36).background(Theme.cardStrong, in: .rect(cornerRadius: Theme.Radius.small))
                .frame(minHeight: 44).contentShape(.rect).onTapGesture { focus.wrappedValue = LaborFocus(id: draft.id, part: part) }
                .accessibilityLabel("Bereich \(title), \(draft.marker.name)")
                .accessibilityIdentifier("labor-\(draft.id)-\(title)")
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func problem(_ issue: LabIssue) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(Self.text(issue)).font(.footnote).foregroundStyle(Theme.attention).fixedSize(horizontal: false, vertical: true)
            let choices = choices(issue)
            if !choices.isEmpty {
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: Theme.Space.l))
                layout {
                    ForEach(choices, id: \.title) { choice in
                        Button(action: choice.action) { Text(choice.title).frame(minWidth: 44, minHeight: 44).contentShape(.rect) }
                    }
                }
                .font(.footnote.weight(.semibold)).buttonStyle(.borderless)
            }
        }
    }

    private func choices(_ issue: LabIssue) -> [(title: String, action: () -> Void)] {
        var choices: [(title: String, action: () -> Void)] = []
        switch issue {
        case .number(.ambiguous(let readings)): choices = readings.map { reading in ("\(reading) nehmen", { draft.text = reading }) }
        case .range(let part, .ambiguous(let readings)):
            choices = readings.map { reading in ("\(reading) nehmen", { if part == .low { draft.lowText = reading } else { draft.highText = reading } }) }
        case .maybeUnit(let units, _): choices = units.map { name in ("\(name) nehmen", { draft.changeUnit(to: name) }) }
        case .maybeFemtoliter, .maybeAbsolute: choices = [("Wert löschen", { draft.text = "" })]
        default: break
        }
        if issue.canKeep { choices.append(("Stimmt so", { draft.keepsUnit = true })) }
        return choices
    }

    private static func text(_ issue: LabIssue) -> String {
        switch issue {
        case .number(let problem): number(problem)
        case .range(let part, let problem):
            problem == .notANumber ? "Bei „\(part == .low ? "von" : "bis")“ steht nur die Zahl." : number(problem)
        case .rangeReversed: "„Von“ muss kleiner sein als „bis“."
        case .rangeSuspicious: "Passt der Bereich? Prüfe das Komma."
        case .implausible: "Das kann nicht stimmen. Prüfe Komma und Einheit."
        case .zero: "Steht im Befund 0, trag die Messgrenze ein, zum Beispiel <0,1."
        case .maybeUnit(let units, _): "Ist das in \(units.joined(separator: " oder "))?"
        case .maybeFemtoliter: "Ist das RDW-SD in fl? Gemeint ist hier RDW-CV in Prozent."
        case .maybeAbsolute: "Ist das die absolute Zahl? Gemeint ist der Anteil in Prozent."
        }
    }

    private static func number(_ problem: LabNumber.Problem) -> String {
        switch problem {
        case .notANumber: "Hier fehlt eine Zahl. Befunde wie „positiv“ nimmt Lichtstand nicht auf."
        case .tooManyDigits: "Höchstens vier Stellen nach dem Komma."
        case .tooLong: "Diese Zahl ist zu lang."
        case .ambiguous: "Wie ist das gemeint?"
        }
    }
}

/// Leiste über der Zahlentastatur: „<“ und „>“, weiter und fertig.
struct LaborTastatur: ToolbarContent {
    let showsSigns: Bool
    let sign: (String) -> Void
    var next: (() -> Void)? = nil
    let done: () -> Void

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .keyboard) {
            if showsSigns {
                Button("<") { sign("<") }.accessibilityLabel("kleiner als")
                Button(">") { sign(">") }.accessibilityLabel("größer als")
            }
            Spacer()
            if let next { Button(action: next) { Image(systemName: "arrow.right.to.line") }.accessibilityLabel("Nächstes Feld") }
            Button("Fertig", action: done).fontWeight(.semibold)
        }
    }

    /// Setzt das Zeichen vorn oder entfernt es.
    static func toggle(_ sign: String, in text: String) -> String {
        var rest = text.trimmingCharacters(in: .whitespaces)
        let had = rest.hasPrefix(sign)
        if let first = rest.first, "<>≤≥".contains(first) { rest.removeFirst() }
        return had ? rest : sign + rest
    }
}

extension AppModel {
    /// Neuester Eintrag je Wert, auf Wunsch nur mit genauer Zahl.
    func lastLab(_ markerID: String, exact: Bool = false, without id: UUID? = nil) -> LabResult? {
        data.labResults.filter { $0.markerID == markerID && $0.id != id && (!exact || $0.bound == .exact) }.max { $0.day < $1.day }
    }
}

private let firstDraw = DayKey(year: 1950, month: 1, day: 1).start()

/// Blutabnahme wählen, nur bis heute.
private struct LaborDatum: View {
    @Binding var date: Date
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        DatePicker("Blutabnahme", selection: $date, in: firstDraw...Date(), displayedComponents: .date)
            .environment(\.locale, KoerperText.german)
            // In großer Schrift steht die Pille unter dem Wort und braucht darunter dieselbe Luft wie oben.
            .padding(.vertical, typeSize.isAccessibilitySize ? Theme.Space.s : 0).formularZeile()
    }
}

/// Angefangener Befund, damit er nicht verloren geht, wenn iOS die App im Hintergrund beendet.
private struct LaborEntwurf: Codable {
    struct Row: Codable { let id: String, unit: String, text: String, low: String, high: String }
    var date: Date, rows: [Row], added: [LabMarker]
    static let key = "laborEntwurf"

    static func load() -> LaborEntwurf? { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(LaborEntwurf.self, from: $0) } }
    static func clear() { UserDefaults.standard.removeObject(forKey: key) }
    func save() { if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) } }
}

/// Blatt „Befund eintragen“: ein Datum, viele Werte, ein Mal sichern.
struct LaborEintragView: View {
    private enum Filter: Hashable {
        case preset, all, last, filled, group(LabMarker.Group)
        var name: String {
            switch self { case .preset: "Fehlende"; case .all: "Alle"; case .last: "Letzter Befund"; case .filled: "Ausgefüllt"; case .group(let group): group.title }
        }
    }

    /// Werte, die beim Öffnen gezeigt werden sollen.
    private let preset: [String]
    private let fixedDay: DayKey?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var date: Date
    @State private var dateTouched = false
    @State private var drafts: [String: LabDraft] = [:]
    @State private var added: [LabMarker] = []
    @State private var query = ""
    @State private var filter: Filter?
    /// Zeilen unter „Ausgefüllt“. Sie bleiben, auch wenn die Zahl gerade gelöscht wird.
    @State private var shownFilled: Set<String> = []
    /// Tag des Befunds, dessen Bereiche übernommen wurden.
    @State private var rangesFrom: DayKey?
    @State private var restored = false
    @State private var asksDiscard = false
    @State private var asksToday = false
    /// Für die Rückfrage: der Tag, der gesichert wird, auch wenn das Blatt über Mitternacht offen blieb.
    private var drawnOn: String { day == model.day ? "heute" : day == model.day.adding(-1) ? "gestern" : "am \(LaborFormat.day(day))" }
    @State private var creates = false
    @FocusState private var focus: LaborFocus?

    init(day: DayKey? = nil, markers: [String] = []) {
        preset = markers; fixedDay = day
        _date = State(initialValue: day.map { $0.start().addingTimeInterval(43_200) } ?? Date())
    }

    private var day: DayKey { DayKey(date) }
    private var markers: [LabMarker] { model.labMarkers + added }
    private var filled: [LabDraft] { markers.compactMap { drafts[$0.id] }.filter { !$0.isEmpty } }
    /// Die Werte des jüngsten Befunds.
    private var lastDraw: Set<String> {
        guard let newest = model.data.labResults.map(\.day).max() else { return [] }
        return Set(model.data.labResults.filter { $0.day == newest }.map(\.markerID))
    }
    /// Jüngster Befund mit Bereichen.
    private var rangeDay: DayKey? { model.data.labResults.filter(\.hasRange).map(\.day).max() }
    private var filters: [Filter] {
        var list: [Filter] = preset.isEmpty ? [] : [.preset]
        if !lastDraw.isEmpty { list.append(.last) }
        list.append(.all)
        if !filled.isEmpty || filter == .filled { list.append(.filled) }
        return list + groups.map(Filter.group)
    }
    private var groups: [LabMarker.Group] { LabMarker.Group.allCases.filter { group in markers.contains { $0.group == group } } }
    private var chosen: Filter {
        if let filter, filters.contains(filter) { return filter }
        return !preset.isEmpty ? .preset : lastDraw.isEmpty ? .all : .last
    }
    private var search: String { query.trimmingCharacters(in: .whitespaces) }
    private var visible: [LabMarker] { search.isEmpty ? list(chosen) : LabCatalog.search(query, in: markers) }
    private func list(_ filter: Filter) -> [LabMarker] {
        switch filter {
        case .preset: markers.filter { preset.contains($0.id) }
        case .all: markers
        case .last: markers.filter { lastDraw.contains($0.id) }
        case .filled: markers.filter { shownFilled.contains($0.id) || drafts[$0.id]?.isEmpty == false }
        case .group(let group): markers.filter { $0.group == group }
        }
    }
    private var problems: [LabDraft] {
        filled.filter { LaborFeld.visibleIssue($0, last: model.lastLab($0.id, exact: true), focus: focus) != nil }
    }
    private var hasExactMatch: Bool {
        markers.contains { $0.name.caseInsensitiveCompare(search) == .orderedSame || $0.short.caseInsensitiveCompare(search) == .orderedSame }
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                form
                    .toolbar {
                        LaborTastatur(showsSigns: focus?.part == .value, sign: sign, next: focus == nil ? nil : { next(proxy) }) { focus = nil }
                    }
            }
            .safeAreaBar(edge: .top, spacing: 0) { if search.isEmpty { head } }
            // Auf kleinen iPhones und neben „Sichern (2)“ passt nur das kurze Wort.
            .navigationTitle("Befund").navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: typeSize.isAccessibilitySize ? "Wert suchen" : "Wert suchen, z. B. LDL")
            // „Sichern“ bleibt auch beim Suchen erreichbar.
            .searchPresentationToolbarBehavior(.avoidHidingContent)
            .autocorrectionDisabled()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { if filled.isEmpty { close() } else { asksDiscard = true } }
                        .confirmationDialog("Eingaben verwerfen?", isPresented: $asksDiscard, titleVisibility: .visible) {
                            Button("Verwerfen", role: .destructive) { close() }
                            Button("Weiter eintragen", role: .cancel) { asksDiscard = false }
                        }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(filled.isEmpty ? "Sichern" : "Sichern (\(filled.count))") { save() }.disabled(filled.isEmpty || !problems.isEmpty)
                        .confirmationDialog("War die Blutabnahme \(drawnOn)?", isPresented: $asksToday, titleVisibility: .visible) {
                            Button(day == model.day ? "Ja, heute sichern" : "Ja, sichern") { commit() }
                            Button("Datum ändern", role: .cancel) { asksToday = false }
                        }
                }
            }
            .sheet(isPresented: $creates) {
                LaborNeuerWert(name: search, existing: markers) { marker in
                    added.append(marker); show(marker)
                } show: { show($0) }
            }
        }
        .interactiveDismissDisabled(!filled.isEmpty)
        .onAppear(perform: restore)
        .onChange(of: scenePhase) { _, phase in if phase != .active { keep() } }
        .onChange(of: chosen) { shownFilled = Set(filled.map(\.id)) }
    }

    /// Filter und der Weg zu Zeilen, die noch nicht stimmen.
    private var head: some View {
        VStack(alignment: .leading, spacing: 0) {
            PillPicker(filters, selection: Binding(get: { chosen }, set: { filter = $0 })) { $0.name }
            if problems.contains(where: { draft in !visible.contains { $0.id == draft.id } }) {
                Button("\(LaborFormat.count(problems.count)) prüfen", systemImage: "exclamationmark.circle") {
                    shownFilled = Set(filled.map(\.id)); filter = .filled
                }
                .font(.footnote.weight(.semibold)).foregroundStyle(Theme.attention).frame(minHeight: 44)
            }
        }
        .padding(.horizontal, Theme.Space.l).padding(.bottom, Theme.Space.xs).frame(maxWidth: .infinity, alignment: .leading)
    }

    private var form: some View {
        Form {
            Section {
                LaborDatum(date: Binding(get: { date }, set: { date = $0; dateTouched = true }))
            } footer: {
                let count = model.data.labResults.filter { $0.day == day }.count
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Text("Der Tag, an dem Blut abgenommen wurde, nicht der des Befunds.")
                    if count > 0 { Text("Für diesen Tag gibt es schon \(LaborFormat.count(count)). Neue kommen dazu, gleiche werden ersetzt.") }
                    if restored { Text("Dein angefangener Befund ist wieder da.") }
                }
            }
            .listRowBackground(Theme.card)
            if let rangeDay, rangesFrom == nil, search.isEmpty {
                Section {
                    Button { adopt(rangeDay) } label: {
                        // Eigene Zeile statt Label: In großer Schrift liefen die Folgezeilen unter das Symbol.
                        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                            Image(systemName: "arrow.down.doc").accessibilityHidden(true)
                            Text("Bereiche vom \(LaborFormat.day(rangeDay)) übernehmen").multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, Theme.Space.s)
                    }
                    .formularZeile()
                } footer: {
                    Text("Nur, wenn dein Labor dieselben Bereiche nennt. Du siehst sie bei jedem Wert und kannst sie ändern.")
                }
                .listRowBackground(Theme.card)
            }
            if !visible.isEmpty {
                Section {
                    ForEach(visible) { marker in
                        LaborFeld(draft: draft(marker), last: model.lastLab(marker.id, exact: true),
                                  replaces: model.data.labResults.first { $0.markerID == marker.id && $0.day == day }, focus: $focus)
                            .formularZeile().id(marker.id)
                    }
                }
                .listRowBackground(Theme.card)
            }
            Section {
                if !hasExactMatch {
                    Button { focus = nil; creates = true } label: {
                        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                            Image(systemName: "plus").accessibilityHidden(true)
                            Text(search.isEmpty ? "Eigenen Wert anlegen" : "„\(search)“ als eigenen Wert anlegen")
                                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, Theme.Space.s)
                    }
                    .formularZeile()
                }
            } footer: {
                Text("Schreib die Zahlen und den Bereich so ab, wie sie im Befund stehen. Bereiche sind von Labor zu Labor verschieden.")
            }
            .listRowBackground(Theme.card)
        }
        .listSectionSpacing(Theme.Space.m)
        .lichtForm(Theme.accent)
    }

    /// Leerer Entwurf eines Werts, mit übernommenem Bereich, wenn gewünscht.
    private func fresh(_ marker: LabMarker) -> LabDraft {
        var draft = LabDraft(marker: marker, last: model.lastLab(marker.id))
        if let rangesFrom, let earlier = model.data.labResults.first(where: { $0.markerID == marker.id && $0.day == rangesFrom }) { draft.adopt(earlier) }
        return draft
    }

    private func draft(_ marker: LabMarker) -> Binding<LabDraft> {
        Binding(get: { drafts[marker.id] ?? fresh(marker) }, set: { drafts[marker.id] = $0; if !$0.isEmpty { shownFilled.insert(marker.id) } })
    }

    private func adopt(_ day: DayKey) {
        rangesFrom = day
        for (id, var draft) in drafts {
            guard let earlier = model.data.labResults.first(where: { $0.markerID == id && $0.day == day }) else { continue }
            draft.adopt(earlier); drafts[id] = draft
        }
    }

    private func show(_ marker: LabMarker) {
        query = ""; filter = .group(marker.group)
    }

    private func sign(_ sign: String) {
        guard let id = focus?.id, var draft = drafts[id] ?? markers.first(where: { $0.id == id }).map(fresh) else { return }
        draft.text = LaborTastatur.toggle(sign, in: draft.text)
        drafts[id] = draft
    }

    /// Wert, „von“, „bis“, nächster Wert, am Ende einer Gruppe in die nächste.
    private func next(_ proxy: ScrollViewProxy) {
        guard let current = focus else { return }
        if let part = drafts[current.id]?.part(after: current.part) { focus = LaborFocus(id: current.id, part: part); return }
        let list = visible
        guard let index = list.firstIndex(where: { $0.id == current.id }) else { focus = nil; return }
        var following = list.indices.contains(index + 1) ? list[index + 1] : nil
        if following == nil, search.isEmpty, case .group(let group) = chosen, let position = groups.firstIndex(of: group), groups.indices.contains(position + 1) {
            filter = .group(groups[position + 1])
            following = markers.first { $0.group == groups[position + 1] }
        }
        guard let following else { focus = nil; return }
        Task {
            proxy.scrollTo(following.id)
            focus = LaborFocus(id: following.id, part: .value)
        }
    }

    /// Nur das große Blatt hat einen Entwurf; „Fehlende eintragen“ lässt ihn liegen.
    private var ownsDraft: Bool { !model.data.settings.demoMode && fixedDay == nil && preset.isEmpty }

    private func keep() {
        guard ownsDraft else { return }
        if filled.isEmpty { LaborEntwurf.clear(); return }
        LaborEntwurf(date: date, rows: filled.map { .init(id: $0.id, unit: $0.unit, text: $0.text, low: $0.lowText, high: $0.highText) }, added: added).save()
    }

    private func restore() {
        guard drafts.isEmpty, ownsDraft, let saved = LaborEntwurf.load() else { return }
        date = saved.date; dateTouched = true; added = saved.added
        for row in saved.rows {
            guard let marker = markers.first(where: { $0.id == row.id }) else { continue }
            var draft = LabDraft(marker: marker)
            draft.unit = row.unit; draft.text = row.text; draft.lowText = row.low; draft.highText = row.high
            drafts[row.id] = draft
        }
        restored = !drafts.isEmpty
        if restored { shownFilled = Set(drafts.keys); filter = .filled }
    }

    private func close() {
        if ownsDraft { LaborEntwurf.clear() }
        dismiss()
    }

    private func save() {
        focus = nil
        // Ein offenes Feld wird erst jetzt geprüft; bei einem Problem bleibt das Blatt stehen.
        let ready = filled.allSatisfy { $0.result(on: day, last: model.lastLab($0.id, exact: true)) != nil }
        guard ready, !filled.isEmpty else { query = ""; shownFilled = Set(filled.map(\.id)); filter = .filled; return }
        if !dateTouched && fixedDay == nil { asksToday = true } else { commit() }
    }

    private func commit() {
        let results = filled.compactMap { $0.result(on: day, last: model.lastLab($0.id, exact: true)) }
        for marker in added where results.contains(where: { $0.markerID == marker.id }) { model.addLabMarker(marker) }
        model.saveLab(results)
        close()
    }
}

/// Kleines Blatt für einen Wert, den die Liste nicht kennt.
private struct LaborNeuerWert: View {
    let existing: [LabMarker]
    let create: (LabMarker) -> Void, show: (LabMarker) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var unit = ""

    init(name: String, existing: [LabMarker], create: @escaping (LabMarker) -> Void, show: @escaping (LabMarker) -> Void) {
        _name = State(initialValue: name); self.existing = existing; self.create = create; self.show = show
    }

    private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var cleanUnit: String { unit.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var same: LabMarker? { existing.first { $0.name.caseInsensitiveCompare(cleanName) == .orderedSame } }
    private var isValid: Bool { (1...40).contains(cleanName.count) && (1...20).contains(cleanUnit.count) && same == nil }

    private func field(_ title: String, @ViewBuilder input: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.footnote).foregroundStyle(Theme.textSoft).accessibilityHidden(true)
            input().accessibilityLabel(title).frame(minHeight: 36)
        }
        .padding(.vertical, Theme.Space.xs).formularZeile()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    field("Name") { TextField(leise: "z. B. Kupfer", text: $name).accessibilityIdentifier("labor-neu-name") }
                    field("Einheit") {
                        TextField(leise: "z. B. µg/dl", text: $unit).textInputAutocapitalization(.never).accessibilityIdentifier("labor-neu-einheit")
                    }
                    // „µ“ ist auf der Tastatur schwer zu finden.
                    HStack(spacing: Theme.Space.l) {
                        ForEach(["µg/dl", "µg/l"], id: \.self) { choice in
                            Button { unit = choice } label: { Text(choice).frame(minWidth: 44, minHeight: 44).contentShape(.rect) }
                                .accessibilityLabel("Einheit \(choice)")
                        }
                    }
                    .font(.footnote.weight(.semibold)).buttonStyle(.borderless).formularZeile()
                } footer: {
                    Text("Name bis 40 Zeichen, Einheit bis 20. Schreib die Einheit so wie im Befund.")
                }
                .listRowBackground(Theme.card)
                if let same {
                    Section {
                        Text("Den Wert gibt es schon.").foregroundStyle(Theme.attention)
                        Button("Anzeigen") { show(same); dismiss() }.frame(minHeight: 44)
                    }
                    .listRowBackground(Theme.card)
                }
            }
            .autocorrectionDisabled()
            .lichtForm(Theme.accent)
            .navigationTitle("Eigener Wert").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Anlegen") { create(.own(name: cleanName, unit: cleanUnit)); dismiss() }.disabled(!isValid)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Einen gespeicherten Eintrag ändern oder löschen.
struct LaborAendern: View {
    let result: LabResult
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    @State private var draft: LabDraft
    @State private var asksDelete = false
    @State private var asksDiscard = false
    @FocusState private var focus: LaborFocus?
    private let original: LabDraft

    init(result: LabResult, marker: LabMarker) {
        self.result = result
        var draft = LabDraft(result, marker: marker)
        draft.keepsUnit = true       // Schon einmal bestätigt. Jede Änderung prüft neu.
        _draft = State(initialValue: draft)
        original = draft
        _date = State(initialValue: result.day.start().addingTimeInterval(43_200))
    }

    private var day: DayKey { DayKey(date) }
    private var last: LabResult? { model.lastLab(result.markerID, exact: true, without: result.id) }
    private var isChanged: Bool {
        day != result.day || draft.unit != original.unit || draft.text != original.text || draft.lowText != original.lowText || draft.highText != original.highText
    }
    private var isBlocked: Bool { draft.isEmpty || LaborFeld.visibleIssue(draft, last: last, focus: focus) != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LaborDatum(date: $date)
                } footer: {
                    if model.data.labResults.contains(where: { $0.id != result.id && $0.markerID == result.markerID && $0.day == day }) {
                        Text("An diesem Tag gibt es schon einen Eintrag. Er wird ersetzt.")
                    }
                }
                .listRowBackground(Theme.card)
                Section {
                    LaborFeld(draft: $draft, last: last, focus: $focus)
                }
                .listRowBackground(Theme.card)
                Section {
                    Button("Eintrag löschen", systemImage: "trash", role: .destructive) { focus = nil; asksDelete = true }
                        .foregroundStyle(Theme.alert).frame(minHeight: 44)
                        .confirmationDialog("Eintrag löschen?", isPresented: $asksDelete, titleVisibility: .visible) {
                            Button("Löschen", role: .destructive) { model.deleteLab(result.id); dismiss() }
                        }
                }
                .listRowBackground(Theme.card)
            }
            .lichtForm(Theme.accent)
            .navigationTitle(draft.marker.name).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                LaborTastatur(showsSigns: focus?.part == .value, sign: { draft.text = LaborTastatur.toggle($0, in: draft.text) },
                              next: focus.flatMap { current in draft.part(after: current.part).map { part in { focus = LaborFocus(id: current.id, part: part) } } }) { focus = nil }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { if isChanged { asksDiscard = true } else { dismiss() } }
                        .confirmationDialog("Änderungen verwerfen?", isPresented: $asksDiscard, titleVisibility: .visible) {
                            Button("Verwerfen", role: .destructive) { dismiss() }
                            Button("Weiter ändern", role: .cancel) { asksDiscard = false }
                        }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Sichern") { save() }.disabled(isBlocked) }
            }
        }
        .presentationDetents([.large])
        .interactiveDismissDisabled(isChanged)
    }

    private func save() {
        focus = nil
        guard let new = draft.result(on: day, id: result.id, last: last) else { return }
        model.saveLab([new])
        dismiss()
    }
}
