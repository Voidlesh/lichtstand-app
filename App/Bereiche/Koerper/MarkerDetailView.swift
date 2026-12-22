import LichtstandKit
import LichtstandUI
import SwiftUI

/// Ein Marker des biologischen Alters: Wert, Ziel, Beitrag und Erklärung.
struct MarkerDetailView: View {
    let marker: BioAgeReport.Marker

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Label(marker.group.koerperName, systemImage: marker.group.koerperSymbol).font(.subheadline).foregroundStyle(Theme.textSoft)
                    Text(marker.name).font(.pageTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                }
                values
                explanation
                if let metric {
                    NavigationLink { VerlaufView(metric: metric) } label: {
                        Label("Verlauf ansehen", systemImage: "chart.xyaxis.line").frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .buttonStyle(.glass)
                }
            }
            .padding(Theme.Space.l)
        }
        .nightBackground(Theme.sleep)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var values: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            row("Dein Wert", marker.isMeasured ? marker.valueText : "nicht gemessen", color: Theme.text)
            Divider().overlay(Theme.line)
            row("Ziel", marker.targetText, color: Theme.text)
            Divider().overlay(Theme.line)
            row("Beitrag", marker.koerperEffect, color: marker.koerperColor)
        }
        .glassCard()
    }

    private func row(_ label: String, _ value: String, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(Theme.textSoft)
            Spacer(minLength: Theme.Space.m)
            Text(value).foregroundStyle(color).multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }

    private var explanation: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text("Warum das zählt").font(.sectionTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Text(reason).foregroundStyle(Theme.text)
            if !marker.isMeasured { Text(howToMeasure).foregroundStyle(Theme.text) }
            Text("Der Beitrag stützt sich auf Beobachtungsstudien an vielen Menschen. Er beschreibt einen Zusammenhang und sagt nichts Sicheres über dich als Einzelnen. Überschneiden sich Marker, zählt der schwächere nur teilweise.")
                .font(.footnote).foregroundStyle(Theme.textFaint)
        }
        .fixedSize(horizontal: false, vertical: true).glassCard()
    }

    private var metric: TrendMetric? {
        switch marker.id {
        case "sleepDuration": .sleepDuration
        case "steps": .steps
        case "vo2Max": .vo2Max
        case "restingHeartRate": .restingHeartRate
        case "bodyFat": .bodyFat
        default: nil
        }
    }

    private var reason: String {
        switch marker.id {
        case "sleepDuration": "In Studien haben Menschen mit sieben bis neun Stunden Schlaf das niedrigste Risiko. Deutlich weniger und deutlich mehr hängen beide mit einem höheren zusammen. Gezählt wird dein Schnitt samt Nickerchen."
        case "sleepRegularity": "Der Wert vergleicht, ob du an aufeinanderfolgenden Tagen zur gleichen Uhrzeit schläfst oder wach bist. 100 wäre jeden Tag derselbe Rhythmus. Regelmäßigkeit hängt in Studien stärker mit der Gesundheit zusammen als die reine Dauer."
        case "steps": "Mehr Schritte hängen mit einem niedrigeren Risiko zusammen. Der Nutzen wächst vor allem am Anfang und flacht später ab, ab 60 Jahren schon bei weniger Schritten."
        case "moderateMinutes": "Bewegung, bei der dein Puls bei 60 bis 79 Prozent deines Maximalpulses liegt, zum Beispiel zügiges Gehen oder lockeres Radfahren. 150 Minuten je Woche sind die übliche Empfehlung."
        case "vigorousMinutes": "Bewegung ab 80 Prozent deines Maximalpulses, zum Beispiel Intervalle oder schnelle Spiele. Schon wenige Minuten je Woche machen in Studien einen Unterschied."
        case "strengthTraining": "Krafttraining erhält Muskeln und Knochen. Der größte Nutzen liegt in Studien bei etwa 30 bis 60 Minuten je Woche."
        case "vo2Max": "Die VO₂max beschreibt, wie viel Sauerstoff dein Körper unter Last nutzen kann. Verglichen wird mit dem mittleren Wert deiner Altersgruppe und deines Geschlechts."
        case "restingHeartRate": "Ein niedriger Ruhepuls ist oft ein Zeichen für ein gut trainiertes Herz. Jeweils zehn Schläge mehr hängen in Studien mit einem etwa neun Prozent höheren Risiko zusammen."
        case "bodyFat": "Ein hoher Körperfettanteil hängt mit einem höheren Risiko zusammen, ein sehr niedriger ebenfalls. Waagen schätzen den Wert nur grob."
        case "leanMass": "Magermasse im Verhältnis zu deiner Körpergröße. Nur deutlich zu wenig zählt hier dagegen, zusätzliche Muskeln geben keinen Bonus."
        case "alcohol": "Ab ungefähr 100 Gramm reinem Alkohol je Woche sinkt in Studien die Lebenserwartung. Lichtstand rechnet mit 12 Gramm je Glas."
        case "smoking": "Rauchen ist der stärkste einzelne Faktor in dieser Liste. Gezählt wird, was du in den letzten vier Wochen eingetragen hast."
        default: "Dieser Wert fließt mit seinem Schnitt der letzten vier Wochen in dein biologisches Alter ein."
        }
    }

    private var howToMeasure: String {
        switch marker.id {
        case "sleepDuration", "sleepRegularity": "Dafür fehlen Nächte. Trage die Apple Watch beim Schlafen."
        case "steps": "Dafür fehlen Schritte. Prüfe, ob Lichtstand sie in Apple Health lesen darf."
        case "moderateMinutes", "vigorousMinutes": "Dafür fehlen Pulswerte. Trage die Apple Watch tagsüber und beim Training."
        case "strengthTraining": "Zeichne ein Training auf oder trage es nach, dann zählt auch die Zeit für Kraft."
        case "vo2Max": "Die Apple Watch schätzt den Wert bei Läufen, Wanderungen und zügigem Gehen im Freien."
        case "restingHeartRate": "Dafür fehlen Ruhepulswerte. Trage die Apple Watch über den Tag."
        case "bodyFat", "leanMass": "Trage deinen Körperfettanteil in Apple Health ein oder verbinde eine Waage."
        case "alcohol", "smoking": "Beantworte den Eintrag im Tagebuch an mindestens 14 Tagen in vier Wochen, auch wenn die Antwort null ist."
        default: "Dafür fehlen Messwerte."
        }
    }
}
