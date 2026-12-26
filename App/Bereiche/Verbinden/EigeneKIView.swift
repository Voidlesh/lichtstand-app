import Foundation
import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Deine eigene KI: vor der Einrichtung die Vorstellung, danach Übertragung, Verbindungen und Freigaben.
struct EigeneKIView: View {
    @Environment(AppModel.self) private var model
    @State private var sync = Abgleich.shared
    @State private var server = ServerZugang.shared

    var body: some View {
        Group {
            if let engine = sync.engine, let flow = sync.pairing {
                if model.isServerBlocked, !engine.hasSomething { paused } else { EigeneKIInhalt(engine: engine, flow: flow, isDemo: model.isServerBlocked) }
            } else {
                EmptyView()
            }
        }
        .navigationTitle("Deine eigene KI").navigationBarTitleDisplayMode(.inline)
        .task { await server.refreshAccess() }
    }

    private var paused: some View {
        ScrollView {
            EmptyNote(symbol: "pause.fill", title: "Im Demo-Modus ruht die Übertragung", text: "Beispieldaten gehen nie an den Server. Schalte den Demo-Modus in den Einstellungen aus, dann richtest du hier deine KI ein.")
                .padding(Theme.Space.l)
        }
        .unterLeisteAusblenden().pageBackground(Theme.sleep, trailing: Theme.load, strength: 0.2)
    }
}

private struct EigeneKIInhalt: View {
    let engine: SyncEngine, flow: PairingFlow
    /// Beispieldaten: Es wird nichts geladen und nichts übertragen. Trennen und Löschen gehen trotzdem.
    let isDemo: Bool
    @Environment(AppModel.self) private var model
    @State private var server = ServerZugang.shared
    @State private var showsSetup = false
    @State private var showsConnect = false
    @State private var connectsNext = false
    @State private var asksToStop = false
    @State private var message: String?
    @State private var service = Dienst.claude
    @State private var opened: Vorschlagsgruppe?
    @State private var isDenied = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var symbolWidth = 26.0

    private var state: SyncState { engine.state }
    private var isSetUp: Bool { engine.isStopping || (engine.hasSomething && server.access != .none) }
    private var isExpired: Bool { server.access == .expired }

    var body: some View {
        Group { if isSetUp { overview } else { welcome } }
            .task(id: "\(isSetUp) \(server.access == .ready) \(isDemo)") {
                guard isSetUp, server.access == .ready, !isDemo else { return }
                await engine.loadConnections()
                await engine.run()
            }
            // Dass die Anmeldung abgelaufen ist, zeigt sich oft erst an einer Antwort.
            .onChange(of: [engine.problem, engine.connectionProblem]) { Task { await server.refreshAccess() } }
            .sheet(isPresented: $showsSetup, onDismiss: { if connectsNext { connectsNext = false; showsConnect = true } }) {
                EigeneKIEinrichtung(engine: engine, service: $service) { connectsNext = flow.canConnect }
            }
            .sheet(isPresented: $showsConnect, onDismiss: { Task { await flow.closed() } }) { VerbindenView(engine: engine, flow: flow, service: $service) }
    }

    // MARK: Vorstellung

    private var welcome: some View {
        ScrollView {
            VStack(spacing: Theme.Space.xl) {
                LightOrb(isMoving: true).frame(width: 84, height: 84).padding(.top, Theme.Space.s).accessibilityHidden(true)
                PageTitle("Verbinde deine KI mit deinen Werten", alignment: .center)
                if let left = engine.leftover {
                    VStack(alignment: .leading, spacing: Theme.Space.m) { rest(left) }.glassCard()
                } else if engine.hasConfirmedStop {
                    Hinweiszeile(text: "Deine Kopie auf dem Server ist gelöscht, und alle Verbindungen sind getrennt.", symbol: "checkmark.circle.fill", color: Theme.good)
                }
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    point("bubble.left.and.text.bubble.right.fill", "Frag deine eigene KI nach Schlaf, Erholung, Training und mehr.")
                    point("person.crop.circle.badge.checkmark", "Geht mit Claude, auch kostenlos. Bei ChatGPT nur mit Business, Enterprise oder Edu.")
                    point("eye.fill", "Sie sieht nur die Bereiche, die du einschaltest. Am Anfang ist alles aus.")
                    point("pencil.circle.fill", "Ändern darf sie nur, was du ihr extra erlaubst, zum Beispiel deinen Trainingsplan.")
                    point("xmark.circle.fill", "Du trennst sie hier jederzeit. Die Kopie deiner Werte löschst du mit einem eigenen Knopf.")
                }
                .glassCard(padding: Theme.Space.xl)
                if flow.canConnect, !isDemo { Button("Einrichten") { showsSetup = true }.buttonStyle(.main) }
            }
            .padding(Theme.Space.l)
        }
        .scrollBounceBehavior(.basedOnSize).unterLeisteAusblenden().pageBackground(Theme.sleep, trailing: Theme.load, strength: 0.26)
    }

    private func point(_ symbol: String, _ text: String) -> some View {
        ZeichenReihe(alignment: .firstTextBaseline) {
            Image(systemName: symbol).foregroundStyle(Theme.accent).frame(width: typeSize.isAccessibilitySize ? nil : symbolWidth).accessibilityHidden(true)
        } content: {
            Text.ganz(text).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    /// Was auf dem Server liegen bleibt. Steht da, bis es jemand gelesen hat.
    @ViewBuilder private func rest(_ left: Removals.Leftover) -> some View {
        Hinweiszeile(text: SyncText.leftover(left))
        Button("Verstanden") { engine.dismissLeftover() }.buttonStyle(TextButtonStyle(alignment: .leading)).foregroundStyle(Theme.accent).font(.body.weight(.semibold))
    }

    // MARK: Übersicht

    private var overview: some View {
        Form {
            if let left = engine.leftover { Section { rest(left) }.listRowBackground(Theme.card) }
            if engine.isStopping { stopping } else {
                if FremdeZeilen.hasAny(model) { Section { FremdeZeilen(opened: $opened) } header: { Text.ganz("Wartet auf dich") }.listRowBackground(Theme.card) }
                if isDemo { demo } else if isExpired { expired } else if state.hasConsent { transfer } else { found }
                // Ohne Anmeldung lässt sich nichts laden, umschalten oder auf dem Server löschen.
                if !engine.isUnchecked, !isExpired || state.connections?.isEmpty == false { connections }
                if engine.hasWriters, !isDemo, !isExpired { changes }
                if state.hasConsent, !isDemo, !isExpired { sharing }
                if !isExpired, !engine.isUnchecked { stop }
            }
        }
        .unterLeisteAusblenden().lichtForm(Theme.sleep)
        .sheet(item: $opened) { VorschlaegeBlatt(group: $0) }
        .task { isDenied = await Reminders.isDenied() }
    }

    /// Nur, solange eine verbundene KI etwas ändern darf.
    private var changes: some View {
        Section {
            NavigationLink { AenderungenView() } label: { FarbLabel("Änderungen", "clock.arrow.circlepath", Theme.load, detail: "Ansehen und zurücknehmen") }
            Toggle(isOn: Binding(get: { model.data.settings.notifyOwnAI }, set: notify)) { FarbLabel("Mitteilungen", "bell.fill", Theme.accent, detail: "Wenn deine KI etwas ändert oder vorschlägt") }
            if isDenied, model.data.settings.notifyOwnAI { Hinweiszeile(text: "iOS zeigt keine Mitteilungen von Lichtstand. Schalte sie in den iPhone-Einstellungen ein.") }
            if engine.problem == nil, let problem = Abgleich.shared.inbox?.problem { Hinweiszeile(text: "Neue Vorschläge ließen sich nicht laden. \(problem.copyText())") }
        } header: { Text.ganz("Änderungen deiner KI") } footer: { Text.ganz("Lichtstand holt sie, während die App offen ist, und ab und zu im Hintergrund. Die Mitteilung sagt nur, dass es etwas gibt, nie was.") }
        .listRowBackground(Theme.card)
    }

    private func notify(_ isOn: Bool) {
        model.update(\.settings, recompute: false) { $0.notifyOwnAI = isOn }
        guard isOn else { return }
        Task { isDenied = await !Reminders.requestPermission() }
    }

    private var demo: some View {
        Section { Hinweiszeile(text: "Im Demo-Modus ruht die Übertragung. Beispieldaten gehen nie an den Server.", symbol: "pause.fill", color: Theme.accent) } footer: {
            Text.ganz(isExpired ? "Deine Anmeldung ist abgelaufen. \(SyncText.expired(state, now: Date()))" : "Was dort schon liegt, bleibt, und eine verbundene KI kann es lesen. Trennen und Löschen gehen auch jetzt.")
        }
        .listRowBackground(Theme.card)
    }

    /// Angemeldet, aber ohne Stand auf diesem iPhone, etwa nach dem Löschen und Neuladen der App.
    @ViewBuilder private var found: some View {
        Section {
            if engine.isUnchecked {
                if let problem = engine.connectionProblem {
                    Hinweiszeile(text: "Lichtstand weiß noch nicht, ob von früher eine KI verbunden ist. \(problem.copyText())")
                    Button(ganz: "Erneut prüfen") { Task { await engine.loadConnections() } }.formularZeile()
                } else {
                    Wartezeile(text: "Wird geprüft, ob von früher eine KI verbunden ist")
                }
            } else {
                let count = state.connections?.count ?? 0
                Hinweiszeile(text: count > 1 ? "Von früher bestehen noch \(count)\u{A0}Verbindungen. Darüber lässt sich deine alte Kopie auf dem Server lesen." : "Von früher ist noch eine KI verbunden. Sie kann deine alte Kopie auf dem Server lesen.")
                if flow.canConnect { Button(ganz: "Neu einrichten") { showsSetup = true }.formularZeile() }
            }
        } footer: { if !engine.isUnchecked { Text.ganz("Beim Einrichten wählst du neu aus, was deine KI sehen darf. Was du nicht auswählst, löscht Lichtstand aus der alten Kopie. \(SyncText.expiry)") } }
        .listRowBackground(Theme.card)
    }

    private var stopping: some View {
        Section {
            if let problem = engine.problem, !engine.isWorking {
                Hinweiszeile(text: problem.code == .offline ? "Deine Kopie ist noch nicht gelöscht. Lichtstand löscht sie, sobald Internet da ist." : "Deine Kopie ist noch nicht gelöscht. \(problem.copyText())")
                Button(ganz: "Nochmal versuchen") { Task { await engine.run() } }.formularZeile()
            } else {
                Wartezeile(text: "Kopie wird gelöscht, alle Verbindungen werden getrennt")
            }
        } footer: { Text.ganz("Übertragen wird schon nichts mehr. Bis der Server das Löschen bestätigt, kann eine verbundene KI weiter lesen. Klappt es nicht gleich, holt Lichtstand es beim nächsten Öffnen nach. \(SyncText.expiryOtherwise)") }
        .listRowBackground(Theme.card)
    }

    private var expired: some View {
        Section {
            Hinweiszeile(text: "Deine Anmeldung ist abgelaufen. Lichtstand überträgt nichts mehr.")
            if flow.canConnect { Button(ganz: "Neu einrichten") { showsSetup = true }.formularZeile() }
        } footer: { Text.ganz("\(SyncText.expired(state, now: Date()))\n\nMit einem neuen Einladungscode beginnst du neu und verbindest deine KI noch einmal.") }
        .listRowBackground(Theme.card)
    }

    private var transfer: some View {
        Section {
            // „Heute“ veraltet um Mitternacht.
            if SyncText.freshness(of: state, now: Date(), today: model.day) != nil {
                TimelineView(.everyMinute) { time in
                    if let fresh = SyncText.freshness(of: state, now: time.date, today: model.day) {
                        VStack(alignment: .leading, spacing: Theme.Space.s) {
                            ValueLine("Zuletzt übertragen", fresh.text, color: fresh.isOld ? Theme.textSoft : Theme.text)
                            if let hint = fresh.hint { Text.ganz(hint).font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true) }
                        }
                    }
                }
            }
            if engine.isWorking { Wartezeile(text: engine.deleting.isEmpty ? "Wird übertragen" : "Wird gelöscht") } else {
                if let problem = engine.problem {
                    let isPaused = [.syncOff, .mcpOff].contains(problem.code), refused = state.shared.filter { state[$0]?.problem != nil }
                    Hinweiszeile(text: isPaused ? "\(problem.copyText()) Trennen und Löschen gehen trotzdem." : refused.isEmpty ? problem.copyText() : "Nicht übertragen: \(refused.map(\.title).joined(separator: ", ")). \(problem.copyText())")
                }
                if !state.shared.isEmpty { Button(ganz: "Jetzt übertragen") { Task { await engine.uploadNow() } }.formularZeile() } else if engine.deleting.isEmpty {
                    Text.ganz("Es ist kein Bereich freigegeben. Deine KI bekommt keine Werte.").foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
                }
            }
        } header: { Text.ganz("Übertragung") } footer: { Text.ganz(SyncText.schedule) }
        .listRowBackground(Theme.card)
    }

    @ViewBuilder private var connections: some View {
        let repeated = twice
        Section {
            if engine.isWithdrawing, !isExpired {
                Hinweiszeile(text: "Du hast eine KI abgelehnt, bevor klar war, ob sie schon verbunden ist. Lichtstand trennt sie, sobald der Server antwortet.")
            } else if engine.isApprovalOpen, !isExpired {
                Hinweiszeile(text: "Lichtstand weiß noch nicht, ob dein Erlauben angekommen ist. Vielleicht kann die KI schon lesen. \(isDemo ? "Geprüft wird es erst ohne Demo-Modus." : "Geprüft wird es, sobald der Server antwortet.")")
            }
            if let list = state.connections {
                ForEach(list) { connection in
                    let isLeaving = engine.leaving.contains(connection.id)
                    let row = VerbindungZeile(connection: connection, isLeaving: isLeaving, isWaiting: engine.problem?.code == .offline, isExpired: isExpired, showsStart: connection.who.title == repeated)
                    // Ohne Ziel, solange getrennt wird oder ohne Anmeldung nichts mehr geht. Ein gesperrter Link wäre zu blass.
                    if isLeaving || isExpired { row } else { NavigationLink { VerbindungView(engine: engine, id: connection.id, isDemo: isDemo) } label: { row } }
                }
                if list.isEmpty, !engine.isWithdrawing, !engine.isApprovalOpen { Text.ganz("Noch keine KI verbunden").foregroundStyle(Theme.textSoft) }
            } else if isDemo {
                Text.ganz("Welche KI verbunden ist, lädt Lichtstand erst ohne Demo-Modus.").foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
            } else if engine.connectionProblem == nil, !isExpired {
                Wartezeile(text: "Verbindungen werden geladen")
            }
            if !isDemo, !isExpired {
                if let problem = engine.connectionProblem {
                    Hinweiszeile(text: state.connections?.isEmpty != false ? problem.copyText() : "Stand von vorhin. \(problem.copyText())")
                    Button(ganz: "Erneut laden") { Task { await engine.loadConnections() } }.formularZeile()
                }
                if flow.canConnect, state.hasConsent { Button { showsConnect = true } label: { Text.ganz("KI verbinden") }.disabled(state.shared.isEmpty).formularZeile() }
                if flow.canConnect, state.hasConsent, state.shared.isEmpty {
                    Text.ganz("Schalte zuerst unter „Freigaben“ einen Bereich ein.").font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
                }
            }
        } header: { Text.ganz("Verbunden") } footer: {
            if let repeated { Text.ganz("\(repeated) ist mehrfach verbunden. Jede Verbindung gilt weiter, bis du sie trennst.") }
        }
        .listRowBackground(Theme.card)
    }

    /// Meldet sich eine KI neu an, bleibt ihre alte Verbindung bestehen.
    private var twice: String? {
        let names = (state.connections ?? []).filter { !engine.leaving.contains($0.id) && $0.who.kind != .computer }.map(\.who.title)
        return names.first { name in names.filter { $0 == name }.count > 1 }
    }

    private var sharing: some View {
        Section {
            NavigationLink { FreigabenView(engine: engine) } label: {
                FarbLabel("Freigaben", "eye.fill", Theme.accent, detail: "\(state.shared.count) von \(ShareArea.allCases.count) Bereichen")
            }
            ForEach(ShareArea.allCases.filter { state[$0]?.phase == .ended }, id: \.self) { area in
                Hinweiszeile(text: "Der Server hat die Freigabe für „\(area.title)“ beendet. Deine KI sieht den Bereich nicht mehr. Soll sie ihn weiter lesen, schalte ihn neu ein und erlaube ihn dann auch bei ihr unter „Verbunden“.")
            }
        }
        .listRowBackground(Theme.card)
    }

    private var stop: some View {
        Section {
            Button(role: .destructive) { asksToStop = true } label: { FarbLabel("Übertragung beenden und Kopie löschen", "trash.fill", Theme.alert) }
                .rueckfrage("Übertragung beenden?", isPresented: $asksToStop) {
                    Button("Beenden und löschen", role: .destructive, action: stopAll)
                    Button("Abbrechen", role: .cancel) { asksToStop = false }
                } message: {
                    Text.ganz("Lichtstand löscht die Kopie deiner Werte auf dem Server und trennt jede verbundene KI. Was deine KI schon gelesen hat, kann Lichtstand nicht zurückholen.")
                }
            if let message { Hinweiszeile(text: message) }
        }
        .listRowBackground(Theme.card)
    }

    private func stopAll() {
        flow.reset(); message = nil
        Task { do { try await engine.stopEverything() } catch { message = "Es ist noch nichts gelöscht. \((error as? ServerProblem ?? ServerProblem(.notSaved)).copyText())" } }
    }
}

/// Eine verbundene KI in der Liste.
struct VerbindungZeile: View {
    let connection: AIConnection, isLeaving: Bool
    /// Ohne Netz: Das Trennen ist verlangt, aber noch nicht angekommen.
    var isWaiting = false
    /// Ohne Anmeldung kommt kein Trennen mehr an.
    var isExpired = false
    /// Unterscheidet mehrere Verbindungen desselben Dienstes.
    var showsStart = false
    @Environment(AppModel.self) private var model

    var body: some View {
        FarbLabel(connection.who.title, connection.who.symbol, isLeaving ? Theme.attention : Theme.sleep, detail: detail, detailColor: isLeaving ? Theme.attention : Theme.textSoft)
    }
    private var detail: String {
        if isExpired { return "\(isLeaving ? "Nicht getrennt" : "Von hier nicht mehr zu trennen"). Entferne Lichtstand in dieser KI." }
        if isLeaving { return isWaiting ? "Wird getrennt, sobald Internet da ist. Bis dahin kann sie noch lesen." : "Wird getrennt" }
        let start = showsStart ? "Verbunden seit \(day(connection.created))\n" : ""
        if connection.areas.isEmpty { return start + "Darf nichts mehr lesen" }
        let use = connection.lastUsed.map { "Zuletzt benutzt: \(SyncText.moment($0, today: model.day))" } ?? "Noch nicht benutzt", writing = connection.mayChange
        return start + use + (writing.isEmpty ? "" : "\nDarf ändern: \(writing.map(\.title).joined(separator: ", "))")
    }
    private func day(_ date: Date) -> String { SyncText.moment(date, today: model.day) }
}

extension AIService {
    var symbol: String { kind == .computer ? "desktopcomputer" : "sparkles" }
}

/// Meldung mit Zeichen. Der Text beginnt auch in großer Schrift neben dem Zeichen.
struct Hinweiszeile: View {
    let text: String
    var symbol = "exclamationmark.triangle.fill", color = Theme.attention

    var body: some View {
        ZeichenReihe(alignment: .firstTextBaseline) {
            Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true)
        } content: {
            Text.ganz(text).foregroundStyle(Theme.text).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline).accessibilityElement(children: .combine)
    }
}

struct Wartezeile: View {
    let text: String
    /// In einer Liste bleibt das Zeichen beim Wiederkommen sonst leer.
    @State private var turn = 0
    var body: some View {
        ZeichenReihe(alignment: .center) {
            ProgressView().id(turn).accessibilityHidden(true)
        } content: {
            Text.ganz(text).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { turn += 1 }
    }
}
