import LichtstandHealth
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Einstieg in vier Schritten: Begrüßung, Profil, Apple Health, Abschluss.
struct StartView: View {
    private enum Step: Int, CaseIterable { case welcome, profile, health, finish }

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step: Step = .welcome
    @State private var profile = UserProfile()
    @State private var hasAsked = false
    @State private var isBusy = false
    @State private var problem: String?

    init() {}

    var body: some View {
        VStack(spacing: 0) {
            header
            page.frame(maxWidth: .infinity, maxHeight: .infinity)
            buttons.padding(.horizontal, Theme.Space.xl).padding(.vertical, Theme.Space.l)
        }
        .nightBackground(step == .health ? Theme.load : (step == .profile ? Theme.sleep : Theme.recovery), strength: 0.26)
    }

    private var header: some View {
        ZStack {
            HStack(spacing: 6) {
                ForEach(Step.allCases, id: \.self) { item in
                    Capsule().fill(item.rawValue <= step.rawValue ? Theme.recovery : Theme.cardStrong).frame(width: 26, height: 4)
                }
            }
            .accessibilityElement(children: .ignore).accessibilityLabel("Schritt \(step.rawValue + 1) von \(Step.allCases.count)")
            HStack {
                if let previous = Step(rawValue: step.rawValue - 1) {
                    Button { go(previous) } label: { Image(systemName: "chevron.left").frame(width: 28, height: 28) }
                        .buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel("Zurück").disabled(isBusy)
                }
                Spacer()
            }
        }
        .frame(minHeight: 48).padding(.horizontal, Theme.Space.l).padding(.top, Theme.Space.s)
    }

    @ViewBuilder private var page: some View {
        switch step {
        case .welcome: welcome
        case .profile: profilePage
        case .health: healthPage
        case .finish: finishPage
        }
    }

    // MARK: Seiten

    private var welcome: some View {
        StartSeite(title: "Willkommen bei Lichtstand", text: "Der Falter zeigt dir, wie viel Licht heute in dir steckt.") {
            MothMark().frame(width: 120, height: 120).frame(maxWidth: .infinity)
        } content: {
            StartPunkt(symbol: "moon.stars.fill", color: Theme.sleep, title: "Schlaf", text: "Wie gut deine Nacht zu deinem Bedarf passte.")
            StartPunkt(symbol: "sun.max.fill", color: Theme.recovery, title: "Erholung", text: "Wie bereit dein Körper heute ist.")
            StartPunkt(symbol: "flame.fill", color: Theme.load, title: "Belastung", text: "Wie viel du ihm zumutest und wie viel gut tut.")
            StartPunkt(symbol: "iphone", color: Theme.textSoft, title: "Auf deinem iPhone", text: "Alle Werte werden hier berechnet. Es gibt kein Konto und keinen Lichtstand-Server.")
        }
    }

    private var profilePage: some View {
        StartSeite(title: "Ein paar Angaben", text: "Nur, was die Rechnung braucht. Alles ist freiwillig und später änderbar.") {
            EmptyView()
        } content: {
            StartFeld(note: "Für Pulszonen, Schlafbedarf und biologisches Alter. Ohne Datum gibt es kein biologisches Alter.") {
                GeburtsdatumFeld(date: $profile.birthDate)
            }
            StartFeld(note: "Vergleichswerte für Tiefschlaf und Ausdauer unterscheiden sich nach Geschlecht. Ohne Angabe gelten mittlere Werte.") {
                GeschlechtFeld(sex: $profile.sex)
            }
            StartFeld(note: "Für dein Kalorienziel.") {
                ZahlFeld(title: "Größe", unit: "cm", range: 100...230, value: $profile.heightCm)
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var healthPage: some View {
        StartSeite(title: "Apple Health verbinden", text: HealthGateway.isAvailable
                   ? "Lichtstand liest deine Messwerte aus Apple Health und schreibt nur, was du hier einträgst."
                   : "Auf diesem Gerät gibt es kein Apple Health. Du kannst Lichtstand mit Beispieldaten ansehen.") {
            Image(systemName: "heart.text.square").font(.system(size: 72)).foregroundStyle(Theme.load).frame(maxWidth: .infinity).accessibilityHidden(true)
        } content: {
            if HealthGateway.isAvailable {
                StartPunkt(symbol: "arrow.down.circle", color: Theme.sleep, title: "Lesen", text: "Schlaf, Puls, Herzfrequenzvariabilität, Atmung, Trainings, Aktivität und Körperwerte.")
                StartPunkt(symbol: "arrow.up.circle", color: Theme.recovery, title: "Schreiben", text: "Trainings, Wasser, Koffein, Ernährung und Gewicht aus deinen Einträgen.")
                Text("Erlaube am besten alles. Verweigerst du das Lesen einer Datenart, sagt iOS uns das nicht. Der Wert fehlt dann einfach.")
                    .font(.footnote).foregroundStyle(Theme.textSoft)
                if hasAsked { Label("Anfrage abgeschlossen", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.good) }
            }
            if let problem { Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.attention) }
        }
    }

    private var finishPage: some View {
        StartSeite(title: "Alles bereit", text: "Schlaf und Belastung siehst du sofort, wenn Werte da sind. Erholung und Stress brauchen mindestens zwei Nächte mit der Apple Watch.") {
            HStack(alignment: .bottom, spacing: Theme.Space.m) {
                LightWindow(value: 72, color: Theme.sleep, showsNumber: false).frame(width: 54, height: 92)
                LightWindow(value: 88, color: Theme.recovery, showsNumber: false).frame(width: 68, height: 116)
                LightWindow(value: 46, color: Theme.load, showsNumber: false).frame(width: 54, height: 92)
            }
            .frame(maxWidth: .infinity).accessibilityHidden(true)
        } content: {
            StartPunkt(symbol: "applewatch", color: Theme.sleep, title: "Nachts tragen", text: "Lade die Uhr am besten abends kurz auf, dann misst sie die ganze Nacht.")
            StartPunkt(symbol: "sparkles", color: Theme.recovery, title: "Erst einmal umsehen?", text: "Mit Beispieldaten siehst du alle Seiten gefüllt. In den Einstellungen wechselst du jederzeit zu deinen eigenen.")
        }
    }

    // MARK: Knöpfe

    @ViewBuilder private var buttons: some View {
        VStack(spacing: Theme.Space.m) {
            switch step {
            case .welcome: primary("Los geht’s") { go(.profile) }
            case .profile: primary("Weiter") { go(.health) }
            case .health:
                if HealthGateway.isAvailable && !hasAsked {
                    primary("Zugriff erlauben", action: askHealth)
                    secondary("Später") { go(.finish) }
                } else {
                    primary("Weiter") { go(.finish) }
                }
            case .finish:
                if HealthGateway.isAvailable {
                    primary("Lichtstand öffnen") { finish(demo: false) }
                    secondary("Mit Beispieldaten ansehen") { finish(demo: true) }
                } else {
                    primary("Mit Beispieldaten ansehen") { finish(demo: true) }
                }
            }
        }
    }

    private func primary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                Text(title).fontWeight(.semibold).foregroundStyle(Theme.onAccent).opacity(isBusy ? 0 : 1)
                if isBusy { ProgressView().tint(Theme.text) }
            }
            .frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.glassProminent).disabled(isBusy)
    }

    private func secondary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).foregroundStyle(Theme.text).frame(maxWidth: .infinity, minHeight: 36) }.buttonStyle(.glass).disabled(isBusy)
    }

    private func go(_ next: Step) {
        problem = nil
        if reduceMotion { step = next } else { withAnimation(.smooth(duration: 0.35)) { step = next } }
    }

    private func askHealth() {
        isBusy = true; problem = nil
        Task {
            defer { isBusy = false }
            do { try await model.health.requestAuthorization(); hasAsked = true; go(.finish) } catch { problem = error.localizedDescription }
        }
    }

    private func finish(demo: Bool) {
        isBusy = true
        // Auch vor den Beispieldaten sichern, damit das Profil beim späteren Umschalten schon da ist.
        let entered = profile
        if demo { model.update(\.profile, recompute: false) { $0 = entered } }
        Task {
            await model.finishOnboarding(profile: entered, demo: demo)
            isBusy = false
        }
    }
}

private struct StartSeite<Art: View, Content: View>: View {
    let title: String, text: String, art: Art, content: Content

    init(title: String, text: String, @ViewBuilder art: () -> Art, @ViewBuilder content: () -> Content) {
        self.title = title; self.text = text; self.art = art(); self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                art.padding(.vertical, Theme.Space.l)
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    Text(title).font(.pageTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                    Text(text).foregroundStyle(Theme.textSoft)
                }
                VStack(alignment: .leading, spacing: Theme.Space.l) { content }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(Theme.Space.xl)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// Eingabekarte mit Erklärung darunter.
private struct StartFeld<Field: View>: View {
    let note: String, field: Field

    init(note: String, @ViewBuilder field: () -> Field) { self.note = note; self.field = field() }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            VStack(alignment: .leading, spacing: 0) { field }
                .padding(.horizontal, Theme.Space.l).padding(.vertical, Theme.Space.xs)
                .glassCard(padding: 0)
            Text(note).font(.footnote).foregroundStyle(Theme.textSoft).padding(.horizontal, Theme.Space.l)
        }
    }
}

private struct StartPunkt: View {
    let symbol: String, color: Color, title: String, text: String

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.l) {
            Image(systemName: symbol).font(.title3).foregroundStyle(color).frame(width: 32).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(Theme.text)
                Text(text).font(.subheadline).foregroundStyle(Theme.textSoft)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
