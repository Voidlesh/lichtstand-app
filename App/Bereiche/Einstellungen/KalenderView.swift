import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI
import UIKit

/// Der Kalender des iPhones: was der Assistent darin lesen darf, und geplante Trainings im eigenen Kalender „Lichtstand“.
struct KalenderView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.openURL) private var openURL
    @State private var zugang = KalenderZugang.shared
    @State private var asksForConsent = false
    @State private var showsShared = false
    @State private var asksToEnd = false
    @State private var asksToDelete = false
    @State private var asksAboutNamesake = false
    @State private var asksToReplace = false
    @State private var isWorking = false

    var body: some View {
        Form {
            if model.data.settings.demoMode {
                Section {
                    Hinweiszeile(text: "Im Demo-Modus liest und schreibt Lichtstand nichts in deinem Kalender.", symbol: "theatermasks.fill", color: Theme.strength)
                    Button(ganz: "Demo-Modus ausschalten") { model.switchDemo(false, router) }.formularZeile()
                }
                .listRowBackground(Theme.card)
            } else {
                if zugang.access == .denied { permission } else if zugang.access == .notAsked, zugang.consent.isGiven || isOn { question }
                // Ohne Server gibt es niemanden, der Termine lesen könnte.
                if ServerZugang.shared.isConfigured || zugang.consent.isGiven { reading }
                training
            }
        }
        .unterLeisteAusblenden().lichtForm(Theme.water)
        .navigationTitle("Kalender").navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $asksForConsent) { KalenderZustimmung { Task { await zugang.requestAccess() } } }
        .sheet(isPresented: $showsShared) { KalenderZustimmung() }
        .task { zugang.changed() }
        .onAppear { zugang.countsContents = true }.onDisappear { zugang.countsContents = false }
    }

    // MARK: Recht

    private var permission: some View {
        Section {
            Hinweiszeile(text: "iOS erlaubt Lichtstand keinen vollen Zugriff auf deinen Kalender. Ändern kannst du das in den iPhone-Einstellungen unter „Kalender“.")
            Button(ganz: "iPhone-Einstellungen öffnen") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }.formularZeile()
        }
        .listRowBackground(Theme.card)
    }

    /// Eingeschaltet, aber iOS hat noch nicht gefragt, zum Beispiel nach dem Zurücksetzen der Datenschutzeinstellungen.
    private var question: some View {
        Section {
            Hinweiszeile(text: "iOS hat dich noch nicht gefragt, ob Lichtstand deinen Kalender öffnen darf. Bis dahin liest und schreibt Lichtstand dort nichts.")
            Button(ganz: "Zugriff erlauben") { Task { await zugang.requestAccess() } }.formularZeile()
        }
        .listRowBackground(Theme.card)
    }

    // MARK: Lesen

    private var reading: some View {
        Section {
            if model.coach == .claude || zugang.consent.isGiven {
                Toggle(isOn: Binding(get: { zugang.consent.isGiven }, set: { isOn in if isOn { asksForConsent = true } else { zugang.withdraw() } })) {
                    FarbLabel("Termine lesen lassen", "text.magnifyingglass", Theme.sleep)
                }
                if zugang.consent.isGiven {
                    Button { showsShared = true } label: { Zielzeile { FarbLabel("Was hinausgeht", "arrow.up.right", Theme.accent) } }.formularZeile()
                    choice
                }
            } else {
                Text.ganz("Das geht nur, wenn Claude antwortet. Auswählen kannst du das in den Einstellungen unter „Assistent“.").font(.subheadline).foregroundStyle(Theme.textSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } header: { Text.ganz("Assistent") } footer: {
            Text.ganz("Damit plant der Assistent dein Training um deine Termine herum. Braucht er sie für deine Frage, gehen Tag, Uhrzeit und Titel aus den gewählten Kalendern an Claude.")
        }
        .listRowBackground(Theme.card)
    }

    @ViewBuilder private var choice: some View {
        switch zugang.access {
        case .denied: Hinweiszeile(text: "Gerade liest der Assistent nichts, weil iOS es nicht erlaubt.")
        case .notAsked: EmptyView()      // steht oben mit dem Knopf
        case .granted:
            let missing = zugang.consent.missing(in: zugang.calendars)
            if zugang.calendars.isEmpty {
                Text.ganz("Auf diesem iPhone gibt es keinen Kalender, den der Assistent lesen könnte. Leg in der Kalender-App einen an, dann erscheint er hier.").font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
            } else if zugang.consent.chosen.isEmpty {
                Hinweiszeile(text: "Wähle mindestens einen Kalender aus. Vorher liest der Assistent nichts.", symbol: "hand.point.down.fill", color: Theme.accent)
            }
            if missing > 0 {
                Hinweiszeile(text: (missing == 1 ? "Einen ausgewählten Kalender gibt es auf diesem iPhone nicht mehr." : "\(missing) ausgewählte Kalender gibt es auf diesem iPhone nicht mehr.")
                    + (missing == zugang.consent.chosen.count ? " Gerade liest der Assistent nichts." : ""))
                Button(ganz: "Aus der Auswahl nehmen") { zugang.forgetMissing() }.formularZeile()
            }
            ForEach(zugang.calendars) { calendar in
                Toggle(isOn: Binding(get: { zugang.consent.chosen.contains(calendar.id) }, set: { zugang.choose(calendar.id, $0) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text.ganz(calendar.title).foregroundStyle(Theme.text)
                        if !calendar.account.isEmpty { Text.ganz(calendar.account).font(.footnote).foregroundStyle(Theme.textSoft) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: Eintragen

    private var isOn: Bool { [.on, .noPermission, .notAsked, .missing].contains(zugang.state) }

    private var training: some View {
        Section {
            if zugang.state == .unknown {
                Hinweiszeile(text: "Der Stand lässt sich gerade nicht lesen. Entsperre dein iPhone und öffne die Seite noch einmal.")
            } else {
                entering
                status
            }
            if let problem = zugang.problem {
                Hinweiszeile(text: problem)
                if zugang.state == .on { Button(ganz: "Erneut versuchen") { zugang.retry() }.formularZeile() }
            }
        } header: { Text.ganz("Training") } footer: {
            Text.ganz("Lichtstand legt dafür einen eigenen Kalender „Lichtstand“ an. Jede Einheit deines laufenden Plans steht dort ganztägig, mit Titel und Dauer, zum Beispiel „Lockerer Lauf, 30 Minuten“. Eine Uhrzeit hat sie nicht, andere Werte stehen dort nicht. Mit iCloud erscheint er auch auf deinen anderen Geräten und bei allen, mit denen du ihn teilst.\(zugang.state == .left ? "" : "\n\nÄnderst du den Plan, ändert sich der Kalender mit. Umgekehrt nicht: Was du im Kalender an einem Training änderst, überschreibt Lichtstand.")")
        }
        .listRowBackground(Theme.card)
    }

    private static let lostText = "Vielleicht sind nur die iCloud-Kalender ausgeschaltet. Schaltest du sie ein, ist der alte wieder da. Legst du trotzdem einen neuen an, kannst du den alten später in der Kalender-App löschen."
    private static let namesakeText = "Es gibt schon einen Kalender „Lichtstand“, den diese App nicht wiedererkennt. Deine Trainings stehen dann in beiden. Den alten kannst du in der Kalender-App löschen, wenn ihn kein anderes Gerät mehr braucht."

    private var entering: some View {
        Toggle(isOn: Binding(get: { isOn }, set: { $0 ? begin() : end() })) { FarbLabel("Geplante Trainings eintragen", "calendar.badge.plus", Theme.strength) }
            .disabled(isWorking)
            .rueckfrage("Nicht mehr eintragen?", isPresented: $asksToEnd) {
                Button("Kalender „Lichtstand“ löschen", role: .destructive) { zugang.turnOff(deletes: true) }
                Button("Kalender behalten") { zugang.turnOff(deletes: false) }
                Button("Abbrechen", role: .cancel) { asksToEnd = false }
            } message: { Text(zugang.contents?.text ?? "") }
            .rueckfrage("Einen zweiten Kalender anlegen?", isPresented: $asksAboutNamesake) {
                Button("Trotzdem anlegen") { zugang.turnOn() }
                Button("Abbrechen", role: .cancel) { asksAboutNamesake = false }
            } message: { Text(Self.namesakeText) }
            .rueckfrage("Neuen Kalender anlegen?", isPresented: $asksToReplace) {
                Button("Trotzdem anlegen") { zugang.turnOn() }
                Button("Abbrechen", role: .cancel) { asksToReplace = false }
            } message: { Text(zugang.hasNamesake ? Self.namesakeText : Self.lostText) }
    }

    @ViewBuilder private var status: some View {
        switch zugang.state {
        case .on:
            if let contents = zugang.contents { Text.ganz(Self.count(contents)).font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true) }
            if zugang.isWaiting, zugang.contents?.planned ?? 0 > 0 {
                Hinweiszeile(text: "Die Trainings im Kalender stammen aus einem Plan, der in Lichtstand nicht läuft. Sie bleiben stehen, bis wieder ein Plan läuft. Dann ersetzt Lichtstand sie.")
            } else if model.activePlan == nil { Text.ganz("Du hast gerade keinen laufenden Plan. Sobald einer läuft, stehen seine Einheiten im Kalender.").font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true) }
        case .left:
            Text.ganz("Lichtstand aktualisiert den Kalender nicht mehr. Er steht aber noch da.").font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
            Button { asksToDelete = true } label: { FarbLabel("Kalender „Lichtstand“ löschen", "trash.fill", Theme.alert) }.formularZeile()
                .rueckfrage("Kalender „Lichtstand“ löschen?", isPresented: $asksToDelete) {
                    Button("Löschen", role: .destructive) { zugang.turnOff(deletes: true) }
                    Button("Abbrechen", role: .cancel) { asksToDelete = false }
                } message: { Text(zugang.contents?.text ?? "") }
        case .noPermission: Hinweiszeile(text: "Gerade trägt Lichtstand nichts ein, weil iOS es nicht erlaubt. Was schon im Kalender steht, bleibt.")
        case .missing:
            Hinweiszeile(text: "Lichtstand findet seinen Kalender auf diesem iPhone nicht mehr. Deshalb trägt es nichts ein.")
            Button(ganz: "Neu anlegen") { begin() }.formularZeile().disabled(isWorking)
        case .notAsked, .off, .unknown: EmptyView()
        }
    }

    private static func count(_ contents: CalendarContents) -> String {
        contents.planned == 0 ? "Noch steht kein Training im Kalender." : contents.planned == 1 ? "1\u{A0}Training steht im Kalender." : "\(contents.planned)\u{A0}Trainings stehen im Kalender."
    }

    private func begin() {
        isWorking = true
        Task {
            defer { isWorking = false }
            if zugang.access == .notAsked { await zugang.requestAccess() }
            if zugang.access == .granted, zugang.hasLostCalendar { asksToReplace = true } else if zugang.access == .granted, zugang.hasNamesake { asksAboutNamesake = true } else { zugang.turnOn() }
        }
    }

    /// Gibt es den Kalender nicht oder ist er nicht zu erreichen, ist auch nichts zu löschen.
    private func end() { if zugang.contents == nil { zugang.turnOff(deletes: false) } else { asksToEnd = true } }

    // MARK: Zeilen in den Einstellungen

    @MainActor static func summary(_ model: AppModel) -> String {
        let zugang = KalenderZugang.shared
        if model.data.settings.demoMode { return "Pausiert, Demo-Modus ist an" }
        var parts: [String] = zugang.consent.isGiven ? ["Assistent: \(reading(model))"] : []
        switch zugang.state {
        case .on: parts.append("Trainings werden eingetragen")
        case .noPermission, .notAsked, .missing: parts.append("Trainings: unterbrochen")
        case .off, .left, .unknown: break
        }
        return parts.isEmpty ? "Aus" : parts.joined(separator: ", ")
    }

    @MainActor static func reading(_ model: AppModel) -> String {
        let zugang = KalenderZugang.shared
        guard zugang.consent.isGiven else { return "Aus" }
        guard zugang.access == .granted else { return "Kein Zugriff" }
        let count = zugang.consent.chosen.count - zugang.consent.missing(in: zugang.calendars)
        return count == 0 ? "Keiner gewählt" : count == 1 ? "1 Kalender" : "\(count) Kalender"
    }
}

/// Eigene Zustimmung: Titel fremder Termine gehen an Claude. Erst danach fragt iOS. Ohne `done` steht dasselbe zum Nachlesen da.
struct KalenderZustimmung: View {
    var done: (() -> Void)?
    @Environment(\.dismiss) private var dismiss

    private static let stays = [
        "Orte, Notizen, Links und Gäste, die im Termin in eigenen Feldern stehen", "Kalender, die du nicht auswählst",
        "Titel, in denen Lichtstand Wörter zu Zyklus, Wecker, Blutdruck, Blutzucker oder Blutwerten erkennt",
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Space.xl) {
                    VStack(spacing: Theme.Space.s) {
                        Text.ganz(done == nil ? "Was hinausgeht" : "Darf Claude Termine lesen?").font(.pageTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                        Text.ganz("Damit der Assistent um deine Termine herum planen kann, verlassen diese Angaben dein iPhone, sobald er sie für eine Frage braucht.").font(.subheadline).foregroundStyle(Theme.textSoft)
                    }
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity)
                    Hinausliste(leaves: SharedFromCalendar.allCases.map(\.text), stays: Self.stays,
                                note: "Lichtstand erkennt nur einzelne Wörter. Wähle Kalender mit sehr Privatem lieber nicht aus.")
                    VStack(alignment: .leading, spacing: Theme.Space.m) {
                        Text.ganz("Der Assistent liest höchstens 14 Tage auf einmal. Die gelesenen Termine speichert Lichtstand nicht. Nennt er einen Termin in seiner Antwort oder in einem Vorschlag, den du übernimmst, bleibt das stehen.")
                        Text.ganz("Termine schreiben oft andere. Deshalb ändert der Assistent danach in diesem Gespräch nichts mehr von selbst, sondern fragt dich jedes Mal.")
                        Text.ganz("Der Weg ist derselbe wie bei deinen Fragen: verschlüsselt über unseren Server in Frankfurt an Anthropic in den USA. Unser Server speichert keine Inhalte. \(SharedWithClaude.deletionInFull)")
                        Text.ganz("\(done == nil ? "" : "Danach wählst du die Kalender einzeln aus. Am Anfang ist keiner gewählt. ")Ausschalten kannst du es jederzeit hier unter „Kalender“.").foregroundStyle(Theme.text)
                    }
                    .font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    if let done {
                        VStack(spacing: Theme.Space.m) {
                            Button("Zustimmen") { KalenderZugang.shared.giveConsent(); dismiss(); done() }.buttonStyle(.main)
                            Button(ganz: "Nicht jetzt") { dismiss() }.buttonStyle(GleicherKnopf())
                        }
                    }
                }
                .padding(Theme.Space.l)
            }
            .scrollBounceBehavior(.basedOnSize).unterLeisteAusblenden()
            .pageBackground(Theme.water, trailing: Theme.sleep, strength: 0.26)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } } }
        }
    }
}
