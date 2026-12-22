import LichtstandKit
import LichtstandUI
import SwiftUI

/// Hauptseite „Körper“: biologisches Alter, seine Marker und alle Verläufe.
struct KoerperView: View {
    @Environment(AppModel.self) private var model
    @State private var showsProfile = false

    init() {}

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    Text("Körper").font(.pageTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                    content
                }
                .padding(.horizontal, Theme.Space.l).padding(.bottom, Theme.Space.xxl)
            }
            .nightBackground(Theme.sleep)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { HauptToolbar() }
            .refreshable { await model.refresh() }
            .navigationDestination(isPresented: $showsProfile) { ProfilView() }
        }
    }

    @ViewBuilder private var content: some View {
        if case .failed(let reason) = model.phase, model.output.days.isEmpty {
            EmptyNote(symbol: "exclamationmark.triangle", title: "Daten konnten nicht geladen werden", text: reason, actionTitle: "Erneut versuchen") {
                Task { await model.refresh() }
            }
        } else if model.output.days.isEmpty, model.isRefreshing {
            ProgressView("Daten werden geladen").foregroundStyle(Theme.textSoft).frame(maxWidth: .infinity, minHeight: 300)
        } else {
            if let report = model.output.bioAge {
                AltersKarte(report: report)
                MarkerListe(report: report)
            } else {
                BioAlterFehlt(showProfile: { showsProfile = true })
            }
            VerlaufListe()
        }
    }
}

/// Große Zahl, Skala, Unterschied, Woche, Sicherheit, nächstes Update.
private struct AltersKarte: View {
    let report: BioAgeReport

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Biologisches Alter").font(.subheadline).foregroundStyle(Theme.textSoft)
                Text(Format.number(report.biological, digits: 1)).font(.figure(64)).foregroundStyle(Theme.text)
                Text(differenceSentence).font(.headline).foregroundStyle(differenceColor).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            AltersSims(chronological: report.chronological, biological: report.biological)
            facts
        }
        .glassCard(padding: Theme.Space.xl)
    }

    private var differenceSentence: String {
        if abs(report.delta) < 0.5 { return "Etwa so alt wie im Kalender" }
        return "\(KoerperText.years(report.delta)) \(report.delta < 0 ? "jünger" : "älter") als im Kalender"
    }
    private var differenceColor: Color { abs(report.delta) < 0.5 ? Theme.text : (report.delta < 0 ? Theme.good : Theme.attention) }

    private var weekText: String {
        guard let change = report.weekChange else { return "Noch keine Vorwoche" }
        if abs(change) < 0.05 { return "Unverändert" }
        return "\(KoerperText.years(change)) \(change < 0 ? "jünger" : "älter")"
    }

    private var confidenceWord: String {
        switch report.confidence { case 0.8...: "Hoch"; case 0.55..<0.8: "Mittel"; default: "Niedrig" }
    }

    private var facts: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            fact("Zur Vorwoche", weekText)
            Divider().overlay(Theme.line)
            VStack(alignment: .leading, spacing: 6) {
                fact("Sicherheit", "\(confidenceWord), \(Format.percent(report.confidence))")
                LevelBar(value: report.confidence, color: Theme.sleep)
                Text("Zeigt, wie vollständig deine Messwerte der letzten vier Wochen sind. \(report.confidenceNote)").font(.footnote).foregroundStyle(Theme.textFaint).fixedSize(horizontal: false, vertical: true)
            }
            Divider().overlay(Theme.line)
            fact("Stand", KoerperText.date(report.asOf))
            fact("Nächstes Update", KoerperText.date(report.nextUpdate))
            Text("Eine Schätzung aus deinen Alltagswerten, kein medizinischer Befund.").font(.footnote).foregroundStyle(Theme.textFaint)
        }
    }

    private func fact(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(Theme.textSoft)
            Spacer(minLength: Theme.Space.m)
            Text(value).foregroundStyle(Theme.text).multilineTextAlignment(.trailing)
        }
        .font(.subheadline).accessibilityElement(children: .combine)
    }
}

// MARK: Marker

extension BioAgeReport.Marker.Group {
    var koerperName: String {
        switch self { case .sleep: "Schlaf"; case .activity: "Aktivität"; case .fitness: "Fitness"; case .body: "Körper"; case .habits: "Gewohnheiten" }
    }
    var koerperSymbol: String {
        switch self { case .sleep: "moon.stars.fill"; case .activity: "figure.walk"; case .fitness: "lungs.fill"; case .body: "figure.stand"; case .habits: "leaf.fill" }
    }
}

extension BioAgeReport.Marker {
    var koerperEffect: String {
        if !isMeasured { return "nicht gemessen" }
        if abs(years) < 0.05 { return "neutral" }
        return "\(KoerperText.years(years)) \(years < 0 ? "jünger" : "älter")"
    }
    var koerperColor: Color {
        if !isMeasured { return Theme.textFaint }
        return abs(years) < 0.05 ? Theme.text : (years < 0 ? Theme.good : Theme.attention)
    }
}

private struct MarkerListe: View {
    let report: BioAgeReport

    var body: some View {
        SectionHeader("Was dein Alter bewegt")
        ForEach(BioAgeReport.Marker.Group.allCases, id: \.self) { group in
            let markers = report.markers.filter { $0.group == group }
            if !markers.isEmpty { MarkerGruppe(group: group, markers: markers) }
        }
    }
}

private struct MarkerGruppe: View {
    let group: BioAgeReport.Marker.Group, markers: [BioAgeReport.Marker]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label(group.koerperName, systemImage: group.koerperSymbol).font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSoft)
                .padding(.bottom, Theme.Space.s).accessibilityAddTraits(.isHeader)
            ForEach(markers) { marker in
                NavigationLink { MarkerDetailView(marker: marker) } label: { MarkerZeile(marker: marker) }.buttonStyle(.plain)
                if marker.id != markers.last?.id { Divider().overlay(Theme.line) }
            }
        }
        .glassCard()
    }
}

private struct MarkerZeile: View {
    let marker: BioAgeReport.Marker

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text(marker.name).foregroundStyle(Theme.text)
                Text(marker.isMeasured ? marker.valueText : "Keine Messwerte").font(.footnote).foregroundStyle(Theme.textFaint)
            }
            Spacer(minLength: Theme.Space.s)
            Text(marker.koerperEffect).font(.subheadline.monospacedDigit()).foregroundStyle(marker.koerperColor).multilineTextAlignment(.trailing)
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Theme.textFaint).accessibilityHidden(true)
        }
        .frame(minHeight: 52).contentShape(.rect).accessibilityElement(children: .combine)
    }
}

// MARK: Ohne Bericht

private struct BioAlterFehlt: View {
    let showProfile: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.data.profile.birthDate == nil {
            EmptyNote(symbol: "calendar", title: "Geburtsdatum fehlt",
                      text: "Dein biologisches Alter wird mit deinem Kalenderalter verglichen. Dafür braucht Lichtstand dein Geburtsdatum.",
                      actionTitle: "Geburtsdatum eintragen", action: showProfile)
        } else if let age = model.data.profile.age(), age < 18 {
            EmptyNote(symbol: "figure.stand", title: "Erst ab 18 Jahren",
                      text: "Die Vergleichswerte stammen aus Studien mit Erwachsenen. Unter 18 wäre das Ergebnis falsch, deshalb zeigt Lichtstand keins. Stimmt dein Geburtsdatum nicht, ändere es im Profil.",
                      actionTitle: "Profil öffnen", action: showProfile)
        } else {
            EmptyNote(symbol: "calendar.badge.clock", title: "Noch zu wenige Messwerte", text: progressText, actionTitle: "Neu laden") {
                Task { await model.refresh() }
            }
        }
    }

    /// Der Bericht entsteht montags aus den 28 Tagen davor.
    private var progressText: String {
        let weekday = (Calendar.current.component(.weekday, from: Date()) + 5) % 7   // 0 = Montag
        let monday = DayKey.today.adding(-weekday)
        let measured = (1...28).filter { offset in
            guard let record = model.record(monday.adding(-offset)) else { return false }
            return record.sleep != nil || record.steps != nil || !record.heartRate.isEmpty
        }.count
        let next = KoerperText.date(monday.adding(7))
        if measured < 20 {
            return "In den vier Wochen vor dem \(KoerperText.date(monday)) gab es an \(measured) von 28 Tagen Messwerte, nötig sind 20. Trage die Apple Watch auch nachts. Die nächste Berechnung ist am \(next)."
        }
        return "Für ein Ergebnis müssen mindestens vier Bereiche messbar sein, zum Beispiel Schlaf, Schritte, Ruhepuls und VO₂max. Prüfe, ob Lichtstand sie in Apple Health lesen darf. Die nächste Berechnung ist am \(next)."
    }
}

// MARK: Verläufe

private struct VerlaufListe: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        SectionHeader("Verläufe") { Text("30 Tage") }
        VStack(spacing: 0) {
            ForEach(TrendMetric.allCases) { metric in
                NavigationLink { VerlaufView(metric: metric) } label: { VerlaufZeile(metric: metric, series: TrendSeries(metric, days: 30, model: model)) }
                    .buttonStyle(.plain)
                if metric != TrendMetric.allCases.last { Divider().overlay(Theme.line) }
            }
        }
        .glassCard()
    }
}

private struct VerlaufZeile: View {
    let metric: TrendMetric, series: TrendSeries

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            Image(systemName: metric.symbol).foregroundStyle(metric.color).frame(width: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(metric.name).foregroundStyle(Theme.text)
                Text(series.points.last.map { metric.text($0.value) } ?? "Keine Werte").font(.footnote.monospacedDigit()).foregroundStyle(Theme.textSoft)
            }
            Spacer(minLength: Theme.Space.s)
            if series.points.count > 1 { MiniVerlauf(values: series.points.map(\.average), color: metric.color).frame(width: 72, height: 26) }
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Theme.textFaint).accessibilityHidden(true)
        }
        .frame(minHeight: 56).contentShape(.rect).accessibilityElement(children: .combine)
    }
}
