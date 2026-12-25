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

/// Essen beschreiben oder fotografieren, Schätzung prüfen, eintragen. Ohne Bestätigung wird nichts gespeichert.
struct EssenSchaetzungView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @AppStorage(ClaudeCoach.mealConsentKey) private var hasConsent = false
    let day: DayKey
    let done: (Int) -> Void
    @State private var slot: MealSlot
    @State private var text = ""
    @State private var photo: EssenFoto?
    @State private var picked: PhotosPickerItem?
    @State private var request: SchaetzAnfrage?
    @State private var items: [EstimatedFood] = []
    @State private var dropped = 0
    @State private var isReviewing = false
    @State private var failure: CoachFehler?
    @State private var hasKey = false
    @State private var cameraDenied = false
    @State private var showCamera = false
    @State private var showSettings = false
    @State private var showSearch = false
    @State private var edited: EstimatedFood?

    init(slot: MealSlot, day: DayKey, done: @escaping (Int) -> Void) {
        self.day = day
        self.done = done
        _slot = State(initialValue: slot)
    }

    private var provider: AppSettings.CoachProvider { model.data.settings.coach }
    private var claude: ClaudeModell { .find(model.data.settings.claudeModel) }
    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isWorking: Bool { request != nil }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(isReviewing ? "Schätzung" : "Essen schätzen")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { barItems }
                .navigationDestination(isPresented: $showSettings) { CoachEinstellungenView() }
        }
        .onAppear { refreshKey() }
        .onChange(of: showSettings) { refreshKey() }
        .task(id: request) { await estimate() }
        .task(id: picked) { await loadPicked() }
        .sheet(isPresented: $showSearch) {
            EssenEintragenView(ingredient: { food, grams in
                items.append(EstimatedFood(food: food, grams: grams, source: .own))
            })
        }
        .sheet(item: $edited) { item in
            EssenEigenesView(food: item.food, title: "Nährwerte") { changed in replace(item.id, with: changed) }
        }
        .fullScreenCover(isPresented: $showCamera) {
            EssenFotoKamera { image in
                showCamera = false
                if let image { take(EssenFoto(photo: image)) }
            }
            .ignoresSafeArea()
        }
        .interactiveDismissDisabled(isWorking || !items.isEmpty)
    }

    @ToolbarContentBuilder private var barItems: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            if isReviewing { Button("Zurück") { isReviewing = false } } else { Button("Abbrechen") { dismiss() } }
        }
        if isReviewing {
            ToolbarItem(placement: .confirmationAction) { Button("Eintragen") { add() }.disabled(!canAdd) }
        }
    }

    @ViewBuilder private var content: some View {
        if isReviewing { review } else if isWorking { working } else { entrance }
    }

    private func refreshKey() { hasKey = SchluesselTresor.read() != nil }

    // MARK: Eingabe

    /// Zeigt das Formular oder, was dafür noch fehlt.
    @ViewBuilder private var entrance: some View {
        switch provider {
        case .rules:
            blocked("text.bubble", "Dafür braucht es ein Sprachmodell",
                    "Wähle in den Einstellungen des Assistenten „Auf dem iPhone“ für Beschreibungen oder „Claude“ für Beschreibungen und Fotos.", "Assistent einstellen")
        case .onDevice:
            if let reason = GeraeteCoach.unavailableReason { blocked("iphone.slash", "Modell nicht verfügbar", reason, "Anderen Anbieter wählen") } else { form }
        case .claude:
            if !hasKey {
                blocked("key", "Claude-Schlüssel fehlt", "Für Schätzungen von Claude brauchst du einen eigenen Schlüssel von Anthropic.", "Schlüssel eintragen")
            } else if !hasConsent {
                page { EssenZustimmung(model: claude, accept: { hasConsent = true }, decline: { showSettings = true }) }
            } else { form }
        }
    }

    private func blocked(_ symbol: String, _ title: String, _ text: String, _ action: String) -> some View {
        page { EmptyNote(symbol: symbol, title: title, text: text, actionTitle: action) { showSettings = true } }
    }

    private func page<Inner: View>(@ViewBuilder _ inner: () -> Inner) -> some View {
        ScrollView { inner().padding(Theme.Space.l) }.pageBackground(Theme.food, strength: 0.14)
    }

    private var form: some View {
        Form {
            if let failure { failureSection(failure) }
            if !items.isEmpty {
                Section { Button("Zurück zur letzten Schätzung", systemImage: "arrow.uturn.forward") { isReviewing = true }.formularZeile() }
                    .listRowBackground(Theme.card)
            }
            Section {
                TextField(leise: "Zum Beispiel: zwei Brötchen mit Käse und ein Ei", text: $text, axis: .vertical)
                    .lineLimit(3...8)
                    .onChange(of: text) { if text.count > EssensFrage.maximumLength { text = String(text.prefix(EssensFrage.maximumLength)) } }
                    .accessibilityLabel("Beschreibung")
            } header: {
                Text("Was hast du gegessen?")
            } footer: {
                Text("Mengen machen die Schätzung genauer.")
            }
            .listRowBackground(Theme.card)
            photoSection
            Section {
                Button("Schätzen", systemImage: "sparkles") { start() }
                    .buttonStyle(.main(Theme.food))
                    .disabled(trimmed.isEmpty && photo == nil)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            } footer: {
                Text(provider == .claude
                    ? "\(claude.name) schätzt über das Internet, die Kosten rechnet Anthropic über deinen Schlüssel ab. Du prüfst das Ergebnis, bevor etwas eingetragen wird."
                    : "Apples Modell schätzt auf deinem iPhone, nichts wird übertragen. Du prüfst das Ergebnis, bevor etwas eingetragen wird.")
            }
            .listRowBackground(Theme.card)
            if provider == .claude {
                Section {
                    Button("Zustimmung zurücknehmen", role: .destructive) { hasConsent = false }.formularZeile()
                } footer: {
                    Text("Danach sendet Lichtstand keine Beschreibungen und Fotos mehr an Anthropic, bis du wieder zustimmst.")
                }
                .listRowBackground(Theme.card)
            }
        }
        .lichtForm(Theme.food)
    }

    private func failureSection(_ failure: CoachFehler) -> some View {
        Section {
            Label(failure.message, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.text)
            switch failure.remedy {
            case .retry: Button("Erneut versuchen") { start() }.disabled(trimmed.isEmpty && photo == nil).formularZeile()
            case .settings: Button("Assistent einstellen") { showSettings = true }.formularZeile()
            case .none: EmptyView()
            }
        }
        .listRowBackground(Theme.card)
    }

    @ViewBuilder private var photoSection: some View {
        Section {
            if provider != .claude {
                Text("Fotos kann nur Claude auswerten.").foregroundStyle(Theme.textSoft)
                Button("Assistent einstellen", systemImage: "slider.horizontal.3") { showSettings = true }.formularZeile()
            } else {
                if let photo { preview(photo) }
                if EssenFotoKamera.isAvailable {
                    Button("Foto aufnehmen", systemImage: "camera") { openCamera() }.formularZeile()
                }
                if cameraDenied {
                    Text("Lichtstand darf die Kamera nicht benutzen. Erlaube sie in den iPhone-Einstellungen oder wähle ein Foto aus.").foregroundStyle(Theme.textSoft)
                    Button("Einstellungen öffnen") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .formularZeile()
                }
                PhotosPicker(selection: $picked, matching: .images) { Label("Foto auswählen", systemImage: "photo") }.formularZeile()
            }
        } header: {
            Text("Foto")
        } footer: {
            if provider == .claude { Text("Lichtstand verkleinert das Foto, entfernt Ort und Aufnahmedaten und speichert es nicht.") }
        }
        .listRowBackground(Theme.card)
    }

    @ViewBuilder private func preview(_ photo: EssenFoto) -> some View {
        Image(uiImage: photo.image)
            .resizable()
            .scaledToFit()
            .frame(maxWidth: .infinity, maxHeight: 220)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.small))
            .accessibilityLabel("Dein Foto")
        Button("Foto entfernen", systemImage: "trash", role: .destructive) { self.photo = nil }.foregroundStyle(Theme.alert).tint(Theme.alert).formularZeile()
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
        failure = new == nil ? CoachFehler(message: "Das Foto ließ sich nicht lesen. Nimm ein anderes.", remedy: .none) : nil
    }

    // MARK: Schätzen

    private var working: some View {
        VStack(spacing: Theme.Space.l) {
            ProgressView("Schätzung läuft")
            Button("Schätzung abbrechen") { request = nil }.buttonStyle(TextButtonStyle()).font(.headline).foregroundStyle(Theme.text)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .pageBackground(Theme.food, strength: 0.14)
    }

    private func start() {
        failure = nil
        request = SchaetzAnfrage(text: trimmed, jpeg: provider == .claude ? photo?.jpeg : nil)
    }

    private func estimate() async {
        guard let request else { return }
        do {
            let raw: MealEstimate
            if provider == .claude { raw = try await ClaudeCoach.estimate(request.text, jpeg: request.jpeg, model: claude) }
            else if request.text.isEmpty { throw CoachFehler(message: "Beschreibe dein Essen. Fotos kann nur Claude auswerten.", remedy: .none) }
            else { raw = try await GeraeteCoach.estimate(request.text) }
            guard !Task.isCancelled else { return }
            show(raw, hadPhoto: request.jpeg != nil)
        } catch {
            guard !Task.isCancelled else { return }
            if !(error is CancellationError) { failure = Self.readable(error) }
        }
        self.request = nil
    }

    private func show(_ raw: MealEstimate, hadPhoto: Bool) {
        let result = EstimateCheck.review(raw, own: ownFoods)
        guard raw.isFood else {
            failure = CoachFehler(message: hadPhoto ? "Auf dem Foto ist kein Essen zu erkennen. Nimm ein anderes oder beschreibe die Mahlzeit."
                : "In der Beschreibung kommt kein Essen vor. Nenne, was du gegessen oder getrunken hast.", remedy: .none)
            return
        }
        guard !result.items.isEmpty else {
            failure = CoachFehler(message: "Es ließ sich nichts Brauchbares schätzen. Beschreibe die Mahlzeit genauer.", remedy: .none)
            return
        }
        items = result.items
        dropped = result.dropped
        isReviewing = true
    }

    /// Eigene Lebensmittel und Gerichte, deren Werte vor jeder Schätzung gehen.
    private var ownFoods: [Food] { model.data.foods.filter { $0.origin == .own } + model.data.recipes.compactMap(\.food) }

    private static func readable(_ error: Error) -> CoachFehler {
        guard let problem = error as? CoachFehler else { return CoachFehler(message: error.localizedDescription, remedy: .retry) }
        return problem == .declined ? CoachFehler(message: "Das Modell hat diese Schätzung abgelehnt. Beschreibe die Mahlzeit anders.", remedy: .none) : problem
    }

    // MARK: Prüfen

    private var canAdd: Bool { !items.isEmpty && items.allSatisfy { $0.grams > 0 } }
    private var total: Nutrients { items.reduce(Nutrients()) { $0 + $1.food.per100g * ($1.grams / 100) } }

    private var review: some View {
        Form {
            Section {
                ForEach($items) { $item in
                    EssenZutatZeile(food: item.food, note: Self.note(item), grams: $item.grams) {
                        Button("Nährwerte ändern", systemImage: "pencil") { edited = item }
                        Button("Entfernen", systemImage: "trash", role: .destructive) { remove(item.id) }
                    }
                    .id("\(item.id)-\(item.food.id)")
                }
                if items.isEmpty { Text("Keine Zutaten mehr übrig.").foregroundStyle(Theme.textSoft) }
                Button("Zutat hinzufügen", systemImage: "plus") { showSearch = true }.formularZeile()
            } footer: {
                Text(reviewNote)
            }
            .listRowBackground(Theme.card)
            Section("Zusammen") { EssenWerteListe(values: total) }.listRowBackground(Theme.card)
            Section {
                MenueFeld(title: "Mahlzeit", selection: $slot, options: MealSlot.allCases.map { ($0, $0.name) })
            } footer: {
                Text("Eintrag für \(TagebuchDatum.inSentence(day))")
            }
            .listRowBackground(Theme.card)
        }
        .lichtForm(Theme.food)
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

    private func add() {
        let date = TagebuchDatum.moment(on: day, hour: TagebuchDatum.hour(for: slot))
        for item in items { model.addMeal(MealEntry(date: date, slot: slot, food: item.food, grams: item.grams)) }
        done(items.count)
        dismiss()
    }
}

/// Aufklärung vor der ersten Übertragung einer Beschreibung oder eines Fotos.
private struct EssenZustimmung: View {
    let model: ClaudeModell, accept: () -> Void, decline: () -> Void

    private static let items = [
        "deine Beschreibung der Mahlzeit",
        "dein Foto, falls du eines aufnimmst oder auswählst, verkleinert und ohne Ort und Aufnahmedaten"
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Text("Essen an Anthropic senden?").font(.sectionTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Text("Damit Claude deine Mahlzeit schätzen kann, schickt Lichtstand bei jeder Schätzung diese Daten verschlüsselt an Anthropic (USA):").foregroundStyle(Theme.textSoft)
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                ForEach(Self.items, id: \.self) { item in
                    Label { Text(item) } icon: { Image(systemName: "arrow.up.right").foregroundStyle(Theme.accent) }
                }
            }
            .foregroundStyle(Theme.text)
            Text("Gesundheitswerte, Journal und Profil werden dabei nicht gesendet. Achte darauf, was sonst auf dem Foto zu sehen ist. Lichtstand speichert das Foto nicht. Anthropic kann Anfragen speichern, bei Opus 5.6 sind 30 Tage vorgeschrieben. Die Kosten rechnet Anthropic über deinen Schlüssel ab, eingestellt ist \(model.name). Du kannst die Zustimmung auf dieser Seite jederzeit zurücknehmen.")
                .foregroundStyle(Theme.textSoft)
            Link("Datenschutz bei Anthropic", destination: URL(string: "https://www.anthropic.com/legal/privacy")!).tint(Theme.accent)
            Button(action: accept) { Text("Zustimmen") }.buttonStyle(.main)
            Button(action: decline) { Text("Anderen Anbieter wählen").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textSoft).frame(maxWidth: .infinity) }.buttonStyle(TextButtonStyle())
        }
        .font(.subheadline).fixedSize(horizontal: false, vertical: true).glassCard(padding: Theme.Space.xl)
    }
}
