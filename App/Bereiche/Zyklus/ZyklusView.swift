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
        .onNewDay { previous in if selected == previous { selected = .today } }
    }

    @ViewBuilder private var pageActions: some View {
        Button("Zyklus einstellen", systemImage: "slider.horizontal.3") { showsSettings = true }
        Button("Wie wird geschätzt?", systemImage: "function") { showsMath = true }
    }

    @ViewBuilder private func content(_ report: CycleReport) -> some View {
        if model.cycle.needsAccess { access }
        if let problem = model.cycle.problem {
            EmptyNote(symbol: "exclamationmark.triangle", title: "Laden fehlgeschlagen", text: problem, actionTitle: "Erneut versuchen") {
                Task { await model.refresh() }
            }
        } else if !model.cycle.isLoaded {
            ProgressView("Einträge werden geladen").frame(maxWidth: .infinity).padding(Theme.Space.l)
        }
        ZyklusAuswahl(day: selected)
        ZyklusStandKarte(report: report)
        if !report.comparison.isEmpty { ZyklusVergleich(comparison: report.comparison) }
        ZyklusVerlauf(report: report)
        Text(ZyklusText.footnote).font(.footnote).foregroundStyle(Theme.textFaint)
            .fixedSize(horizontal: false, vertical: true).padding(.horizontal, Theme.Space.xs)
    }

    private var access: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text(ZyklusText.localOnly).font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
            Button("Zugriff anfragen") { Task { await model.requestCycleAccess() } }.buttonStyle(.main)
        }
        .glassCard()
    }
}
