import LichtstandAktionen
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
                profile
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

    /// Große Karte mit Anfangsbuchstaben, führt zum Profil.
    private var profile: some View {
        Section {
            NavigationLink { ProfilView() } label: {
                HStack(spacing: Theme.Space.l) {
                    ZStack {
                        Circle().fill(LinearGradient(colors: Ramp.accent.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                        if initials.isEmpty { Image(systemName: "person.fill").font(.system(size: 26)) } else { Text.ganz(initials).font(.system(size: 23, weight: .semibold)) }
                    }
                    .foregroundStyle(Theme.onAccent).frame(width: 62, height: 62)
                    VStack(alignment: .leading, spacing: 2) {
                        Text.ganz(model.data.profile.name.isEmpty ? "Dein Profil" : model.data.profile.name).font(.title3.weight(.semibold)).foregroundStyle(Theme.text)
                        Text.ganz(profileText).font(.subheadline).foregroundStyle(Theme.textSoft)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, Theme.Space.s)
                .accessibilityElement(children: .ignore).accessibilityLabel("Profil, \(model.data.profile.name.isEmpty ? "" : model.data.profile.name + ", ")\(profileText)")
            }
        }
        .listRowBackground(Theme.card)
    }

    private var initials: String {
        model.data.profile.name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }

    private var personal: some View {
        Section {
            NavigationLink { HealthEinstellungenView() } label: { FarbLabel("Apple Health", "heart.fill", Theme.food, detail: healthText) }
            NavigationLink { CoachEinstellungenView() } label: { FarbLabel("Assistent", "bubble.left.and.text.bubble.right.fill", Theme.sleep, detail: model.coach.coachName) }
            if Abgleich.shared.isOffered {
                NavigationLink { EigeneKIView() } label: { FarbLabel("Deine eigene KI", "point.3.connected.trianglepath.dotted", Theme.accent, detail: Abgleich.shared.summary) }
            }
            NavigationLink { WeckerView() } label: { FarbLabel("Wecker", "alarm.fill", Theme.load, detail: model.wecker.display.settings(now: model.wecker.now(Date()))) }
            NavigationLink { KalenderView() } label: { FarbLabel("Kalender", "calendar.badge.clock", Theme.water, detail: KalenderView.summary(model)) }
            NavigationLink { ZyklusEinstellungenView() } label: { FarbLabel("Zyklus", "calendar", Theme.food, detail: model.data.settings.cycle.isOn ? "An" : "Aus") }
        }
        .listRowBackground(Theme.card)
    }

    private var about: some View {
        Section {
            NavigationLink { RechnungView() } label: { FarbLabel("Wie wird gerechnet?", "function", Theme.accent) }
            NavigationLink { QuellenView() } label: { FarbLabel("Datenquellen und Lizenzen", "doc.text.fill", Theme.textSoft) }
            LabeledContent { Text.ganz(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–") } label: { FarbLabel("Version", "info", Theme.textFaint) }
        } header: { Text.ganz("Über Lichtstand") } footer: {
            Text.ganz("Lichtstand ist kein Medizinprodukt. Die Werte ersetzen keine ärztliche Untersuchung.")
        }
        .listRowBackground(Theme.card)
    }

    private var profileText: String {
        let profile = model.data.profile
        return profile.age().map { "\(Int($0)) Jahre" } ?? "Geburtsdatum fehlt"
    }

    private var healthText: String {
        if model.data.settings.demoMode { return "Pausiert, Demo-Modus ist an" }
        if model.needsHealthAccess { return "Noch nicht verbunden" }
        if case .failed = model.phase { return "Letztes Laden fehlgeschlagen" }
        return model.lastRefresh.map { "Aktualisiert um \(Format.clock($0))" } ?? "Noch nicht geladen"
    }
}

/// Farbiges Kästchen mit Zeichen vor einer Zeile.
struct FarbSymbol: View {
    let symbol: String, color: Color
    var body: some View {
        Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.onAccent)
            .frame(width: 30, height: 30).background(color, in: .rect(cornerRadius: 8, style: .continuous)).accessibilityHidden(true)
    }
}

/// Zeilentitel mit farbigem Kästchen davor, auf Wunsch mit einer zweiten Zeile.
/// Kein `Label`: Bei großer Schrift rückt iOS dessen Text sonst unter das Kästchen oder weit nach rechts.
struct FarbLabel: View {
    let title: String, symbol: String, color: Color, detail: String?, titleColor: Color, detailColor: Color
    init(_ title: String, _ symbol: String, _ color: Color, detail: String? = nil, titleColor: Color = Theme.text, detailColor: Color = Theme.textSoft) {
        self.title = title; self.symbol = symbol; self.color = color; self.detail = detail; self.titleColor = titleColor; self.detailColor = detailColor
    }
    var body: some View {
        ZeichenReihe(alignment: .center, spacing: 14) {
            FarbSymbol(symbol: symbol, color: color)
        } content: {
            VStack(alignment: .leading, spacing: 2) {
                // Bei großer Schrift wachsen beide in die Höhe statt mit „…“ zu enden.
                Text.ganz(title).foregroundStyle(titleColor).fixedSize(horizontal: false, vertical: true)
                if let detail { Text.ganz(detail).font(.footnote).foregroundStyle(detailColor).fixedSize(horizontal: false, vertical: true) }
            }
            .lineLimit(nil)
        }
    }
}

/// Zeile, die ein Blatt öffnet. Der Pfeil steht wie bei einem `NavigationLink`, sonst sähe weißer Text wie eine Überschrift aus.
struct Zielzeile<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        HStack(spacing: Theme.Space.s) {
            content.frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.textFaint).accessibilityHidden(true)
        }
    }
}

/// Bei sehr großer Schrift steht der Schalter unter dem Titel: Neben ihm kürzt iOS lange Titel trotz `fixedSize`.
/// `isShort`: Der Titel ist ein einzelnes Wort. Passt es daneben, bleibt der Schalter auch dann in der Zeile.
struct SchalterStil: ToggleStyle {
    var isShort = false
    func makeBody(configuration: Configuration) -> some View { Zeile(configuration: configuration, isShort: isShort) }

    private struct Zeile: View {
        @Environment(\.dynamicTypeSize) private var typeSize
        let configuration: ToggleStyleConfiguration, isShort: Bool

        var body: some View {
            if !typeSize.isAccessibilitySize {
                Toggle(configuration).toggleStyle(.switch)
            } else if isShort {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Theme.Space.m) { configuration.label.lineLimit(1).fixedSize().accessibilityHidden(true); Spacer(minLength: 0); toggle }
                    stacked
                }
            } else { stacked }
        }

        private var stacked: some View {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                configuration.label.accessibilityHidden(true)
                toggle.frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        private var toggle: some View { Toggle(isOn: configuration.$isOn) { configuration.label }.labelsHidden().toggleStyle(.switch) }
    }
}

extension AppModel {
    /// Beispieldaten ein oder aus, von jeder Seite der Einstellungen.
    func switchDemo(_ isOn: Bool, _ router: AppRouter) {
        router.sheet = nil   // Die App lädt neu, dahinter baut sich alles neu auf.
        Task {
            await setDemoMode(isOn)
            await Reminders.reschedule(settings: data.settings, today: today)
        }
    }
}

// MARK: Benachrichtigungen

private struct NachrichtenAbschnitt: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var isDenied = false

    var body: some View {
        Section {
            Toggle(isOn: binding(\.notifyMorning)) { FarbLabel("Morgenbericht", "sunrise.fill", Theme.load) }
            Toggle(isOn: binding(\.notifyBedtime)) { FarbLabel("Zeit fürs Bett", "bed.double.fill", Theme.sleep) }
            if isDenied {
                Text.ganz("iOS zeigt keine Mitteilungen von Lichtstand. Schalte sie in den iPhone-Einstellungen ein.").font(.footnote).foregroundStyle(Theme.attention)
                Button(ganz: "iPhone-Einstellungen öffnen") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }
            }
        } header: { Text.ganz("Mitteilungen") } footer: { if let note { Text.ganz(note) } }
        .listRowBackground(Theme.card)
        .task { isDenied = await Reminders.isDenied() }
        // Zurück aus den iPhone-Einstellungen kann es sich geändert haben.
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await checkAgain() } } }
    }

    private var note: String? {
        let settings = model.data.settings
        if settings.demoMode { return "Im Demo-Modus kommen keine Mitteilungen." }
        guard settings.notifyMorning || settings.notifyBedtime, !Reminders.knowsTimes(today: model.today) else { return nil }
        return "Die Uhrzeiten entstehen aus deinem Schlaf. Sobald die erste Nacht ausgewertet ist, geht es los."
    }

    private func checkAgain() async {
        let wasDenied = isDenied
        isDenied = await Reminders.isDenied()
        if wasDenied && !isDenied { await Reminders.reschedule(settings: model.data.settings, today: model.today) }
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
            Toggle(isOn: Binding(get: { model.data.settings.weatherEnabled }, set: { isOn in
                model.update(\.settings, recompute: false) { $0.weatherEnabled = isOn }
                if isOn { Task { await WeatherService.shared.refresh() } } else { WeatherService.shared.stop() }
            })) { FarbLabel("Wetter anzeigen", "cloud.sun.fill", Theme.water) }
            if model.data.settings.weatherEnabled, let problem = WeatherService.shared.problem {
                Text.ganz(problem).font(.footnote).foregroundStyle(Theme.attention)
            }
        } header: { Text("Wetter") } footer: {
            Text.ganz(WeatherService.privacy)
        }
        .listRowBackground(Theme.card)
    }
}

// MARK: Daten

private struct DatenAbschnitt: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @State private var includesHealth = false
    @State private var isPreparing = false
    @State private var document: JSONDokument?
    @State private var isExporting = false
    @State private var asksToErase = false
    @State private var isErasing = false
    /// Der Server ließ sich nicht erreichen: später oder nur hier löschen?
    @State private var asksForPhoneOnly = false
    @State private var message: String?

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { model.data.settings.demoMode }, set: { model.switchDemo($0, router) })) { FarbLabel("Demo-Modus", "theatermasks.fill", Theme.strength) }
        } footer: {
            Text.ganz("Zeigt Beispieldaten. Deine eigenen Einträge bleiben gespeichert und sind nach dem Ausschalten wieder da. Was du im Demo-Modus einträgst, wird nicht behalten.")
        }
        .listRowBackground(Theme.card)

        Section {
            NavigationLink { AenderungenView() } label: { FarbLabel("Änderungen", "clock.arrow.circlepath", Theme.load, detail: changesText) }
        } header: { Text("Daten") } footer: {
            Text.ganz("Was der Assistent oder deine eigene KI geändert hat. Du kannst es 30\u{A0}Tage lang zurücknehmen.")
        }
        .listRowBackground(Theme.card)

        Section {
            Toggle(isOn: $includesHealth) { FarbLabel("Mit Tageswerten aus Apple\u{A0}Health", "heart.fill", Theme.food) }
            Button(action: export) { HStack { FarbLabel("Daten als JSON sichern", "square.and.arrow.down", Theme.accent); Spacer(); if isPreparing { ProgressView() } } }
                .disabled(isPreparing || model.data.settings.demoMode)
                .fileExporter(isPresented: $isExporting, document: document, contentType: .json, defaultFilename: "Lichtstand-\(DayKey.today)") { result in
                    document = nil
                    switch result {
                    case .success: message = "Die Datei ist gesichert."
                    case .failure(let error): message = "Sichern fehlgeschlagen: \(error.localizedDescription)"
                    }
                }
            if let message { Text.ganz(message).font(.footnote).foregroundStyle(Theme.textSoft) }
        } header: { Text("Export") } footer: {
            Text.ganz(exportNote)
        }
        .listRowBackground(Theme.card)

        Section {
            Button(role: .destructive) { asksToErase = true } label: {
                HStack { FarbLabel("Alle eigenen Daten löschen", "trash.fill", Theme.alert, titleColor: Theme.alert); Spacer(minLength: 0); if isErasing { ProgressView().accessibilityLabel("Wird gelöscht") } }
            }
                .disabled(isErasing)
                .rueckfrage("Alle eigenen Daten löschen?", isPresented: $asksToErase) {
                    Button("Löschen", role: .destructive) { Task { await erase() } }
                    Button("Abbrechen", role: .cancel) { asksToErase = false }
                } message: { Text("\(eraseList.dropLast(2)) und Einstellungen gehen verloren. Das lässt sich nicht rückgängig machen.") }
                .rueckfrage(hasCopy ? "Deine Kopie auf dem Server lässt sich gerade nicht löschen." : "Dein Zugang auf dem Server lässt sich gerade nicht löschen.", isPresented: $asksForPhoneOnly) {
                    Button("Nur hier löschen", role: .destructive) { Task { await erase(onlyHere: true) } }
                    Button("Später nochmal", role: .cancel) { asksForPhoneOnly = false }
                } message: {
                    Text(hasCopy ? "Bisher ist nichts gelöscht. Löschst du nur hier, löscht Lichtstand die Kopie und deinen Zugang auf dem Server, sobald er erreichbar ist. Bis dahin kann eine verbundene KI weiter lesen." : "Bisher ist nichts gelöscht. Löschst du nur hier, löscht Lichtstand deinen Zugang auf dem Server, sobald er erreichbar ist.")
                }
        } footer: {
            Text.ganz("Löscht alles, was Lichtstand gespeichert hat\(ServerZugang.shared.access == .ready ? ", auch deinen Zugang\(hasCopy ? " und die Kopie deiner Werte" : "") auf dem Server" : ""). Was in Apple Health steht, bleibt dort.\([.on, .left, .noPermission, .notAsked].contains(KalenderZugang.shared.state) ? " Der Kalender „Lichtstand“ bleibt auch stehen. Löschen kannst du ihn unter „Kalender“." : "")")
        }
        .listRowBackground(Theme.card)
    }

    private var changesText: String? {
        let waiting = model.data.changes.filter { $0.state == .waiting }.count
        return waiting == 0 ? nil : waiting == 1 ? "1 wartet auf dich" : "\(waiting) warten auf dich"
    }

    private var exportNote: String {
        if model.data.settings.demoMode { return "Im Demo-Modus gesperrt. Schalte ihn aus, um deine eigenen Daten zu sichern." }
        let note = "Enthält alles, was du in Lichtstand eingetragen hast, und deine Einstellungen. Die Datei ist nicht verschlüsselt."
        return hasPeriodData ? "\(note) \(ZyklusText.exportNote)" : note
    }

    /// Wartende Einträge liegen auch bei ausgeschaltetem Zyklus in Lichtstand.
    private var hasPeriodData: Bool { model.data.settings.cycle.isOn || !model.userData.own.cycle.isEmpty }

    private var eraseList: String {
        let periods = hasPeriodData ? "Zyklus-Einträge, " : ""
        return "Profil, Journal, Mahlzeiten, Gerichte, Trainings, Pläne, Wecker, Laborwerte, Gespräche, Gemerktes, Check-ins, Änderungen, \(periods)"
    }

    private func export() {
        isPreparing = true; message = nil
        let package = UserExport(model.userData, records: includesHealth ? model.records : nil)
        Task {
            defer { isPreparing = false }
            do {
                let data = try await Task.detached(priority: .userInitiated) { try package.json() }.value
                document = JSONDokument(data: data); isExporting = true
            } catch { message = "Export fehlgeschlagen: \(error.localizedDescription)" }
        }
    }

    private var hasCopy: Bool { Abgleich.shared.engine?.hasSomething == true }

    /// Zuerst der Server, dann das iPhone. Andersherum bliebe die Kopie dort liegen, ohne dass hier noch jemand davon weiß.
    private func erase(onlyHere: Bool = false) async {
        guard !isErasing else { return }
        isErasing = true; defer { isErasing = false }
        let app = model, server = ServerZugang.shared, hadCopy = hasCopy, hadAccess = server.access == .ready || server.access == .expired
        var rest: String?
        if onlyHere {
            // Vor allem anderen: Bricht iOS die App hier ab, ist der Auftrag schon gesichert.
            do { try await Abgleich.shared.engine?.stopEverything(deletesAccount: true) } catch { message = "Es ist nichts gelöscht. Entsperre dein iPhone und versuche es noch einmal."; return }
            rest = hadCopy ? "Die Kopie und dein Zugang auf dem Server werden gelöscht, sobald er erreichbar ist. \(SyncText.expiryOtherwise)" : "Dein Zugang auf dem Server wird gelöscht, sobald er erreichbar ist."
        } else {
            do { if try await !server.deleteAccount() { rest = ServerZugang.accountRemains } } catch { asksForPhoneOnly = true; return }
            if let left = Abgleich.shared.engine?.leftover { rest = SyncText.leftover(left) }
        }
        Gespraeche.shared.forgetAll(keepsPlan: false); Abgleich.shared.pairing?.reset()
        router.sheet = nil; router.section = .heute
        Reminders.cancelAll()
        KraftMitteilung.cancel(); KraftAnzeige.end(except: nil)
        server.setConsent(false)
        await app.eraseAll()
        Kartenvorrat.shared.clear()
        // Ging es hier schief, steht das schon da.
        guard app.notice == nil else { return }
        if let rest {
            app.tell("Deine Daten auf diesem iPhone sind gelöscht. \(rest)", title: "Nur hier gelöscht")
        } else if hadCopy || hadAccess {
            app.tell("Deine Daten auf diesem iPhone und \(hadCopy ? "die Kopie" : "dein Zugang") auf dem Server sind gelöscht.", title: "Alles gelöscht")
        }
    }
}
