import LichtstandUI
import SwiftUI

/// Verständliche Erklärung der Berechnungen. Muss zu Packages/LichtstandKit/Sources/LichtstandKit/Rechnung passen.
struct RechnungView: View {
    private struct Topic: Identifiable {
        let id: String, symbol: String, text: String
        var shares: [(name: String, percent: Int)] = []
        var own: String
    }

    private static let topics: [Topic] = [
        Topic(id: "Schlaf", symbol: "moon.stars.fill",
              text: "Jeder Teil der Nacht bekommt Punkte von 0 bis 100. Die Dauer wird mit deinem Bedarf verglichen, Tiefschlaf und REM-Schlaf mit einem Anteil davon. Fehlt ein Teil, etwa die Schlafphasen, verteilt sich sein Anteil auf die übrigen.\n\nDein Bedarf beginnt bei der Empfehlung für dein Alter. Ab 14 Nächten fließen deine längeren Nächte zu 30 Prozent ein. Nach viel Belastung kommen bis zu 30 Minuten dazu, für ein Schlafdefizit bis zu 45. Ein Nickerchen zieht die Hälfte seiner Dauer ab, höchstens 45 Minuten. Bist du in der Nacht länger wach, zählen beide Schlafblöcke zusammen, wenn die Pause zwischen 22 und 8 Uhr liegt und höchstens drei Stunden dauert.",
              shares: [("Schlafdauer", 50), ("Tiefschlaf", 12), ("REM-Schlaf", 12), ("Schlafeffizienz", 9), ("Durchschlafen", 9), ("Pulsabsenkung", 8)],
              own: "Die Anteile, die Punktekurven und die Zuschläge."),
        Topic(id: "Erholung", symbol: "sun.max.fill",
              text: "Die Werte der letzten Nacht werden mit deinen eigenen der 60 Tage davor verglichen, nicht mit denen anderer Menschen. Ein Tag, an dem Herzfrequenzvariabilität und Puls genau wie üblich sind, bringt für beide 58 Punkte. Die Rechnung beginnt nach zwei Nächten und ist nach 30 Nächten vollständig gestützt.",
              shares: [("Herzfrequenzvariabilität", 40), ("Schlafwert", 25), ("Puls im Schlaf", 20), ("Atemfrequenz", 7), ("Handgelenktemperatur", 5), ("Sauerstoffsättigung", 3)],
              own: "Die Anteile und wie stark eine Abweichung zählt."),
        Topic(id: "Belastung", symbol: "flame.fill",
              text: "Beim Training zählt jede Minute mit der Nummer ihrer Pulszone, eine Minute in Zone 4 also vierfach. Dieses Verfahren stammt von Edwards. Puls, der kaum über deinem Ruhepuls liegt, zählt nicht. Bei Trainings, die mehr als 60 Tage zurückliegen, schätzt Lichtstand die Zonen aus dem Durchschnittspuls. Ohne Puls rechnet Lichtstand mit Dauer mal gefühlter Anstrengung. Kraftsätze zählen nach Gewicht, Wiederholungen und Muskelgröße. Dazu kommt der Alltag aus Schritten oder aus Puls, der mindestens 30 Prozent des Abstands zwischen Ruhe- und Maximalpuls erreicht.\n\nAus der Summe wird ein Wert von 0 bis 100, der oben immer langsamer wächst. Dein Zielbereich liegt um den Schnitt der letzten 14 Tage, verschoben um bis zu 16 Punkte nach deiner Erholung. Liegt die Erholung unter 45 oder sind mehrere Vitalwerte auffällig, gibt es kein Ziel, sondern nur eine Obergrenze.",
              own: "Die Punkte je Kraftsatz, die Grenze von 30 Prozent, die Kurve bis 100 und die Breite des Zielbereichs."),
        Topic(id: "Stress", symbol: "waveform.path",
              text: "Für jede Viertelstunde im Wachzustand vergleicht Lichtstand deinen Puls und, wenn in der Nähe gemessen, deine Herzfrequenzvariabilität mit deinen ruhigen Zeiten der letzten 60 Tage. Trainings samt 30 Minuten danach, Schlaf und viel Bewegung bleiben außen vor. Unter 40 gilt als niedrig, ab 70 als hoch.\n\nGemessen wird körperliche Anspannung. Auch Kaffee, Hitze oder Freude können sie erhöhen.",
              own: "Die Grenzen 40 und 70 und das Verhältnis von Puls zu Variabilität."),
        Topic(id: "Energie", symbol: "bolt.fill",
              text: "Eine Reserve von 0 bis 100, die nie auf einen festen Wert zurückgesetzt wird. Schlaf füllt sie, je voller sie ist, desto langsamer. Wachsein, Stress und Belastung leeren sie. Der Stand um Mitternacht plus geladen minus verbraucht ergibt den aktuellen Wert. Die gestrichelte Vorschau nimmt einen üblichen Resttag ohne weiteres Training an.",
              own: "Das ganze Modell. Es ist eine Anschauung, keine Messung."),
        Topic(id: "Trainingsstand", symbol: "chart.line.uptrend.xyaxis",
              text: "Fitness ist der gewichtete Schnitt deiner Trainingspunkte über 42 Tage, Ermüdung der über 7 Tage. Form ist Fitness minus Ermüdung. Liegt die Ermüdung über dem 1,5-Fachen der Fitness, warnt Lichtstand vor zu schneller Steigerung.",
              own: "Die Grenzen zwischen Aufbau, Halten und Entlastung."),
        Topic(id: "Biologisches Alter", symbol: "hourglass",
              text: "Jeden Montag schaut Lichtstand auf die vier Wochen davor. Veröffentlichte Studien sagen, wie stark zum Beispiel Schritte oder Ruhepuls mit dem Sterberisiko zusammenhängen. Dieses Risiko wird in Jahre umgerechnet, mit der Faustregel, dass es sich etwa alle acht Lebensjahre verdoppelt.\n\nVerwandte Marker messen teils dasselbe. Deshalb zählt der stärkste voll und jeder weitere nur noch zum Teil. Das Ergebnis liegt höchstens 10 Jahre unter und 15 Jahre über deinem Kalenderalter, bei jüngeren Menschen weniger.",
              own: "Die Abschwächung verwandter Marker, die Höchstgrenzen und die Sicherheit in Prozent."),
        Topic(id: "Einblicke aus dem Tagebuch", symbol: "lightbulb.fill",
              text: "Lichtstand vergleicht Nächte nach Tagen mit einem Eintrag mit Nächten nach Tagen ohne ihn, über 90 Tage. Beide Gruppen brauchen mindestens fünf Tage. Gezeigt wird nur, was in einem statistischen Test mindestens 95 Prozent Sicherheit erreicht und auch die Korrektur für viele Vergleiche übersteht.\n\nEin Zusammenhang beweist keine Ursache.",
              own: "Die Mindestzahl an Tagen und die Schwellen."),
        Topic(id: "Kalorienziel", symbol: "fork.knife",
              text: "Dein eigenes Ziel geht vor. Sonst gilt dein mittlerer Verbrauch der letzten 14 Tage, ab drei Tagen mit Messung. Fehlt er, rechnet Lichtstand mit der Formel von Mifflin und St Jeor aus Gewicht, Größe, Alter und Geschlecht, mal 1,5. Fehlen auch diese Angaben, gilt ein Richtwert zwischen 2000 und 2500 Kilokalorien.\n\nHast du ein Gewichtsziel und kein eigenes Kalorienziel, zieht Lichtstand 300 Kilokalorien ab, solange du mehr als ein Kilo darüber liegst. Liegst du mehr als ein Kilo darunter, kommen 250 dazu. Das berechnete Ziel bleibt zwischen 1400 und 5000.",
              own: "Der Faktor 1,5, die 300 und 250 Kilokalorien und die Grenzen."),
        Topic(id: "Essensqualität", symbol: "leaf.fill",
              text: "Der Wert erscheint, sobald du ein Drittel deines Kalorienziels gegessen hast. Protein und Ballaststoffe sollen dein Ziel erreichen, Zucker, gesättigte Fette und Salz unter der Obergrenze bleiben. Verglichen wird immer mit dem Teil des Tagesziels, den du bis dahin gegessen hast. Fehlt eine Angabe, verteilt sich ihr Anteil auf die übrigen.",
              shares: [("Protein", 25), ("Ballaststoffe", 25), ("Zucker", 20), ("Gesättigte Fette", 15), ("Salz", 15)],
              own: "Die Anteile und die Punktekurven."),
        Topic(id: "Koffein", symbol: "cup.and.saucer.fill",
              text: "Die Kurve nimmt an, dass sich Koffein im Körper alle fünf Stunden halbiert. Von Mensch zu Mensch kann das stark abweichen. Kennt Lichtstand nur die Tagesmenge, nimmt es je die Hälfte eine und sechs Stunden nach dem Aufwachen an.",
              own: "Die angenommenen Uhrzeiten."),
        Topic(id: "Bestwert im Krafttraining", symbol: "dumbbell.fill",
              text: "Der Bestwert ist das Gewicht, das du geschätzt genau einmal schaffst. Die Formel von Epley rechnet Gewicht mal (1 + Wiederholungen durch 30). Es zählen erledigte Sätze mit 1 bis 12 Wiederholungen, ohne Aufwärmsätze. Bei mehr Wiederholungen wird die Schätzung zu ungenau.",
              own: "Die Grenze von 12 Wiederholungen."),
        Topic(id: "Pulszonen und Normalbereiche", symbol: "heart.fill",
              text: "Deine fünf Pulszonen beginnen bei 50, 60, 70, 80 und 90 Prozent des Maximalpulses. Ohne eigene Angabe gilt die Formel 208 minus 0,7 mal Alter nach Tanaka oder der höhere Puls, den du in einem Training sicher erreicht hast. Dein Normalbereich bei Vitalwerten entsteht ab fünf Nächten aus deinen letzten 60 Tagen.",
              own: "Die Breite der Normalbereiche.")
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                Text("Wie wird gerechnet?").font(.pageTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                Text("Alles entsteht auf deinem iPhone. Wo die Forschung eine Formel hergibt, benutzt Lichtstand sie. Wo nicht, haben wir selbst etwas festgelegt. Das steht jeweils dabei, damit du die Zahlen einordnen kannst.")
                    .foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
                ForEach(Self.topics) { topic in card(topic) }
            }
            .padding(Theme.Space.l)
        }
        .nightBackground()
        .navigationBarTitleDisplayMode(.inline)
    }

    private func card(_ topic: Topic) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Label(topic.id, systemImage: topic.symbol).font(.sectionTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Text(topic.text).foregroundStyle(Theme.text)
            ForEach(topic.shares, id: \.name) { share in
                VStack(spacing: 4) {
                    HStack { Text(share.name); Spacer(); Text("\(share.percent) %").monospacedDigit() }.font(.subheadline).foregroundStyle(Theme.textSoft)
                    LevelBar(value: Double(share.percent) / 100, color: Theme.recovery)
                }
                .accessibilityElement(children: .combine)
            }
            Text("\(Text("Eigene Festlegung:").fontWeight(.medium)) \(topic.own)").font(.footnote).foregroundStyle(Theme.textSoft)
        }
        .fixedSize(horizontal: false, vertical: true).glassCard()
    }
}

/// Fremde Daten und ihre Bedingungen.
struct QuellenView: View {
    var body: some View {
        Form {
            source("Apple Health", "Schlaf, Puls, Aktivität, Trainings und Körperwerte. Lichtstand liest und schreibt nur, was du in Apple Health erlaubst.", links: [])
            source("Open-Meteo", "Wetterdaten von Open-Meteo.com, Lizenz CC BY 4.0. Übertragen wird nur dein auf etwa einen Kilometer gerundeter Standort. Den Ortsnamen liefert Apple.",
                   links: [("Open-Meteo.com", "https://open-meteo.com/"), ("Lizenz CC BY 4.0", "https://creativecommons.org/licenses/by/4.0/deed.de")])
            source("Open Food Facts", "Lebensmittel und Nährwerte von den Beitragenden zu Open Food Facts. Die Datenbank steht unter der Open Database License (ODbL). Übertragen werden nur Suchbegriff oder Strichcode. Angaben können Fehler enthalten.",
                   links: [("Open Food Facts", "https://world.openfoodfacts.org/"), ("Lizenz ODbL 1.0", "https://opendatacommons.org/licenses/odbl/1-0/")])
            source("Claude von Anthropic", "Nur mit deinem eigenen Schlüssel und deiner Zustimmung. Als Coach bekommt Claude deine Fragen und die Werte, die vor der Zustimmung aufgelistet sind. Beim Schätzen von Essen, mit eigener Zustimmung, deine Beschreibung oder dein verkleinertes Foto.", links: [("Datenschutz bei Anthropic", "https://www.anthropic.com/legal/privacy")])
        }
        .lichtForm()
        .navigationTitle("Datenquellen").navigationBarTitleDisplayMode(.inline)
    }

    private func source(_ title: String, _ text: String, links: [(name: String, address: String)]) -> some View {
        Section(title) {
            Text(text).foregroundStyle(Theme.text)
            ForEach(links, id: \.address) { link in
                if let url = URL(string: link.address) { Link(link.name, destination: url) }
            }
        }
        .listRowBackground(Theme.card)
    }
}
