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
                if model.isServerBlocked { paused } else { EigeneKIInhalt(engine: engine, flow: flow) }
            } else {
                EmptyView()
            }
        }
        .navigationTitle("Deine eigene KI").navigationBarTitleDisplayMode(.inline)
        .task { await server.refreshAccess() }
    }

    private var paused: some View {
        ScrollView {
            EmptyNote(symbol: "pause.fill", title: "Im Demo-Modus ruht die Übertragung", text: "Beispieldaten gehen nie an den Server. Was dort schon liegt, bleibt unverändert. Schalte den Demo-Modus in den Einstellungen aus, dann geht es weiter.")
                .padding(Theme.Space.l)
        }
        .umbruchwache().pageBackground(Theme.sleep, trailing: Theme.load, strength: 0.2)
    }
}

private struct EigeneKIInhalt: View {
    let engine: SyncEngine, flow: PairingFlow
    @State private var server = ServerZugang.shared
    @State private var showsSetup = false
    @State private var showsConnect = false
    @State private var connectsNext = false
    @State private var showsCode = false
    @State private var asksToStop = false
    @State private var isDeleted = false

    private var state: SyncState { engine.state }
    private var isSetUp: Bool { state.isStopping || (state.hasConsent && server.access != .none) }

    var body: some View {
        Group { if isSetUp { overview } else { welcome } }
            .task(id: "\(isSetUp) \(server.access == .ready)") {
                guard isSetUp, server.access == .ready else { return }
                await engine.loadConnections()
                await engine.run()
            }
            // Dass die Anmeldung abgelaufen ist, zeigt sich oft erst an einer Antwort.
            .onChange(of: [engine.problem, engine.connectionProblem]) { Task { await server.refreshAccess() } }
            .onChange(of: state.isStopping) { was, now in if was, !now { isDeleted = true } }
            .sheet(isPresented: $showsSetup, onDismiss: { if connectsNext { connectsNext = false; showsConnect = true } }) {
                EigeneKIEinrichtung(engine: engine) { isDeleted = false; connectsNext = true }
            }
            .sheet(isPresented: $showsConnect) { VerbindenView(engine: engine, flow: flow) }
            .sheet(isPresented: $showsCode) { NeueAnmeldung() }
    }

    // MARK: Vorstellung

    private var welcome: some View {
        ScrollView {
            VStack(spacing: Theme.Space.xl) {
                LightOrb(isMoving: true).frame(width: 84, height: 84).padding(.top, Theme.Space.s).accessibilityHidden(true)
                PageTitle("Verbinde Claude oder ChatGPT mit deinen Werten", alignment: .center)
                if isDeleted { Hinweiszeile(text: "Deine Kopie auf dem Server ist gelöscht, und alle Verbindungen sind getrennt.", symbol: "checkmark.circle.fill", color: Theme.good) }
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    point("bubble.left.and.text.bubble.right.fill", "Frag deine eigene KI nach Schlaf, Erholung, Training und mehr.")
                    point("eye.fill", "Sie sieht nur die Bereiche, die du einschaltest. Am Anfang ist alles aus.")
                    point("xmark.circle.fill", "Du trennst sie hier jederzeit und löschst dabei auch die Kopie deiner Werte.")
                }
                .glassCard(padding: Theme.Space.xl)
                Button("Einrichten") { showsSetup = true }.buttonStyle(.main)
            }
            .padding(Theme.Space.l)
        }
        .scrollBounceBehavior(.basedOnSize).umbruchwache().pageBackground(Theme.sleep, trailing: Theme.load, strength: 0.26)
    }

    private func point(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
            Image(systemName: symbol).foregroundStyle(Theme.accent).frame(width: 26).accessibilityHidden(true)
            Text(text).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Übersicht

    private var overview: some View {
        Form {
            if state.isStopping { stopping } else {
                if server.access == .expired { expired } else { transfer }
                // Ohne Anmeldung lässt sich nichts laden und nichts auf dem Server löschen.
                if server.access != .expired || state.connections?.isEmpty == false { connections }
                sharing
                if server.access != .expired { stop }
            }
        }
        .lichtForm(Theme.sleep).umbruchwache()
    }

    private var stopping: some View {
        Section {
            if let problem = engine.problem, !engine.isWorking {
                Hinweiszeile(text: "Deine Kopie ist noch nicht gelöscht. \(problem.copyText())")
                Button("Nochmal versuchen") { Task { await engine.run() } }.formularZeile()
            } else {
                Wartezeile(text: "Kopie wird gelöscht, alle Verbindungen werden getrennt")
            }
        } footer: { Text("Übertragen wird schon nichts mehr. Klappt das Löschen nicht gleich, holt Lichtstand es beim nächsten Öffnen nach. \(SyncText.expiry)") }
        .listRowBackground(Theme.card)
    }

    private var expired: some View {
        Section {
            Hinweiszeile(text: "Deine Anmeldung ist abgelaufen. Lichtstand überträgt nichts mehr.")
            Button("Neuen Code eingeben") { showsCode = true }.formularZeile()
        } footer: { Text("Mit einem neuen Code beginnst du neu und verbindest deine KI noch einmal. \(SyncText.expiry)") }
        .listRowBackground(Theme.card)
    }

    private var transfer: some View {
        Section {
            // „Heute“ veraltet um Mitternacht.
            TimelineView(.everyMinute) { time in
                let fresh = SyncText.freshness(state.lastSent, now: time.date)
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    ValueLine("Zuletzt übertragen", fresh.text, color: fresh.isOld ? Theme.textSoft : Theme.text)
                    if let hint = fresh.hint { Text(hint).font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true) }
                }
            }
            if engine.isWorking { Wartezeile(text: state.deleting.isEmpty ? "Wird übertragen" : "Wird gelöscht") } else {
                if let problem = engine.problem { Hinweiszeile(text: problem.copyText()) }
                if !state.shared.isEmpty { Button("Jetzt übertragen") { Task { await engine.run() } }.formularZeile() } else if state.deleting.isEmpty {
                    Text("Es ist kein Bereich freigegeben. Deine KI bekommt keine Werte.").foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
                }
            }
        } header: { Text("Übertragung") } footer: { Text(SyncText.schedule) }
        .listRowBackground(Theme.card)
    }

    @ViewBuilder private var connections: some View {
        Section {
            if let list = state.connections {
                ForEach(list) { connection in
                    let isLeaving = state.leaving.contains(connection.id)
                    NavigationLink { VerbindungView(engine: engine, id: connection.id) } label: { VerbindungZeile(connection: connection, isLeaving: isLeaving) }.disabled(isLeaving)
                }
                if list.isEmpty { Text("Noch keine KI verbunden").foregroundStyle(Theme.textSoft) }
            } else if engine.connectionProblem == nil, server.access != .expired {
                Wartezeile(text: "Verbindungen werden geladen")
            }
            if let problem = engine.connectionProblem, server.access != .expired {
                Hinweiszeile(text: state.connections == nil ? problem.copyText() : "Stand von vorhin. \(problem.copyText())")
                Button("Erneut laden") { Task { await engine.loadConnections() } }.formularZeile()
            }
            if server.access != .expired {
                Button { showsConnect = true } label: { Text("KI verbinden") }.disabled(state.shared.isEmpty).formularZeile()
            }
        } header: { Text("Verbunden") } footer: {
            if let service = twice { Text("\(service) ist mehrfach verbunden. Jede Verbindung gilt weiter, bis du sie trennst.") }
        }
        .listRowBackground(Theme.card)
    }

    /// Meldet sich eine KI neu an, bleibt ihre alte Verbindung bestehen.
    private var twice: String? {
        let names = (state.connections ?? []).filter { !state.leaving.contains($0.id) && $0.who.kind != .computer }.map(\.who.title)
        return names.first { name in names.filter { $0 == name }.count > 1 }
    }

    private var sharing: some View {
        Section {
            NavigationLink { FreigabenView(engine: engine) } label: {
                FarbLabel("Freigaben", "eye.fill", Theme.accent, detail: "\(state.shared.count) von \(ShareArea.allCases.count) Bereichen")
            }
        } footer: {
            if let area = ShareArea.allCases.first(where: { state[$0]?.phase == .ended }) { Text("Die Freigabe für „\(area.title)“ ist beendet. Schalte sie bitte neu ein, wenn deine KI sie weiter sehen soll.") }
        }
        .listRowBackground(Theme.card)
    }

    private var stop: some View {
        Section {
            Button(role: .destructive) { asksToStop = true } label: { FarbLabel("Übertragung beenden und Kopie löschen", "trash.fill", Theme.alert) }
                .confirmationDialog("Übertragung beenden?", isPresented: $asksToStop, titleVisibility: .visible) { Button("Beenden und löschen", role: .destructive) { flow.reset(); engine.stopEverything() } } message: {
                    Text("Lichtstand löscht die Kopie deiner Werte auf dem Server und trennt jede verbundene KI. Was deine KI schon gelesen hat, kann Lichtstand nicht zurückholen.")
                }
        }
        .listRowBackground(Theme.card)
    }
}

/// Eine verbundene KI in der Liste.
struct VerbindungZeile: View {
    let connection: AIConnection, isLeaving: Bool

    var body: some View {
        FarbLabel(connection.who.title, connection.who.symbol, isLeaving ? Theme.textFaint : Theme.sleep, detail: detail)
    }
    private var detail: String {
        if isLeaving { return "Wird getrennt" }
        if connection.areas.isEmpty { return "Darf nichts mehr lesen" }
        return connection.lastUsed.map { "Zuletzt benutzt: \(SyncText.moment($0, now: Date()))" } ?? "Noch nicht benutzt"
    }
}

extension AIService {
    var symbol: String { kind == .computer ? "desktopcomputer" : "sparkles" }
}

/// Meldung mit Zeichen. Der Text beginnt auch in großer Schrift neben dem Zeichen.
struct Hinweiszeile: View {
    let text: String
    var symbol = "exclamationmark.triangle.fill", color = Theme.attention

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
            Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true)
            Text(text).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline).accessibilityElement(children: .combine)
    }
}

struct Wartezeile: View {
    let text: String
    /// In einer Liste bleibt das Zeichen beim Wiederkommen sonst leer.
    @State private var turn = 0
    var body: some View {
        HStack(spacing: Theme.Space.m) {
            ProgressView().id(turn).accessibilityHidden(true)
            Text(text).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { turn += 1 }
    }
}

/// Neuer Einladungscode nach einer abgelaufenen Anmeldung.
private struct NeueAnmeldung: View {
    @Environment(\.dismiss) private var dismiss
    @State private var isSending = false

    var body: some View {
        NavigationStack {
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: Theme.Space.xl) {
                        PageTitle("Einladungscode", subtitle: EinladungsCode.note, alignment: .center)
                        EinladungsCode(reader: reader, isSending: $isSending) { dismiss() }
                    }
                    .padding(Theme.Space.l)
                }
            }
            .scrollDismissesKeyboard(.interactively).umbruchwache().pageBackground(Theme.sleep, trailing: Theme.load, strength: 0.26)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } } }
        }
        .interactiveDismissDisabled(isSending)
    }
}
