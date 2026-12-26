import LichtstandKit
import LichtstandUI
import SwiftUI

/// Zykluskalender: Monate im Kopf, darunter der gewählte Tag, der Stand und die letzten Zyklen.
struct ZyklusView: View {
    /// Im Blatt des Journals ohne „Einstellungen“, dafür müsste erst das Blatt zugehen.
    var isInSheet = false
    @Environment(AppModel.self) private var model
    @State private var selected = DayKey.today
    @State private var showsSettings = false
    @State private var showsMath = false

    var body: some View {
        ScrollView {
            if let report = model.cycle.report {
                VStack(alignment: .leading, spacing: 0) {
                    ZyklusKalender(report: report, selected: $selected)
                    VStack(alignment: .leading, spacing: Theme.Space.m) { content(report) }
                        .padding(.horizontal, Theme.Space.l).padding(.top, Theme.Space.l).padding(.bottom, Theme.Space.xxl)
                }
            } else {
                EmptyNote(symbol: "calendar", title: "Zykluskalender ist aus", text: "Schalte ihn ein, um deine Periode einzutragen.", actionTitle: "Zyklus einstellen") { showsSettings = true }
                    .padding(Theme.Space.l)
            }
        }
        .pageBackground()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if isInSheet { Menu("Mehr", systemImage: "ellipsis") { pageActions } } else { MehrMenu { pageActions } }
            }
        }
        .navigationDestination(isPresented: $showsSettings) { ZyklusEinstellungenView() }
        .navigationDestination(isPresented: $showsMath) { RechnungView.zyklus() }
        .onChange(of: model.day) { old, new in selected = selected.following(from: old, to: new) }
    }

    @ViewBuilder private var pageActions: some View {
        Button(ganz: "Zyklus einstellen", systemImage: "slider.horizontal.3") { showsSettings = true }
        Button(ganz: "Wie wird geschätzt?", systemImage: "function") { showsMath = true }
    }

    @ViewBuilder private func content(_ report: CycleReport) -> some View {
        if let problem = model.cycle.problem {
            EmptyNote(symbol: "exclamationmark.triangle", title: "Laden fehlgeschlagen", text: problem, actionTitle: "Erneut versuchen") {
                Task { await model.refresh() }
            }
        } else if !model.cycle.isLoaded {
            ProgressView(ganz: "Einträge werden geladen").frame(maxWidth: .infinity).padding(Theme.Space.l)
        }
        // Zum Anfang steht die Anleitung oben, sonst sähe man sie beim Öffnen nicht.
        if report.state == .empty { ZyklusStandKarte(report: report, needsAccess: model.cycle.needsAccess) }
        ZyklusAuswahl(day: selected)
        if report.state != .empty { ZyklusStandKarte(report: report) }
        Text.ganz(ZyklusText.footnote).font(.footnote).foregroundStyle(Theme.textFaint)
            .fixedSize(horizontal: false, vertical: true).padding(.horizontal, Theme.Space.xs)
        access
        if !report.comparison.isEmpty { ZyklusVergleich(comparison: report.comparison) }
        ZyklusVerlauf(report: report)
    }

    /// Ohne Zugriff der Knopf, bei verweigertem Schreiben mit wartenden Einträgen der Weg in die Health-App.
    @ViewBuilder private var access: some View {
        let waiting = !model.userData.isDemo && !model.userData.own.cycle.isEmpty
        if model.cycle.needsAccess || (waiting && model.cycle.writeDenied) {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                Text.ganz(model.cycle.needsAccess ? (waiting ? ZyklusText.localOnly : ZyklusText.notAsked) : ZyklusText.denied)
                    .font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
                if model.cycle.needsAccess {
                    Button(ganz: "Zugriff anfragen") { Task { await model.requestCycleAccess() } }.buttonStyle(.main)
                }
            }
            .glassCard()
        }
    }
}
