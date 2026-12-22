import LichtstandHealth
import LichtstandKit
import LichtstandUI
import SwiftUI
import UIKit

struct EinstellungenView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    init() {}

    var body: some View {
        NavigationStack {
            Form {
                personal
                NachrichtenAbschnitt()
                WetterAbschnitt()
                DatenAbschnitt()
                about
            }
            .lichtForm()
            .navigationTitle("Einstellungen").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } } }
        }
    }

    private var personal: some View {
        Section {
            NavigationLink { ProfilView() } label: { zeile("Profil", "person.crop.circle", profileText) }
            NavigationLink { HealthEinstellungenView() } label: { zeile("Apple Health", "heart.text.square", healthText) }
            NavigationLink { CoachEinstellungenView() } label: { zeile("Coach", "bubble.left.and.text.bubble.right", model.data.settings.coach.coachName) }
        }
        .listRowBackground(Theme.card)
    }

    private var about: some View {
        Section {
            NavigationLink { RechnungView() } label: { Label("Wie wird gerechnet?", systemImage: "function") }
            NavigationLink { QuellenView() } label: { Label("Datenquellen und Lizenzen", systemImage: "doc.text") }
            LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")
        } header: { Text("Über Lichtstand") } footer: {
            Text("Lichtstand ist kein Medizinprodukt. Die Werte ersetzen keine ärztliche Untersuchung.")
        }
        .listRowBackground(Theme.card)
    }

    private func zeile(_ title: String, _ symbol: String, _ detail: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Theme.text)
                Text(detail).font(.footnote).foregroundStyle(Theme.textSoft)
            }
        } icon: { Image(systemName: symbol) }
        .accessibilityElement(children: .combine)
    }

    private var profileText: String {
        let profile = model.data.profile
        if let age = profile.age() { return (profile.name.isEmpty ? "" : profile.name + ", ") + "\(Int(age)) Jahre" }
        return "Geburtsdatum fehlt"
    }

    private var healthText: String {
        if model.data.settings.demoMode { return "Pausiert, Demo-Modus ist an" }
        if model.needsHealthAccess { return "Noch nicht verbunden" }
        if case .failed = model.phase { return "Letztes Laden fehlgeschlagen" }
        return model.lastRefresh.map { "Aktualisiert um \(Format.time($0)) Uhr" } ?? "Noch nicht geladen"
    }
}

// MARK: Benachrichtigungen

private struct NachrichtenAbschnitt: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var isDenied = false

    var body: some View {
        Section {
            Toggle("Morgenbericht", isOn: binding(\.notifyMorning))
            Toggle("Zeit fürs Bett", isOn: binding(\.notifyBedtime))
            if isDenied {
                Text("Mitteilungen sind für Lichtstand ausgeschaltet.").font(.footnote).foregroundStyle(Theme.attention)
                Button("iPhone-Einstellungen öffnen") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }
            }
        } header: { Text("Mitteilungen") }
        .listRowBackground(Theme.card)
    }

    private func binding(_ path: WritableKeyPath<AppSettings, Bool>) -> Binding<Bool> {
        Binding(get: { model.data.settings[keyPath: path] }, set: { isOn in Task { await set(path, isOn) } })
    }

    private func set(_ path: WritableKeyPath<AppSettings, Bool>, _ isOn: Bool) async {
        if isOn {
            guard await Reminders.requestPermission() else { isDenied = true; return }
        }
        isDenied = false
        model.update(\.settings, recompute: false) { $0[keyPath: path] = isOn }
        await Reminders.reschedule(settings: model.data.settings, today: model.today)
    }
}

// MARK: Wetter

private struct WetterAbschnitt: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            Toggle("Wetter anzeigen", isOn: Binding(get: { model.data.settings.weatherEnabled }, set: { isOn in
                model.update(\.settings, recompute: false) { $0.weatherEnabled = isOn }
                if isOn { Task { await WeatherService.shared.refresh() } }
            }))
        } header: { Text("Wetter") } footer: {
            Text("Dafür schickt Lichtstand deinen ungefähren Standort an Open-Meteo. Gesundheitswerte sind nicht dabei.")
        }
        .listRowBackground(Theme.card)
    }
}

// MARK: Daten

private struct DatenAbschnitt: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @AppStorage(ClaudeCoach.consentKey) private var hasConsent = false
    @State private var includesHealth = false
    @State private var isPreparing = false
    @State private var document: JSONDokument?
    @State private var isExporting = false
    @State private var asksToErase = false
    @State private var message: String?

    var body: some View {
        Section {
            Toggle("Demo-Modus", isOn: Binding(get: { model.data.settings.demoMode }, set: switchDemo))
        } footer: {
            Text("Zeigt Beispieldaten. Deine eigenen Einträge bleiben gespeichert und sind nach dem Ausschalten wieder da. Was du im Demo-Modus einträgst, wird nicht behalten.")
        }
        .listRowBackground(Theme.card)

        Section {
            Toggle("Mit Tageswerten aus Apple Health", isOn: $includesHealth)
            Button(action: export) { HStack { Text("Daten als JSON sichern"); Spacer(); if isPreparing { ProgressView() } } }
                .disabled(isPreparing || model.data.settings.demoMode)
                .fileExporter(isPresented: $isExporting, document: document, contentType: .json, defaultFilename: "Lichtstand-\(DayKey.today)") { result in
                    document = nil
                    switch result {
                    case .success: message = "Die Datei ist gesichert."
                    case .failure(let error): message = "Sichern fehlgeschlagen: \(error.localizedDescription)"
                    }
                }
            if let message { Text(message).font(.footnote).foregroundStyle(Theme.textSoft) }
        } header: { Text("Export") } footer: {
            Text(model.data.settings.demoMode ? "Im Demo-Modus gibt es nichts Eigenes zu sichern." : "Enthält Profil, Tagebuch, Mahlzeiten, Trainings und Pläne. Die Datei ist nicht verschlüsselt. Dein Claude-Schlüssel ist nie dabei.")
        }
        .listRowBackground(Theme.card)

        Section {
            Button("Alle eigenen Daten löschen", role: .destructive) { asksToErase = true }
                .alert("Alle eigenen Daten löschen?", isPresented: $asksToErase) {
                    Button("Löschen", role: .destructive, action: erase)
                    Button("Abbrechen", role: .cancel) { asksToErase = false }
                } message: { Text("Profil, Tagebuch, Mahlzeiten, Trainings, Pläne und Einstellungen gehen verloren. Das lässt sich nicht rückgängig machen.") }
        } footer: {
            Text("Löscht alles, was Lichtstand gespeichert hat, auch den Claude-Schlüssel. Was in Apple Health steht, bleibt dort.")
        }
        .listRowBackground(Theme.card)
    }

    private func switchDemo(_ isOn: Bool) {
        router.sheet = nil   // Die App lädt neu, dahinter baut sich alles neu auf.
        let app = model
        Task {
            await app.setDemoMode(isOn)
            await Reminders.reschedule(settings: app.data.settings, today: app.today)
        }
    }

    private func export() {
        isPreparing = true; message = nil
        let package = ExportPaket(model.data, records: includesHealth ? model.records : nil)
        Task {
            defer { isPreparing = false }
            do {
                let data = try await Task.detached(priority: .userInitiated) { try package.json() }.value
                document = JSONDokument(data: data); isExporting = true
            } catch { message = "Export fehlgeschlagen: \(error.localizedDescription)" }
        }
    }

    private func erase() {
        let app = model
        do { try SchluesselTresor.delete() } catch { message = error.localizedDescription; return }
        hasConsent = false
        CoachGespraech.shared.reset()
        router.sheet = nil; router.section = .heute
        Reminders.cancelAll()
        Task { await app.eraseAll() }
    }
}
