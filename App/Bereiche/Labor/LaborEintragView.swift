import LichtstandKit
import LichtstandUI
import SwiftUI

/// Eingabefeld, das gerade offen ist.
struct LaborFocus: Hashable {
    enum Part { case value, low, high }
    let id: String, part: Part
}

/// Ein Wert beim Eintragen: Zahl und Einheit, darunter der Bereich aus dem Befund und was nicht stimmt.
struct LaborFeld: View {
    @Binding var draft: LabDraft
    /// Letzter genauer Eintrag, gegen den ohne Bereich auf vertauschte Einheiten geprüft wird.
    let last: LabResult?
    let focus: FocusState<LaborFocus?>.Binding
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            line
            if !draft.isEmpty {
                range
                if let issue = Self.visibleIssue(draft, last: last, focus: focus.wrappedValue) { problem(issue) }
            }
        }
    }

    /// Ein Problem erscheint erst, wenn das Feld dazu verlassen ist.
    static func visibleIssue(_ draft: LabDraft, last: LabResult?, focus: LaborFocus?) -> LabIssue? {
        guard let issue = draft.issue(last: last) else { return nil }
        guard let focus, focus.id == draft.id else { return issue }
        switch issue {
        case .number, .implausible: return focus.part == .value ? nil : issue
        case .range, .rangeReversed: return focus.part == .value ? issue : nil
        case .maybeUnit: return nil
        }
    }

    private var line: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: Theme.Space.s))
        return layout {
            Text(draft.marker.name).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading).accessibilityHidden(true)
            HStack(spacing: Theme.Space.s) {
                TextField(leise: "–", text: $draft.text)
                    .keyboardType(.decimalPad).multilineTextAlignment(.trailing).font(.body.monospacedDigit())
                    .focused(focus, equals: LaborFocus(id: draft.id, part: .value))
                    .frame(minWidth: 62, maxWidth: typeSize.isAccessibilitySize ? .infinity : 76, minHeight: 44)
                    .accessibilityLabel(draft.marker.name).accessibilityIdentifier("labor-\(draft.id)")
                unit
            }
        }
    }

    @ViewBuilder private var unit: some View {
        if draft.marker.units.count > 1 {
            Menu {
                Picker("Einheit", selection: Binding(get: { draft.unit }, set: { draft.changeUnit(to: $0) })) {
                    ForEach(draft.marker.units, id: \.name) { Text($0.name).tag($0.name) }
                }
            } label: { MenueWert(text: draft.unit).font(.subheadline).frame(minWidth: 44, minHeight: 44).contentShape(.rect) }
            .buttonStyle(.borderless).accessibilityLabel("Einheit \(draft.marker.name)").accessibilityValue(draft.unit)
        } else {
            Text(draft.unit).font(.subheadline).foregroundStyle(Theme.textSoft).frame(minHeight: 44)
        }
    }

    private var range: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Bereich laut Befund").font(.footnote).foregroundStyle(Theme.textSoft)
            HStack(spacing: Theme.Space.s) {
                limit("von", text: $draft.lowText, part: .low)
                limit("bis", text: $draft.highText, part: .high)
            }
            if draft.rangeIsCarried {
                Text("Übernommen vom letzten Befund. Passt er noch?").font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
            }
            if let result = draft.result(on: .today, last: last) { LaborLage(result) }
        }
    }

    private func limit(_ title: String, text: Binding<String>, part: LaborFocus.Part) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.subheadline).foregroundStyle(Theme.textSoft).accessibilityHidden(true)
            TextField(leise: "–", text: text)
                .keyboardType(.decimalPad).font(.body.monospacedDigit())
                .focused(focus, equals: LaborFocus(id: draft.id, part: part))
                .frame(minHeight: 44).accessibilityLabel("Bereich \(title), \(draft.marker.name)")
                .accessibilityIdentifier("labor-\(draft.id)-\(title)")
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func problem(_ issue: LabIssue) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(Self.text(issue)).font(.footnote).foregroundStyle(Theme.attention).fixedSize(horizontal: false, vertical: true)
            if case .maybeUnit(let name) = issue {
                HStack(spacing: Theme.Space.l) {
                    Button { draft.changeUnit(to: name) } label: { Text("\(name) nehmen").frame(minWidth: 44, minHeight: 44).contentShape(.rect) }
                    Button { draft.keepsUnit = true } label: { Text("Stimmt so").frame(minWidth: 44, minHeight: 44).contentShape(.rect) }
                }
                .font(.footnote.weight(.semibold)).buttonStyle(.borderless)
            }
        }
    }

    private static func text(_ issue: LabIssue) -> String {
        switch issue {
        case .number(.notANumber): "Hier fehlt eine Zahl. Befunde wie „positiv“ nimmt Lichtstand nicht auf."
        case .number(.ambiguousDot): "Schreib große Zahlen ohne Punkt und Kommazahlen mit Komma."
        case .number(.tooManyDigits): "Höchstens vier Stellen nach dem Komma."
        case .range: "Der Bereich ist keine Zahl."
        case .rangeReversed: "„Von“ muss kleiner sein als „bis“."
        case .implausible: "Das kann nicht stimmen. Prüfe Komma und Einheit."
        case .maybeUnit(let name): "Ist das in \(name)?"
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

    var body: some View {
        DatePicker("Blutabnahme", selection: $date, in: firstDraw...Date(), displayedComponents: .date)
            .environment(\.locale, KoerperText.german).frame(minHeight: 44)
    }
}

/// Blatt „Befund eintragen“: ein Datum, viele Werte, ein Mal sichern.
struct LaborEintragView: View {
    private enum Filter: Hashable {
        case preset, last, filled, group(LabMarker.Group)
        var name: String {
            switch self { case .preset: "Fehlende"; case .last: "Letzter Befund"; case .filled: "Ausgefüllt"; case .group(let group): group.title }
        }
    }

    /// Werte, die beim Öffnen gezeigt werden sollen.
    private let preset: [String]
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var date: Date
    @State private var drafts: [String: LabDraft] = [:]
    @State private var added: [LabMarker] = []
    @State private var query = ""
    @State private var filter: Filter?
    @State private var asksDiscard = false
    @State private var creates = false
    @FocusState private var focus: LaborFocus?

    init(day: DayKey? = nil, markers: [String] = []) {
        preset = markers
        _date = State(initialValue: day.map { $0.start().addingTimeInterval(43_200) } ?? Date())
    }

    private var day: DayKey { DayKey(date) }
    /// Neben „Sichern (2)“ oder bei sehr großer Schrift passt nur das kurze Wort.
    private var title: String { filled.isEmpty && !typeSize.isAccessibilitySize ? "Befund eintragen" : "Befund" }
    private var markers: [LabMarker] { model.labMarkers + added }
    private var filled: [LabDraft] { markers.compactMap { drafts[$0.id] }.filter { !$0.isEmpty } }
    /// Die Werte des jüngsten Befunds.
    private var lastDraw: Set<String> {
        guard let newest = model.data.labResults.map(\.day).max() else { return [] }
        return Set(model.data.labResults.filter { $0.day == newest }.map(\.markerID))
    }
    private var filters: [Filter] {
        var list: [Filter] = preset.isEmpty ? [] : [.preset]
        if !lastDraw.isEmpty { list.append(.last) }
        if !filled.isEmpty { list.append(.filled) }
        return list + LabMarker.Group.allCases.filter { group in markers.contains { $0.group == group } }.map(Filter.group)
    }
    private var chosen: Filter {
        if let filter, filters.contains(filter) { return filter }
        return !preset.isEmpty ? .preset : lastDraw.isEmpty ? .group(.blood) : .last
    }
    private var visible: [LabMarker] {
        if !query.trimmingCharacters(in: .whitespaces).isEmpty { return LabCatalog.search(query, in: markers) }
        switch chosen {
        case .preset: return markers.filter { preset.contains($0.id) }
        case .last: return markers.filter { lastDraw.contains($0.id) }
        case .filled: return markers.filter { drafts[$0.id]?.isEmpty == false }
        case .group(let group): return markers.filter { $0.group == group }
        }
    }
    private var hasVisibleProblem: Bool {
        filled.contains { LaborFeld.visibleIssue($0, last: model.lastLab($0.id, exact: true), focus: focus) != nil }
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                form
                    .toolbar {
                        LaborTastatur(showsSigns: focus?.part == .value, sign: sign, next: focus?.part == .value ? { next(proxy) } : nil) { focus = nil }
                    }
            }
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Wert suchen, z. B. LDL")
            // „Sichern“ bleibt auch beim Suchen erreichbar.
            .searchPresentationToolbarBehavior(.avoidHidingContent)
            .autocorrectionDisabled()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { if filled.isEmpty { dismiss() } else { asksDiscard = true } }
                        .confirmationDialog("Eingaben verwerfen?", isPresented: $asksDiscard, titleVisibility: .visible) {
                            Button("Verwerfen", role: .destructive) { dismiss() }
                            Button("Weiter eintragen", role: .cancel) { asksDiscard = false }
                        }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(filled.isEmpty ? "Sichern" : "Sichern (\(filled.count))") { save() }.disabled(filled.isEmpty || hasVisibleProblem)
                }
            }
            .sheet(isPresented: $creates) {
                LaborNeuerWert(name: query.trimmingCharacters(in: .whitespaces), existing: markers) { marker in
                    added.append(marker); show(marker)
                } show: { show($0) }
            }
        }
        .interactiveDismissDisabled(!filled.isEmpty)
    }

    private var form: some View {
        Form {
            Section {
                LaborDatum(date: $date)
            } footer: {
                let count = model.data.labResults.filter { $0.day == day }.count
                if count > 0 { Text("Für diesen Tag gibt es schon \(LaborFormat.count(count)). Neue kommen dazu, gleiche werden ersetzt.") }
            }
            .listRowBackground(Theme.card)
            if query.isEmpty {
                Section {
                    PillPicker(filters, selection: Binding(get: { chosen }, set: { filter = $0 })) { $0.name }
                }
                .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
            if !visible.isEmpty {
                Section {
                    ForEach(visible) { marker in
                        LaborFeld(draft: draft(marker), last: model.lastLab(marker.id, exact: true), focus: $focus).id(marker.id)
                    }
                }
                .listRowBackground(Theme.card)
            }
            Section {
                Button(query.trimmingCharacters(in: .whitespaces).isEmpty ? "Eigenen Wert anlegen" : "„\(query.trimmingCharacters(in: .whitespaces))“ als eigenen Wert anlegen",
                       systemImage: "plus") { focus = nil; creates = true }
                    .frame(minHeight: 44)
            } footer: {
                Text("Schreib die Zahlen und den Bereich so ab, wie sie im Befund stehen. Bereiche sind von Labor zu Labor verschieden.")
            }
            .listRowBackground(Theme.card)
        }
        .lichtForm(Theme.accent)
    }

    private func draft(_ marker: LabMarker) -> Binding<LabDraft> {
        Binding(get: { drafts[marker.id] ?? LabDraft(marker: marker, last: model.lastLab(marker.id)) }, set: { drafts[marker.id] = $0 })
    }

    private func show(_ marker: LabMarker) {
        query = ""; filter = .group(marker.group)
    }

    private func sign(_ sign: String) {
        guard let id = focus?.id, var draft = drafts[id] ?? markers.first(where: { $0.id == id }).map({ LabDraft(marker: $0, last: model.lastLab(id)) }) else { return }
        draft.text = LaborTastatur.toggle(sign, in: draft.text)
        drafts[id] = draft
    }

    private func next(_ proxy: ScrollViewProxy) {
        let list = visible
        guard let id = focus?.id, let index = list.firstIndex(where: { $0.id == id }), list.indices.contains(index + 1) else { focus = nil; return }
        let following = list[index + 1].id
        proxy.scrollTo(following)
        focus = LaborFocus(id: following, part: .value)
    }

    private func save() {
        focus = nil
        // Ein offenes Feld wird erst jetzt geprüft; bei einem Problem bleibt das Blatt stehen.
        let results = filled.compactMap { $0.result(on: day, last: model.lastLab($0.id, exact: true)) }
        guard results.count == filled.count, !results.isEmpty else { query = ""; filter = .filled; return }
        for marker in added where results.contains(where: { $0.markerID == marker.id }) { model.addLabMarker(marker) }
        model.saveLab(results)
        dismiss()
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

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(leise: "Name", text: $name).frame(minHeight: 44).accessibilityIdentifier("labor-neu-name")
                    TextField(leise: "Einheit, z. B. µg/dl", text: $unit).textInputAutocapitalization(.never).frame(minHeight: 44)
                        .accessibilityIdentifier("labor-neu-einheit")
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
    @FocusState private var focus: LaborFocus?

    init(result: LabResult, marker: LabMarker) {
        self.result = result
        var draft = LabDraft(result, marker: marker)
        draft.keepsUnit = true       // Schon einmal bestätigt. Jede Änderung prüft neu.
        _draft = State(initialValue: draft)
        _date = State(initialValue: result.day.start().addingTimeInterval(43_200))
    }

    private var day: DayKey { DayKey(date) }
    private var last: LabResult? { model.lastLab(result.markerID, exact: true, without: result.id) }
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
                LaborTastatur(showsSigns: focus?.part == .value, sign: { draft.text = LaborTastatur.toggle($0, in: draft.text) }) { focus = nil }
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Sichern") { save() }.disabled(isBlocked) }
            }
        }
        .presentationDetents([.large])
    }

    private func save() {
        focus = nil
        guard let new = draft.result(on: day, id: result.id, last: last) else { return }
        model.saveLab([new])
        dismiss()
    }
}
