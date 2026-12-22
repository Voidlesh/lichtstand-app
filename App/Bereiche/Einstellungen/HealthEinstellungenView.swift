import LichtstandHealth
import LichtstandKit
import LichtstandUI
import SwiftUI
import UIKit

/// Hinweis auf Seiten, die ohne Messwerte leer bleiben, solange noch nie nach Apple Health gefragt wurde.
struct HealthZugriffHinweis: View {
    @Environment(AppModel.self) private var model
    let text: String
    @State private var isAsking = false
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Label {
                Text(text).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
            } icon: { Image(systemName: "heart.text.square").foregroundStyle(Theme.load) }
            Button(action: ask) {
                HStack(spacing: Theme.Space.s) {
                    Text("Zugriff anfragen")
                    if isAsking { ProgressView() }
                }
                .frame(minHeight: 30)
            }
            .buttonStyle(.glass).disabled(isAsking)
            if let message { Text(message).font(.footnote).foregroundStyle(Theme.attention).fixedSize(horizontal: false, vertical: true) }
        }
        .font(.subheadline).glassCard()
    }

    private func ask() {
        isAsking = true
        Task {
            await model.requestHealthAccess()
            message = model.takeNotice()      // hier zeigen, der Hinweis der App läge hinter dem Blatt
            isAsking = false
        }
    }
}

/// Rechte, Zeitraum und Stand von Apple Health.
struct HealthEinstellungenView: View {
    @Environment(AppModel.self) private var model
    @State private var isAsking = false
    @State private var message: String?

    private static let spans: [(value: Int, name: String)] = [(90, "3 Monate"), (180, "6 Monate"), (365, "1 Jahr"), (730, "2 Jahre")]

    var body: some View {
        Form {
            if !HealthGateway.isAvailable {
                Section { Text("Auf diesem Gerät gibt es kein Apple Health. Du kannst Lichtstand mit Beispieldaten ansehen.").foregroundStyle(Theme.textSoft) }.listRowBackground(Theme.card)
            } else if model.needsHealthAccess {
                firstAccess
                state
            } else {
                access
                state
            }
        }
        .lichtForm()
        .navigationTitle("Apple Health").navigationBarTitleDisplayMode(.inline)
    }

    /// Noch nie gefragt: Das ist hier der wichtigste Schritt.
    private var firstAccess: some View {
        Section {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                Label {
                    Text("Noch nicht verbunden").font(.headline).foregroundStyle(Theme.text)
                } icon: { Image(systemName: "heart.text.square").foregroundStyle(Theme.load) }
                Text("Mit deiner Erlaubnis berechnet Lichtstand Schlaf, Erholung und Belastung. Tagebuch und Mahlzeiten funktionieren auch ohne.")
                    .font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
                Button(action: askFirst) {
                    HStack(spacing: Theme.Space.s) {
                        if isAsking { ProgressView().tint(Theme.text) }
                        Text("Zugriff anfragen").fontWeight(.semibold).foregroundStyle(isAsking ? Theme.text : Theme.onAccent)
                    }
                    .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.glassProminent).disabled(isAsking)
                if let message { Text(message).font(.footnote).foregroundStyle(Theme.attention).fixedSize(horizontal: false, vertical: true) }
            }
            .padding(.vertical, Theme.Space.s)
        } header: { Text("Rechte") } footer: {
            Text("Erlaube am besten alles. Verweigerte Leserechte meldet iOS nicht, die Werte fehlen dann einfach.")
        }
        .listRowBackground(Theme.card)
    }

    private func askFirst() {
        isAsking = true
        Task {
            await model.requestHealthAccess()
            message = model.takeNotice()      // hier zeigen, der Hinweis der App läge hinter dem Blatt
            isAsking = false
        }
    }

    private var access: some View {
        Section {
            Button(action: ask) {
                HStack { Text("Zugriff anfragen"); Spacer(); if isAsking { ProgressView() } }
            }
            .disabled(isAsking)
            if let message { Text(message).font(.footnote).foregroundStyle(Theme.textSoft) }
        } header: { Text("Rechte") } footer: {
            Text("iOS fragt jede Datenart nur einmal. Später änderst du die Rechte in der Health-App: Profilbild antippen, dann „Apps“ und „Lichtstand“. Verweigerte Leserechte meldet iOS nicht, die Werte fehlen dann einfach.")
        }
        .listRowBackground(Theme.card)
    }

    private var state: some View {
        Section {
            MenueFeld(title: "Zeitraum", selection: span, options: Self.spans).disabled(model.isRefreshing)
            LabeledContent("Letzte Aktualisierung", value: lastRefresh)
            LabeledContent("Tage mit Werten", value: Format.number(Double(model.records.count)))
            if case .failed(let reason) = model.phase { Text(reason).foregroundStyle(Theme.attention) }
            Button { Task { await model.refresh() } } label: {
                HStack { Text("Jetzt aktualisieren"); Spacer(); if model.isRefreshing { ProgressView() } }
            }
            .disabled(model.isRefreshing)
        } header: { Text("Daten") } footer: {
            Text(model.data.settings.demoMode ? "Im Demo-Modus zeigt Lichtstand Beispieldaten und liest nichts aus Apple Health." : "Ein längerer Zeitraum macht das Laden langsamer.")
        }
        .listRowBackground(Theme.card)
    }

    private var lastRefresh: String {
        guard let date = model.lastRefresh else { return "Noch nie" }
        return Calendar.current.isDateInToday(date) ? "Heute, \(Format.time(date)) Uhr" : "\(KoerperText.date(DayKey(date))), \(Format.time(date)) Uhr"
    }

    private var span: Binding<Int> {
        Binding(get: { model.data.settings.historyDays }, set: { days in
            model.update(\.settings, recompute: false) { $0.historyDays = days }
            Task { await model.refresh() }
        })
    }

    private func ask() {
        isAsking = true
        Task {
            defer { isAsking = false }
            do {
                try await model.health.requestAuthorization()
                message = "Die Anfrage ist abgeschlossen."
                await model.refresh()
            } catch { message = error.localizedDescription }
        }
    }
}
