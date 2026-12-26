import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import PhotosUI
import SwiftUI

private struct SchaetzAnfrage: Equatable {
    let id = UUID()
    let text: String
    let jpeg: Data?
    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
}

private enum SchaetzBlatt: Identifiable {
    case search, barcode, own, setup, edit(EstimatedFood)
    var id: String {
        switch self {
        case .search: "search"
        case .barcode: "barcode"
        case .own: "own"
        case .setup: "setup"
        case .edit(let item): item.id.uuidString
        }
    }
}

/// Essen beschreiben oder fotografieren, Schätzung prüfen, eintragen. Dieselbe Prüfseite zeigt auch eine Mahlzeit, die im Gespräch
/// geschätzt wurde. Ohne Bestätigung wird nichts gespeichert.
struct EssenSchaetzungView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let day: DayKey
    let done: (Int) -> Void
    /// Mahlzeit aus dem Gespräch, die auf „Eintragen“ wartet.
    private let record: ChangeRecord?
    /// Ihr Zeitpunkt. Er bleibt, solange die Mahlzeit dieselbe ist.
    private let planned: (slot: MealSlot, date: Date)?
    @State private var slot: MealSlot
    /// Auf der Prüfseite selbst gewählt.
    @State private var time: Date?
    @State private var text = ""
    @State private var photo: EssenFoto?
    @State private var picked: PhotosPickerItem?
    @State private var request: SchaetzAnfrage?
    @State private var items: [EstimatedFood] = []
    @State private var dropped = 0
    @State private var isReviewing = false
    @State private var failure: CoachFehler?
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Notfall, Zyklus oder Messwert in der Beschreibung. Dann schätzt niemand, und die App antwortet selbst.
    @State private var urgent: Priority?
    /// Dafür hat die Person „Trotzdem schätzen“ gewählt. Ein geänderter Text wird wieder geprüft.
    @State private var cleared: String?
    /// Ein Mittel ist eingenommen, ohne erkannte gefährliche Menge: Die Nummern stehen dabei, gleich wie die Schätzung ausgeht.
    @State private var hint: String?
    @State private var cameraDenied = false
    @State private var showCamera = false
    @State private var showSettings = false
    @State private var isSaving = false
    @State private var sheet: SchaetzBlatt?
    @State private var server = ServerZugang.shared

    init(slot: MealSlot, day: DayKey, done: @escaping (Int) -> Void) {
        self.day = day
        self.done = done
        record = nil; planned = nil
        _slot = State(initialValue: slot)
    }

    init(checking record: ChangeRecord, meals: [MealEntry]) {
        let slot = meals.first?.slot ?? .snack
        day = meals.first.map { DayKey($0.date) } ?? .today
        done = { _ in }
        self.record = record
        planned = meals.first.map { ($0.slot, $0.date) }
        _slot = State(initialValue: slot)
        _items = State(initialValue: meals.map { EstimatedFood(food: $0.food, grams: $0.grams, source: Self.source($0.food)) })
        _isReviewing = State(initialValue: true)
    }

    private static func source(_ food: Food) -> EstimatedFood.Source {
        if food.origin == .own || food.origin == .recipe { return .own }
        return food.brand == EstimateCheck.label ? .estimate : .basic
    }

    private var provider: AppSettings.CoachProvider { model.coach }
    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isWorking: Bool { request != nil }

    var body: some View {
        NavigationStack {
            content
                // Außerhalb von `content`: Sie steht bei Eingabe, Schätzung, Prüfung und jedem Fehler da.
                .untenFest { Notrufzeile.meal }
                .umbruchwache()
                .navigationTitle(!isReviewing ? "Essen schätzen" : isEstimated ? "Schätzung" : "Zutaten")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { barItems }
                .navigationDestination(isPresented: $showSettings) { CoachEinstellungenView() }
        }
        .task(id: request) { await estimate() }
        .task(id: picked) { await loadPicked() }
        .task(id: failure?.resetsAt) { await waitForEnd() }
        .sheet(item: $sheet) { destination($0) }
        .fullScreenCover(isPresented: $showCamera) {
            EssenFotoKamera { image in
                showCamera = false
                if let image { take(EssenFoto(photo: image)) }
            }
            .ignoresSafeArea()
        }
        .interactiveDismissDisabled(isWorking || isSaving || !items.isEmpty)
    }

    @ToolbarContentBuilder private var barItems: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { leaveButton }
        if isReviewing {
            ToolbarItem(placement: .confirmationAction) { Button("Eintragen") { add() }.disabled(!canAdd) }
        }
    }

    /// In sehr großer Schrift ein Zeichen, sonst bleibt vom Titel dazwischen nichts übrig.
    @ViewBuilder private var leaveButton: some View {
        let isLarge = typeSize.isAccessibilitySize
        if isReviewing, record == nil {
            if isLarge { Button("Zurück", systemImage: "chevron.left") { isReviewing = false } } else { Button("Zurück") { isReviewing = false } }
        } else {
            if isLarge { Button("Abbrechen", systemImage: "xmark") { dismiss() } } else { Button("Abbrechen") { dismiss() } }
        }
    }

    @ViewBuilder private var content: some View {
        if isReviewing { review } else if let urgent { help(urgent) } else if isWorking { working } else { entrance }
    }

    @ViewBuilder private func destination(_ sheet: SchaetzBlatt) -> some View {
        switch sheet {
        case .search: EssenEintragenView(title: items.isEmpty ? "Essen suchen" : "Zutat hinzufügen") { food, grams in take(food, grams: grams) }
        case .barcode:
            EssenBarcodeView { food in
                take(food, grams: food.servingGrams ?? 100)
                self.sheet = nil
            }
        case .own:
            EssenEigenesView(name: trimmed.count <= 40 ? trimmed : "") { food in
                model.saveFood(food)
                take(food, grams: food.servingGrams ?? 100)
            }
        case .setup: ClaudeEinrichtung { failure = nil }
        case .edit(let item): EssenEigenesView(food: item.food, title: "Nährwerte") { changed in replace(item.id, with: changed) }
        }
    }

    /// Von Hand gewählt. Danach steht es auf der Prüfseite.
    private func take(_ food: Food, grams: Double) {
        items.append(EstimatedFood(food: food, grams: grams, source: .own))
        failure = nil; isReviewing = true
    }

    // MARK: Notfall

    private func help(_ priority: Priority) -> some View {
        let isHeld = priority == .report, answer = isHeld ? RegelCoach.held(provider) : RegelCoach.answer(priority).text
        return page {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                if isHeld { hintBlock } else { Notrufblock(note: nil, calls: HelpLine.offered(note: nil, ownAnswer: answer), main: RegelCoach.mainLines(priority, for: trimmed, model: model)) }
                AntwortText(answer)
                if isHeld { Button(ganz: "Trotzdem schätzen") { cleared = trimmed; start() }.buttonStyle(.main(Theme.food)) }
                Knopfkarte([("Beschreibung ändern", { urgent = nil }), ("Von Hand eintragen", addByHand)])
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var hintBlock: some View {
        if let hint { Notrufblock(note: hint, calls: HelpLine.offered(note: hint, ownAnswer: nil)) }
    }
    @ViewBuilder private var hintSection: some View {
        if hint != nil { Section { hintBlock }.listRowBackground(Theme.card) }
    }

    private func addByHand() { urgent = nil; isReviewing = true; sheet = .search }

    // MARK: Eingabe

    /// Zeigt das Formular. Fehlt dafür etwas, bleiben Suche, Barcode und Handeingabe.
    @ViewBuilder private var entrance: some View {
        switch provider {
        case .rules: byHand("Lichtstand schätzt Mengen und Nährwerte nur mit einem Sprachmodell. So trägst du dein Essen selbst ein:", "Sprachmodell wählen") { showSettings = true }
        case .onDevice:
            if let reason = GeraeteCoach.unavailableReason { byHand(reason, "Assistent einstellen") { showSettings = true } } else { form }
        case .claude:
            if server.isReady { form }
            else if !server.hasConsent { byHand("Zum Schätzen gehen deine Beschreibung und dein Foto an Claude. Dafür fehlt deine Zustimmung.", "Claude einrichten") { sheet = .setup } }
            else { byHand("Deine Anmeldung bei Claude fehlt oder ist abgelaufen. Mit einem Einladungscode geht es weiter.", server.codeTitle, isMain: true) { sheet = .setup } }
        }
    }

    /// `isMain`: Der Knopf ist der nächste Schritt und steht als Hauptknopf gleich unter dem Satz.
    private func byHand(_ text: String, _ action: String, isMain: Bool = false, open: @escaping () -> Void) -> some View {
        page {
            VStack(spacing: Theme.Space.l) {
                hintBlock
                Text.ganz(text).font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                if isMain { Button(ganz: action, action: open).buttonStyle(.main(Theme.food)) }
                if !items.isEmpty {
                    if isMain { Knopfkarte([("Zurück zu deinen Zutaten", { isReviewing = true })]) } else { Button(ganz: "Zurück zu deinen Zutaten") { isReviewing = true }.buttonStyle(.main(Theme.food)) }
                }
                TagebuchRaster(columns: 2) {
                    Button { sheet = .search } label: { TagebuchKachel("Suchen", note: "Lebensmittel", symbol: "magnifyingglass", color: Theme.food) }
                    Button { sheet = .barcode } label: { TagebuchKachel("Barcode", note: "Scannen", symbol: "barcode.viewfinder", color: Theme.today) }
                    Button { sheet = .own } label: { TagebuchKachel("Von Hand", note: "Selbst anlegen", symbol: "square.and.pencil", color: Theme.accent) }
                }
                if !isMain { Knopfkarte([(action, open)]) }
            }
        }
    }

    private func page<Inner: View>(@ViewBuilder _ inner: () -> Inner) -> some View {
        ScrollView { inner().padding(Theme.Space.l) }.unterLeisteAusblenden().pageBackground(Theme.food, strength: 0.14)
    }

    private var form: some View {
        Form {
            hintSection
            if let failure { failureSection(failure) }
            if !items.isEmpty {
                Section { Button(ganz: "Zurück zur letzten Schätzung", systemImage: "arrow.uturn.forward") { isReviewing = true }.labelStyle(ZeichenUeberText()).formularZeile() }
                    .listRowBackground(Theme.card)
            }
            Section {
                TextField(leise: "Zum Beispiel: Brötchen mit Käse", text: $text, axis: .vertical)
                    .lineLimit(typeSize.isAccessibilitySize ? 4...8 : 3...8)      // sonst endet das Beispiel auf kleinen iPhones mit „…“
                    .onChange(of: text) { if text.count > ServerCall.longestDescription { text = String(text.prefix(ServerCall.longestDescription)) } }
                    .accessibilityLabel("Beschreibung")
                    .tippZeile()
            } header: {
                Text.ganz("Was hast du gegessen?")
            } footer: {
                Text.ganz("Mengen machen die Schätzung genauer.")
            }
            .listRowBackground(Theme.card)
            photoSection
            Section {
                if isPaused {
                    Button("Schätzen", systemImage: "sparkles") { start() }.disabled(trimmed.isEmpty && photo == nil || isLocked).formularZeile()
                } else {
                    Button("Schätzen", systemImage: "sparkles") { start() }
                        .buttonStyle(.main(Theme.food))
                        .disabled(trimmed.isEmpty && photo == nil || isLocked)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            } footer: {
                Text.ganz(provider == .claude
                    ? "Text und Foto gehen über unseren Server an Claude. Du prüfst alles, erst dann steht es im Tagebuch."
                    : "Apples Sprachmodell schätzt auf deinem iPhone. Du prüfst alles, erst dann steht es im Tagebuch.")
                    .padding(.bottom, Theme.Space.xl)
            }
            .listRowBackground(Theme.card)
        }
        // Mit dem großen Hinweis rückt alles enger zusammen, sonst läge „Schätzen“ halb im Übergang über der 112.
        .listSectionSpacing(hint == nil ? ListSectionSpacing.default : .compact)
        .contentMargins(.top, hint == nil ? nil : CGFloat(Theme.Space.s), for: .scrollContent)
        .unterLeisteAusblenden().lichtForm(Theme.food)
    }

    /// Kontingent leer oder Pause: Ein neuer Versuch bringt jetzt nichts, von Hand geht es weiter.
    private var isPaused: Bool { failure?.code.map { [.quotaUsed, .aiOff, .budgetUsed].contains($0) } ?? false }

    /// Ein neuer Versuch brächte sicher nur denselben Satz: Kontingent leer bis zu einem bekannten Zeitpunkt, oder ein Foto, obwohl für heute alle verbraucht sind.
    /// Klingt der Text nach einem Notfall oder etwas Geschütztem, bleibt der Knopf frei, denn das beantwortet die App selbst.
    private var isLocked: Bool {
        guard provider == .claude, let failure, failure.pause(at: Gespraeche.now) != nil || failure.code == .photoLimit && photo != nil else { return false }
        return RegelCoach.mealPriority(trimmed, isCleared: cleared == trimmed, model: model) == nil && (hint != nil || QuestionTopic.mealHint(trimmed) == nil)
    }

    /// Die Sperre endet auch bei offener Seite: Satz weg, Knopf frei.
    private func waitForEnd() async {
        guard let end = failure?.pause(at: Gespraeche.now) else { return }
        try? await Task.sleep(for: .seconds(end.timeIntervalSince(Gespraeche.now) + 1))
        if !Task.isCancelled { failure = nil }
    }

    @ViewBuilder private func failureSection(_ failure: CoachFehler) -> some View {
        Section {
            failureText(failure)
            ForEach(failure.remedies.indices, id: \.self) { index in
                switch failure.remedies[index] {
                case .retry: Button(ganz: "Nochmal versuchen") { start() }.disabled(trimmed.isEmpty && photo == nil).formularZeile()
                case .signIn: Button(ganz: server.codeTitle) { sheet = .setup }.formularZeile()
                case .settings: Button(ganz: "Assistent einstellen") { showSettings = true }.formularZeile()
                case .newChat, .withoutClaude, .describe, .byHand: EmptyView()      // „Von Hand eintragen“ steht immer darunter, das Textfeld auch
                }
            }
            if !isPaused { Button(ganz: "Von Hand eintragen", action: addByHand).formularZeile() }
        }
        .listRowBackground(Theme.card)
        if isPaused {
            Section { Button(ganz: "Von Hand eintragen", action: addByHand).buttonStyle(.main(Theme.food)).listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }
        }
    }

    /// Dasselbe Zeichen wie im Gespräch.
    private func failureText(_ failure: CoachFehler) -> some View {
        Label { Text.ganz(failure.message).foregroundStyle(Theme.text) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.attention) }.labelStyle(ZeichenUeberText())
    }

    /// Fotos wertet nur Claude aus. Ist es nicht gewählt, steht davon nichts da.
    @ViewBuilder private var photoSection: some View {
        if provider == .claude {
            Section {
                if let photo { preview(photo) }
                if EssenFotoKamera.isAvailable {
                    Button(ganz: "Foto aufnehmen", systemImage: "camera") { openCamera() }.labelStyle(ZeichenUeberText()).formularZeile()
                }
                if cameraDenied {
                    Text.ganz("Lichtstand darf die Kamera nicht benutzen. Erlaube sie in den iPhone-Einstellungen oder wähle ein Foto aus.").foregroundStyle(Theme.textSoft)
                    Button(ganz: "Einstellungen öffnen") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .formularZeile()
                }
                PhotosPicker(selection: $picked, matching: .images) { Label(ganz: "Foto auswählen", systemImage: "photo") }.labelStyle(ZeichenUeberText()).formularZeile()
            } header: {
                Text("Foto")
            } footer: {
                Text.ganz("Lichtstand verkleinert das Foto, entfernt Ort und Datum und speichert es nicht. Achte darauf, was sonst zu sehen ist.")
            }
            .listRowBackground(Theme.card)
        }
    }

    @ViewBuilder private func preview(_ photo: EssenFoto) -> some View {
        Image(uiImage: photo.image)
            .resizable()
            .scaledToFit()
            .frame(maxWidth: .infinity, maxHeight: 220)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.small))
            .accessibilityLabel("Dein Foto")
        Button(ganz: "Foto entfernen", systemImage: "trash", role: .destructive) { self.photo = nil }.labelStyle(ZeichenUeberText()).foregroundStyle(Theme.alert).tint(Theme.alert).formularZeile()
    }

    private func openCamera() {
        Task {
            let allowed = await EssenFotoKamera.isAllowed()
            cameraDenied = !allowed
            showCamera = allowed
        }
    }

    private func loadPicked() async {
        guard let picked else { return }
        let data = try? await picked.loadTransferable(type: Data.self)
        guard !Task.isCancelled else { return }
        let small = await Task.detached(priority: .userInitiated) { data.flatMap { EssenFoto(data: $0) } }.value
        guard !Task.isCancelled else { return }
        take(small)
        self.picked = nil      // damit dasselbe Foto noch einmal gewählt werden kann
    }

    private func take(_ new: EssenFoto?) {
        photo = new
        failure = new == nil ? CoachFehler(message: "Das Foto ließ sich nicht lesen. Nimm ein anderes.", remedy: nil) : nil
    }

    // MARK: Schätzen

    private var working: some View {
        VStack(spacing: Theme.Space.l) {
            hintBlock.padding(.horizontal, Theme.Space.l)
            ProgressView(ganz: "Schätzung läuft")
            Knopfkarte([("Zurück zur Beschreibung", { request = nil })]).padding(.horizontal, Theme.Space.l)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .pageBackground(Theme.food, strength: 0.14)
    }

    /// Der einzige Weg zu einer Schätzung: erst die Prüfung auf Notfall, Zyklus und Laborwerte, dann das Modell, auch das auf dem iPhone.
    private func start() {
        failure = nil
        urgent = RegelCoach.mealPriority(trimmed, isCleared: cleared == trimmed, model: model); hint = QuestionTopic.mealHint(trimmed)
        guard urgent == nil else { return }
        request = SchaetzAnfrage(text: trimmed, jpeg: provider == .claude ? photo?.jpeg : nil)
    }

    private func estimate() async {
        guard let request else { return }
        do {
            let raw: MealEstimate
            if provider == .claude { raw = try await askClaude(request) }
            else if request.text.isEmpty { throw CoachFehler(message: "Beschreib zuerst dein Essen.", remedy: nil) }
            else { raw = try await GeraeteCoach.estimate(request.text) }
            guard !Task.isCancelled else { return }
            show(raw, hadPhoto: request.jpeg != nil)
        } catch {
            guard !Task.isCancelled else { return }
            if !(error is CancellationError) { failure = Self.readable(error) }
            // Wie bei „kein Essen“: Was ein Modell nicht schätzen will, hat vielleicht jemand geschluckt.
            if Self.isRefusal(error) { hint = QuestionTopic.helpNote(afterRefusal: hint) }
        }
        self.request = nil
    }

    private func askClaude(_ request: SchaetzAnfrage) async throws -> MealEstimate {
        let photo = request.jpeg.flatMap(OutgoingPhoto.init)
        if request.jpeg != nil, photo == nil { throw CoachFehler(message: "Dieses Foto lässt sich nicht senden. Nimm ein anderes.", remedy: nil) }
        guard let session = server.session, let call = ServerCall.meal(request.text, photo: photo) else { throw ServerProblem(.unavailable) }
        let answer = try await MealServer.estimate(call, on: session)
        server.note(answer.quota)
        return answer.estimate
    }

    private func show(_ raw: MealEstimate, hadPhoto: Bool) {
        let result = EstimateCheck.review(raw, own: ownFoods)
        guard raw.isFood else {
            // Wer etwas beschreibt, das kein Essen ist, hat vielleicht genau das geschluckt.
            hint = QuestionTopic.helpNote(afterRefusal: hint)
            failure = CoachFehler(message: hadPhoto ? "Auf dem Foto ist kein Essen zu erkennen. Nimm ein anderes oder beschreib dein Essen."
                : "In der Beschreibung kommt kein Essen vor. Nenne, was du gegessen oder getrunken hast.", remedy: nil)
            return
        }
        guard !result.items.isEmpty else {
            failure = CoachFehler(message: "Es ließ sich nichts Brauchbares schätzen. Beschreib dein Essen genauer.", remedy: nil)
            return
        }
        items = result.items
        dropped = result.dropped
        isReviewing = true
    }

    /// Eigene Lebensmittel und Gerichte, deren Werte vor jeder Schätzung gehen.
    private var ownFoods: [Food] { model.data.foods.filter { $0.origin == .own } + model.data.recipes.compactMap(\.food) }

    private static func isRefusal(_ error: Error) -> Bool { (error as? ServerProblem)?.code == .refused || (error as? CoachFehler) == .declined }

    private static func readable(_ error: Error) -> CoachFehler {
        if let problem = error as? ServerProblem {
            if problem.code == .unauthorized { Task { await ServerZugang.shared.refreshAccess() } }
            switch problem.code {
            case .refused: return CoachFehler(message: "Claude schätzt diese Mahlzeit nicht. Beschreib sie anders.", remedy: nil)
            case .invalidRequest, .conversationTooLong: return CoachFehler(message: "Diese Anfrage ging nicht durch. Kürze die Beschreibung oder nimm ein anderes Foto.", remedy: nil)
            case .blocked: return CoachFehler(message: "Dein Zugang ist gesperrt. Trag dein Essen von Hand ein.", remedy: nil)
            default: return CoachFehler(problem)
            }
        }
        guard let problem = error as? CoachFehler else { return CoachFehler(message: error.localizedDescription, remedy: .retry) }
        return problem == .declined ? CoachFehler(message: "Das Sprachmodell hat diese Schätzung abgelehnt. Beschreib dein Essen anders.", remedy: nil) : problem
    }

    // MARK: Prüfen

    private var canAdd: Bool { !items.isEmpty && items.allSatisfy { $0.grams > 0 } && !isSaving }
    private var isEstimated: Bool { items.contains { $0.source == .estimate } }
    private var total: Nutrients { items.reduce(Nutrients()) { $0 + $1.food.per100g * ($1.grams / 100) } }

    private var review: some View {
        Form {
            hintSection
            // Am alten Tag gleich oben: Der Satz unten steht oft außer Sicht.
            if day != model.day { Section { notice("Eintrag für \(TagebuchDatum.inSentence(day, today: model.day))", "calendar") }.listRowBackground(Theme.card) }
            if !isSaving, let text = changed ?? alreadyEaten {
                Section { notice(text, "info.circle") }.listRowBackground(Theme.card)
            }
            if let failure {
                Section { failureText(failure) }.listRowBackground(Theme.card)
            }
            Section {
                ForEach($items) { $item in
                    EssenZutatZeile(food: item.food, note: Self.note(item), grams: $item.grams) {
                        Button(ganz: "Nährwerte ändern", systemImage: "pencil") { sheet = .edit(item) }
                        Button("Entfernen", systemImage: "trash", role: .destructive) { remove(item.id) }
                    }
                    .id("\(item.id)-\(item.food.id)")
                }
                if items.isEmpty { Text.ganz("Noch keine Zutaten.").foregroundStyle(Theme.textSoft) }
                Button(ganz: "Zutat hinzufügen", systemImage: "plus") { sheet = .search }.labelStyle(ZeichenUeberText()).formularZeile()
            } footer: {
                if isEstimated || dropped > 0 { Text.ganz(reviewNote) }
            }
            .listRowBackground(Theme.card)
            Section("Zusammen") { EssenWerteListe(values: total) }.listRowBackground(Theme.card)
            Section {
                MenueFeld(title: "Mahlzeit", selection: $slot, options: MealSlot.allCases.map { ($0, $0.name) })
                DatePicker("Uhrzeit", selection: Binding(get: { date }, set: { time = $0 }), in: day.start()...latest, displayedComponents: .hourAndMinute).foregroundStyle(Theme.text).tint(Theme.accent).formularZeile()
            } footer: {
                // Ohne Uhrzeit, die steht direkt darüber. Am Rollende steht die Zeile über dem Übergang zur 112, nicht darin.
                Text.ganz("Eintrag für \(TagebuchDatum.inSentence(day, today: model.day))").padding(.bottom, Theme.Space.xl)
            }
            .listRowBackground(Theme.card)
        }
        .unterLeisteAusblenden().lichtForm(Theme.food)
    }

    private func notice(_ text: String, _ symbol: String) -> some View {
        Label { Text.ganz(text).foregroundStyle(Theme.text) } icon: { Image(systemName: symbol).foregroundStyle(Theme.attention) }.labelStyle(ZeichenUeberText())
    }

    private var standing: BasketStanding {
        guard let record, let planned else { return .decided }
        return model.actions.standing(of: record, slot: planned.slot, date: planned.date)
    }
    /// Was sich im Gespräch getan hat, während diese Seite offen war. Die Mengen hier bleiben, wie die Person sie berichtigt hat.
    private var changed: String? {
        switch standing {
        case .waiting(let now) where now.id != record?.id: "Claude hat inzwischen andere Mengen geschätzt. Eingetragen wird, was hier steht."
        case .gone: "Im Gespräch liegt diese Mahlzeit nicht mehr im Korb. „Eintragen“ trägt trotzdem ein, was hier steht."
        case .waiting, .decided: nil
        }
    }

    /// „Doch zwei Brötchen“ nach dem Eintragen legt die Mahlzeit noch einmal ganz in den Korb. Snacks gibt es mehrere am Tag.
    private var alreadyEaten: String? {
        guard standing != .decided, slot != .snack, model.meals(on: day).contains(where: { $0.slot == slot }) else { return nil }
        return "Unter „\(slot.name)“ steht \(TagebuchDatum.inSentence(day, today: model.day)) schon etwas im Tagebuch. Was hier steht, kommt dazu."
    }

    private var reviewNote: String {
        let base = "Schätzungen können deutlich danebenliegen. Prüfe vor allem die Mengen."
        if dropped == 0 { return base }
        return base + (dropped == 1 ? " Eine Zutat fehlt, weil ihre Werte nicht stimmen konnten oder die Liste zu lang war."
            : " \(dropped) Zutaten fehlen, weil ihre Werte nicht stimmen konnten oder die Liste zu lang war.")
    }

    private static func note(_ item: EstimatedFood) -> String {
        switch item.source {
        case .own: item.food.origin == .own ? "Nährwerte aus deinen Lebensmitteln" : item.food.origin == .recipe ? "Nährwerte aus deinem Gericht" : "Von dir hinzugefügt"
        case .basic: "Nährwerte aus der Grundliste"
        case .estimate: "Nährwerte geschätzt"
        case .edited: "Nährwerte von dir geändert"
        }
    }

    private func remove(_ id: UUID) { items.removeAll { $0.id == id } }

    private func replace(_ id: UUID, with food: Food) {
        if let index = items.firstIndex(where: { $0.id == id }) { items[index].replace(with: food) }
    }

    /// Eine selbst gewählte Uhrzeit bleibt. Sonst bekommt, wer eine andere Mahlzeit wählt, deren übliche Zeit.
    private var date: Date { time ?? planned.flatMap { $0.slot == slot ? $0.date : nil } ?? TagebuchDatum.moment(on: day, hour: TagebuchDatum.hour(for: slot)) }

    /// Bis jetzt, an einem früheren Tag bis 23:59 Uhr. Nennt das Gespräch schon eine spätere Zeit, bleibt sie wählbar, auch nachdem jemand eine frühere gewählt hat.
    private var latest: Date {
        let now = min(Date(), day.adding(1).start().addingTimeInterval(-60))
        return max(date, planned?.date ?? now, now)
    }

    private func add() {
        let date = self.date, meals = items.map { MealEntry(date: date, slot: slot, food: $0.food, grams: $0.grams) }
        guard let record else {
            for meal in meals { model.addMeal(meal) }
            done(meals.count)
            dismiss()
            return
        }
        isSaving = true; failure = nil
        Task {
            defer { isSaving = false }
            var waiting = record
            switch standing {
            case .waiting(let now): waiting = now
            case .gone:
                for meal in meals { model.addMeal(meal) }
                dismiss()
                return
            case .decided: break      // `accept` sagt, warum es nicht geht
            }
            if case .failed(let text, _) = await model.actions.accept(waiting.id, meals: meals) { failure = CoachFehler(message: text, remedy: nil); return }
            Gespraeche.shared.noted(.accepted, waiting, model)
            dismiss()
        }
    }
}

/// Weitere Wege als Kartenzeilen, wie die Knöpfe in den Formularen der App.
private struct Knopfkarte: View {
    let rows: [(title: String, action: @MainActor () -> Void)]
    init(_ rows: [(title: String, action: @MainActor () -> Void)]) { self.rows = rows }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { index in
                if index > 0 { Divider().overlay(Theme.line).padding(.horizontal, Theme.Space.l) }
                Button(action: rows[index].action) {
                    Text.ganz(rows[index].title).foregroundStyle(Theme.accent).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, Theme.Space.s).frame(maxWidth: .infinity, minHeight: 52, alignment: .leading).padding(.horizontal, Theme.Space.l).contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .background(Theme.card, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
    }
}
