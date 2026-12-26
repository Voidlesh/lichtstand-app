import LichtstandKit
import LichtstandUI
import SwiftUI

// Wege in den Zykluskalender und die Erklärung bei Erholung und Vitalwerten. Ist er aus, bleibt alles unsichtbar.

/// Kapsel auf Übersicht und Biologie mit den Maßen der Biomarker-Kapseln.
struct ZyklusEinstieg: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let report = model.cycle.report {
            // Ein Block: Sonst läge zwischen Überschrift und Kapsel der Abstand zweier Abschnitte.
            VStack(alignment: .leading, spacing: Abstand.header) {
                // Eigene Überschrift: sonst gehört die Kapsel scheinbar zum Abschnitt darüber.
                SectionHeader("Dein Zyklus")
                NavigationLink { ZyklusView() } label: { ZyklusKapsel(report: report) }.buttonStyle(.card)
            }
        }
    }
}

/// Reine Ansicht: Der Bericht kommt von außen.
struct ZyklusKapsel: View {
    let report: CycleReport

    var body: some View {
        let fraction = report.estimate.flatMap { estimate in report.cycleDay(report.today).map { min(Double($0) / Double(max(estimate.length, 1)), 1) } } ?? 0
        return HStack(spacing: 15) {
            IconRing("calendar", color: Theme.food, fraction: fraction).frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 1) {
                Text("Zyklus").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                Text.ganz(ZyklusText.capsule(report)).font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSoft)
            }
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").font(.subheadline.weight(.medium)).foregroundStyle(Theme.textFaint).accessibilityHidden(true)
        }
        .padding(.leading, 13).padding(.trailing, 20).padding(.vertical, 10).frame(minHeight: 78)
        .glassCard(padding: 0, radius: 39).accessibilityElement(children: .combine)
    }
}

/// Journalzeile „Periode“, öffnet die Kacheln des gewählten Tages.
struct ZyklusZeile: View {
    let day: DayKey
    @Environment(AppModel.self) private var model
    /// Tag des offenen Blatts. Er bleibt, auch über Mitternacht.
    @State private var entered: DayKey?

    var body: some View {
        Button { entered = day } label: {
            TagebuchReihe(emoji: "🩸", title: "Periode und Blutung") {
                TagebuchWert(model.cycle.report?.marks[day].map(ZyklusText.journal) ?? "–")
                ArrowBox()
            }
        }
        .buttonStyle(.card)
        .sheet(item: $entered) { ZyklusEintragBlatt(day: $0) }
    }
}

struct ZyklusEintragBlatt: View {
    let day: DayKey
    @State private var showsCalendar = false

    var body: some View {
        // So hoch wie Kacheln und „Zum Kalender“; der Kalender selbst braucht die volle Höhe.
        TagebuchBlatt(title: "Periode und Blutung", detents: [.large], fitsContent: !showsCalendar) {
            ZyklusAuswahl(day: day)
            Button { showsCalendar = true } label: {
                HStack { Text.ganz("Zum Kalender").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text); Spacer(); ArrowBox() }.rowCard()
            }
            .buttonStyle(.card)
            .navigationDestination(isPresented: $showsCalendar) { ZyklusView(isInSheet: true) }
        } actions: { EmptyView() }
    }
}

/// Die Einstellungen als Blatt, z. B. aus „Einträge verwalten“.
struct ZyklusBlatt: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZyklusEinstellungenView()
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } } }
        }
    }
}

/// Liest den Bericht und zeigt die Erklärkarte nur, wenn ein Wert zur zweiten Zyklushälfte passt.
struct ZyklusHinweis: View {
    let vitals: [VitalReport]
    var only: VitalReport.Kind?
    @Environment(AppModel.self) private var model

    var body: some View {
        if let report = model.cycle.report {
            let kinds = CycleModel.explained(vitals, phase: report.phase(model.selectedDay)).filter { only == nil || $0 == only }
            if !kinds.isEmpty { ZyklusErklaerung(kinds: kinds, comparison: report.comparison, isToday: model.selectedDay == .today) }
        }
    }
}

/// Eigene Ansicht, nie Teil der Berichtstexte: Die gehen an den Coach.
struct ZyklusErklaerung: View {
    let kinds: [VitalReport.Kind], comparison: [CycleReport.Comparison]
    let isToday: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Label {
                Text.ganz("Zweite Zyklushälfte").font(.headline).foregroundStyle(Theme.text)
            } icon: { Image(systemName: "calendar").foregroundStyle(Theme.food) }
            paragraph(isToday ? "Heute bist du wahrscheinlich in der zweiten Zyklushälfte." : "An diesem Tag warst du wahrscheinlich in der zweiten Zyklushälfte.")
            ForEach(kinds, id: \.self) { kind in paragraph(line(kind)) }
            paragraph("Ein auffälliger Wert kann auch einen anderen Grund haben, etwa einen Infekt. Die Erholung ist nicht angepasst.")
        }
        .glassCard()
        .accessibilityElement(children: .combine)
    }

    private func paragraph(_ text: String) -> some View {
        Text.ganz(text).font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
    }

    /// Verglichen wird nur, wenn der eigene Schnitt zur Aussage passt. Sonst steht dort nur der eigene Wert.
    private func line(_ kind: VitalReport.Kind) -> String {
        let name = ZyklusText.name(kind)
        let general = switch kind {
        case .wristTemperature: "Die Handgelenktemperatur ist dann oft höher."
        case .restingHeartRate: "Der Ruhepuls ist dann oft etwas höher."
        default: "Die Variabilität (HRV) kann dann niedriger sein."
        }
        guard let own = comparison.first(where: { $0.kind == kind }) else { return general }
        let value = ZyklusText.difference(own.difference, kind)
        let fits = value != "kaum Unterschied" && (kind == .hrv ? own.difference < 0 : own.difference > 0)
        return fits ? "\(general) Bei dir zuletzt \(value)." : "\(name): bei dir zuletzt \(value) gegenüber der ersten Hälfte."
    }
}
