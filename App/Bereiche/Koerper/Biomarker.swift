import LichtstandKit
import LichtstandUI
import SwiftUI

extension BioAgeReport.Marker.Group {
    var koerperName: String {
        switch self { case .sleep: "Schlaf"; case .activity: "Aktivität"; case .fitness: "Fitness"; case .body: "Körper"; case .habits: "Gewohnheiten" }
    }
    var koerperSymbol: String {
        switch self { case .sleep: "moon.fill"; case .activity: "figure.run"; case .fitness: "heart.fill"; case .body: "figure"; case .habits: "leaf.fill" }
    }
}

extension BioAgeReport.Marker {
    var koerperEffect: String {
        if !isMeasured { return "nicht gemessen" }
        return abs(years) < 0.05 ? "neutral" : KoerperText.difference(years)
    }
    var koerperColor: Color { isMeasured ? KoerperText.color(years) : Theme.textFaint }
}

extension BioAgeReport {
    var trustColor: Color { confidence >= 0.8 ? Theme.good : Theme.attention }
    var trustNote: String {
        switch confidence {
        case 0.995...: "Alles ist gemessen"
        case 0.8...: "Fast alles ist gemessen"
        case 0.55..<0.8: "Einige Werte fehlen oder haben Lücken"
        default: "Viele Werte fehlen oder haben Lücken"
        }
    }
}

/// Alle Marker eines Bereichs zusammen.
struct BiomarkerSumme {
    let group: BioAgeReport.Marker.Group, markers: [BioAgeReport.Marker]

    private var measured: Int { markers.filter(\.isMeasured).count }
    private var years: Double { markers.reduce(0) { $0 + $1.years } }
    /// Je Wirkung ein Stück des Rings, so lang wie ihr Anteil an den Markern. Nicht gemessene bleiben dunkel.
    var ring: [IconRing.Part] {
        let found = markers.filter(\.isMeasured)
        let counts = [(Theme.accent, found.filter { $0.years <= -0.05 }.count), (Theme.attention, found.filter { $0.years >= 0.05 }.count), (Theme.textSoft, found.filter { abs($0.years) < 0.05 }.count)]
        return counts.filter { $0.1 > 0 }.map { IconRing.Part($0.0, Double($0.1) / Double(markers.count)) }
    }
    var measuredText: String { "\(measured) von \(markers.count) Werten gemessen" }
    var text: String { measured == 0 ? "Nicht gemessen" : (abs(years) < 0.05 ? "Kein Unterschied" : KoerperText.difference(years)) }
    var color: Color { measured == 0 ? Theme.textFaint : KoerperText.color(years) }
}

/// Die Marker eines Bereichs mit ihrem Beitrag.
struct BiomarkerGruppeView: View {
    let group: BioAgeReport.Marker.Group, markers: [BioAgeReport.Marker]

    var body: some View {
        let summary = BiomarkerSumme(group: group, markers: markers)
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                BiomarkerKopf(symbol: group.koerperSymbol, ring: summary.ring, title: summary.text, note: summary.measuredText, color: summary.color)
                    .padding(.bottom, Theme.Space.l)
                ForEach(markers) { marker in
                    NavigationLink { MarkerDetailView(marker: marker) } label: { MarkerKarte(marker: marker) }.buttonStyle(.card)
                }
                Text.ganz("Der Ring zeigt, wie viele Werte dich jünger (grün) oder älter (orange) machen. Hellgrau heißt ohne Unterschied, dunkel nicht gemessen. Überschneiden sich Marker, zählt der schwächere nur teilweise.").font(.footnote).foregroundStyle(Theme.textFaint)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, Theme.Space.xs)
            }
            .padding(Theme.Space.l)
        }
        .pageBackground(summary.color)
        .navigationTitle(group.koerperName).navigationBarTitleDisplayMode(.inline)
    }
}

/// Großer Ring mit Ergebnis, Kopf der Bereichs- und Markerseiten.
struct BiomarkerKopf: View {
    let symbol: String, ring: [IconRing.Part], title: String, note: String, color: Color

    var body: some View {
        VStack(spacing: 2) {
            IconRing(symbol, color: color, parts: ring).frame(width: 116, height: 116).padding(.bottom, Theme.Space.m)
            Text.ganz(title).scaledFigure(26, relativeTo: .title).foregroundStyle(color)
            Text.ganz(note).font(.subheadline).foregroundStyle(Theme.textSoft)
        }
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
}

/// Ein Marker als Karte: Name, Messwert, Beitrag in Jahren.
struct MarkerKarte: View {
    let marker: BioAgeReport.Marker

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: 3) {
                Text.ganz(marker.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textSoft)
                Text.ganz(marker.isMeasured ? marker.valueText : "Keine Messwerte").scaledFigure(19, relativeTo: .headline).foregroundStyle(marker.isMeasured ? Theme.text : Theme.textFaint)
                if marker.isMeasured { Text.ganz(marker.koerperEffect).font(.footnote.weight(.semibold)).foregroundStyle(marker.koerperColor) }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "arrow.right").font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSoft).accessibilityHidden(true)
        }
        .glassCard().accessibilityElement(children: .combine)
    }
}

/// Erklärt die Prozentzahl und zeigt, welche Marker fehlen.
struct VertrauenBlatt: View {
    let report: BioAgeReport

    var body: some View {
        let missing = report.markers.filter { !$0.isMeasured }, measured = report.markers.filter(\.isMeasured)
        KoerperBlatt(title: "Vertrauen") {
            BiomarkerKopf(symbol: "checkmark.seal.fill", ring: [.init(report.trustColor, report.confidence)], title: Format.percent(report.confidence), note: report.trustNote, color: report.trustColor)
            Text.ganz("Die Zahl sagt, wie vollständig deine Messwerte der vier Wochen vor dem \(KoerperText.date(report.asOf)) sind. Je höher sie ist, desto verlässlicher ist dein biologisches Alter. Die meisten Werte zählen voll, wenn sie an mindestens 20 Tagen gemessen sind.")
                .font(.subheadline).foregroundStyle(Theme.textSoft)
            if !missing.isEmpty {
                SectionHeader("Das fehlt noch")
                VStack(spacing: Theme.Space.s) {
                    ForEach(missing) { marker in
                        NavigationLink { MarkerDetailView(marker: marker) } label: {
                            HStack { Text.ganz(marker.name).foregroundStyle(Theme.text).multilineTextAlignment(.leading); Spacer(minLength: Theme.Space.s); ArrowBox() }.rowCard()
                        }
                        .buttonStyle(.card)
                    }
                }
            }
            if !measured.isEmpty {
                SectionHeader("Gemessen")
                VStack(alignment: .leading, spacing: Theme.Space.m) {
                    ForEach(measured) { marker in
                        Label { Text.ganz(marker.name).foregroundStyle(Theme.text) } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.good) }.labelStyle(ZeichenUeberText()).font(.subheadline)
                    }
                }
                .glassCard()
            }
            Text.ganz("Eine Schätzung aus deinen Alltagswerten, kein medizinischer Befund.").font(.footnote).foregroundStyle(Theme.textFaint)
        }
    }
}

/// Blatt für Erklärungen: Titel, Schließen, scrollbarer Inhalt.
struct KoerperBlatt<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) { content }
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(Theme.Space.l)
            }
            .pageBackground()
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } } }
        }
        .blattHoehe([.medium, .large]).presentationDragIndicator(.visible)
    }
}
