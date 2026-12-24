import LichtstandKit
import LichtstandUI
import SwiftUI

/// Hauptseite „Biologie“: biologisches Alter, seine Marker und alle Verläufe.
struct KoerperView: View {
    @Environment(AppModel.self) private var model
    @State private var showsProfile = false
    @State private var showsMath = false
    @State private var entersLab = false
    @State private var picture: AltersBild?

    init() {}

    var body: some View {
        NavigationStack {
            ScrollView { content.padding(.bottom, Theme.Space.xxl) }
                .background { BioHimmel().ignoresSafeArea() }
                .shownPage(.body)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { barItems }
                .refreshable { await model.refresh() }
                .navigationDestination(isPresented: $showsProfile) { ProfilView() }
                .navigationDestination(isPresented: $showsMath) { RechnungView() }
                .sheet(isPresented: $entersLab) { LaborEintragView() }
                .task(id: pictureKey) { picture = report.flatMap { AltersBild($0, isDemo: model.data.settings.demoMode) } }
        }
    }

    private var report: BioAgeReport? { model.output.bioAge }
    /// Das Bild zum Teilen entsteht neu, sobald sich etwas darauf ändert.
    private var pictureKey: String {
        guard let report else { return "" }
        return "\(report.asOf) \(report.biological) \(report.chronological) \(model.data.settings.demoMode)"
    }

    private var barItems: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if let picture, report != nil, !model.needsHealthAccess {
                ShareLink(item: picture, preview: SharePreview("Biologisches Alter", image: picture.image)) { Label("Teilen", systemImage: "square.and.arrow.up") }
            }
            MehrMenu {
                Button("Befund eintragen", systemImage: "testtube.2") { entersLab = true }
                Button("Wie wird gerechnet?", systemImage: "function") { showsMath = true }
            }
        }
    }

    @ViewBuilder private var content: some View {
        if let report, !model.needsHealthAccess {
            VStack(spacing: 0) {
                AltersKopf(report: report)
                section {
                    VertrauenKarte(report: report)
                    BiomarkerListe(report: report)
                    LaborAbschnitt()
                    ZyklusEinstieg()
                    VerlaufListe()
                }
                .padding(.top, Theme.Space.l)
            }
        } else {
            section {
                PageTitle("Biologie", alignment: .center).padding(.bottom, Theme.Space.l)
                withoutReport
                ZyklusEinstieg()
            }
        }
    }

    private func section(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) { content() }.padding(.horizontal, Theme.Space.l)
    }

    @ViewBuilder private var withoutReport: some View {
        if case .failed(let reason) = model.phase, model.output.days.isEmpty {
            EmptyNote(symbol: "exclamationmark.triangle", title: "Daten konnten nicht geladen werden", text: reason, actionTitle: "Erneut versuchen") {
                Task { await model.refresh() }
            }
        } else if model.needsHealthAccess {
            HealthAccessCard()
            LaborAbschnitt()
            VerlaufListe(hidesEmpty: true)
        } else if model.output.days.isEmpty, model.isRefreshing {
            ProgressView("Daten werden geladen").foregroundStyle(Theme.textSoft).frame(maxWidth: .infinity, minHeight: 300)
        } else {
            BioAlterFehlt(showProfile: { showsProfile = true })
            LaborAbschnitt()
            VerlaufListe()
        }
    }
}

// MARK: Biologisches Alter

/// Große Zahl in der Wölbung der Jahresskala, darunter das nächste Update.
private struct AltersKopf: View {
    let report: BioAgeReport
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .footnote) private var gap = 36.0

    var body: some View {
        VStack(spacing: Theme.Space.l) {
            if typeSize.isAccessibilitySize {
                figures
                scale.padding(.top, -Theme.Space.xl)
            } else {
                // Der Bogen liegt hinter den Zahlen und endet unter ihnen.
                figures.padding(.bottom, AltersBogen.foot + gap).background(alignment: .bottom) { scale }
            }
            update.padding(.horizontal, Theme.Space.l)
        }
        .padding(.top, Theme.Space.xs)
    }

    private var scale: some View { AltersBogen(chronological: report.chronological, biological: report.biological) }

    private var figures: some View {
        VStack(spacing: 0) {
            PageTitle("Biologisches Alter", subtitle: "Zum \(KoerperText.date(report.asOf))", alignment: .center)
            VStack(spacing: 2) {
                Text(Format.number(report.biological, digits: 1)).tracking(-1.5).scaledFigure(56, relativeTo: .largeTitle).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.6)
                    .overlay(alignment: .topTrailing) { if isUncertain { warning } }
                Text(AltersText.sentence(report.delta)).font(.subheadline.weight(.semibold)).foregroundStyle(AltersText.color(report.delta)).multilineTextAlignment(.center)
            }
            .padding(.top, Theme.Space.l)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Biologisches Alter \(Format.number(report.biological, digits: 1)), \(AltersText.sentence(report.delta))\(isUncertain ? ", geringe Sicherheit" : "")")
            if report.history.count > 1 {
                NavigationLink { AltersVerlaufView(report: report) } label: { WochenKapsel(change: report.weekChange) }.buttonStyle(.card)
            }
        }
        .padding(.horizontal, Theme.Space.xl).frame(maxWidth: .infinity)
    }

    private var isUncertain: Bool { report.confidence < 0.55 }
    private var warning: some View {
        Image(systemName: "exclamationmark.circle.fill").font(.system(size: 17)).foregroundStyle(Theme.onAccent, Theme.attention).offset(x: 20, y: 6)
    }

    private var update: some View {
        let days = report.nextUpdate.days(since: .today)
        let when = days <= 0 ? "heute" : days == 1 ? "morgen" : "in \(days) Tagen"
        return Text("Nächstes Update \(Text(when).foregroundStyle(Theme.text).fontWeight(.semibold))")
            .font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSoft).multilineTextAlignment(.center)
    }
}

/// Kapsel unter der Zahl: Änderung zur letzten Woche, führt zum Verlauf.
private struct WochenKapsel: View {
    let change: Double?

    var body: some View {
        HStack(spacing: 6) {
            if let change, abs(change) >= 0.05 {
                Image(systemName: change < 0 ? "arrowtriangle.down.fill" : "arrowtriangle.up.fill").font(.system(size: 9)).foregroundStyle(KoerperText.color(change)).accessibilityHidden(true)
            }
            Text(text).foregroundStyle(Theme.text)
            Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(Theme.textSoft).accessibilityHidden(true)
        }
        .font(.footnote.weight(.semibold)).padding(.horizontal, 11).padding(.vertical, Theme.Space.xs)
        .background(Theme.cardStrong.opacity(0.72), in: .capsule)
        .frame(minHeight: 44).contentShape(.rect).accessibilityElement(children: .combine).accessibilityHint("Öffnet den Verlauf")
    }

    private var text: String {
        guard let change else { return "Verlauf ansehen" }
        return abs(change) < 0.05 ? "Wie letzte Woche" : "\(Format.signed(change)) zur letzten Woche"
    }
}

/// Sätze zum Unterschied zwischen biologischem und Kalenderalter.
enum AltersText {
    static func sentence(_ delta: Double) -> String { abs(delta) < 0.5 ? "Etwa so alt wie im Kalender" : KoerperText.difference(delta) }
    static func color(_ delta: Double) -> Color { abs(delta) < 0.5 ? Theme.textSoft : KoerperText.color(delta) }
}

// MARK: Vertrauen

private struct VertrauenKarte: View {
    let report: BioAgeReport
    @State private var showsSheet = false

    var body: some View {
        let color = report.trustColor, shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        Button { showsSheet = true } label: {
            HStack(spacing: Theme.Space.m) {
                Image(systemName: "checkmark.seal.fill").font(.title3).foregroundStyle(color).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(Format.percent(report.confidence)) Vertrauen").font(.subheadline.weight(.semibold)).foregroundStyle(color)
                    Text(report.trustNote).font(.footnote).foregroundStyle(Theme.textSoft)
                }
                .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.right").font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSoft).accessibilityHidden(true)
            }
            .padding(.horizontal, Theme.Space.l).padding(.vertical, Theme.Space.m).frame(minHeight: 69)
            .background { shape.fill(Theme.card).overlay { shape.fill(color.opacity(0.13)) } }
            .overlay { shape.strokeBorder(color.opacity(0.24), lineWidth: 1) }
            .contentShape(shape).accessibilityElement(children: .combine)
        }
        .buttonStyle(.card)
        .sheet(isPresented: $showsSheet) { VertrauenBlatt(report: report) }
    }
}

// MARK: Marker

private struct BiomarkerListe: View {
    let report: BioAgeReport

    var body: some View {
        SectionHeader("Alters-Biomarker").padding(.top, Theme.Space.l)
        ForEach(BioAgeReport.Marker.Group.allCases, id: \.self) { group in
            let markers = report.markers.filter { $0.group == group }
            if !markers.isEmpty {
                NavigationLink {
                    if markers.count == 1 { MarkerDetailView(marker: markers[0]) } else { BiomarkerGruppeView(group: group, markers: markers) }
                } label: {
                    let summary = BiomarkerSumme(group: group, markers: markers)
                    RingKapsel(symbol: group.koerperSymbol, parts: summary.ring, color: summary.color, title: group.koerperName, text: summary.text)
                }
                .buttonStyle(.card)
            }
        }
        Text("Eine Schätzung aus deinen Alltagswerten, kein medizinischer Befund.").font(.footnote).foregroundStyle(Theme.textFaint)
            .fixedSize(horizontal: false, vertical: true).padding(.horizontal, Theme.Space.xs).padding(.top, 2)
    }
}

/// Kapsel mit Ring, Titel und einer Zeile darunter, für Alters-Biomarker und Laborwerte.
struct RingKapsel: View {
    let symbol: String, parts: [IconRing.Part], color: Color, title: String, text: String
    var textColor: Color? = nil

    var body: some View {
        HStack(spacing: 15) {
            IconRing(symbol, color: color, parts: parts).frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                Text(text).font(.subheadline.weight(.medium)).foregroundStyle(textColor ?? color)
            }
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").font(.subheadline.weight(.medium)).foregroundStyle(Theme.textFaint).accessibilityHidden(true)
        }
        .padding(.leading, 13).padding(.trailing, 20).padding(.vertical, 10).frame(minHeight: 78)
        .glassCard(padding: 0, radius: 39).accessibilityElement(children: .combine)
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
    /// Lässt Werte ohne Einträge ganz weg, solange Apple Health nicht verbunden ist.
    var hidesEmpty = false
    @State private var showsEmpty = false

    private struct Entry: Identifiable {
        let metric: TrendMetric, series: TrendSeries, range: ClosedRange<Double>?
        var id: String { metric.id }
        @MainActor init(_ metric: TrendMetric, model: AppModel) {
            self.metric = metric; series = TrendSeries(metric, days: 30, model: model)
            range = series.points.last.flatMap { metric.usualRange(on: $0.day, model: model) }
        }
    }

    var body: some View {
        let all = TrendMetric.allCases.map { Entry($0, model: model) }
        let filled = all.filter { !$0.series.points.isEmpty }, empty = all.filter { $0.series.points.isEmpty }
        if !filled.isEmpty || !hidesEmpty {
            SectionHeader("Verläufe") { Text("30 Tage") }.padding(.top, Theme.Space.l)
            ForEach(TrendMetric.Group.allCases) { group in card(group, filled.filter { $0.metric.group == group }) }
            if !hidesEmpty, !empty.isEmpty { emptyCard(empty) }
        }
    }

    @ViewBuilder private func card(_ group: TrendMetric.Group, _ entries: [Entry]) -> some View {
        if !entries.isEmpty {
            Text(group.rawValue).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textSoft)
                .padding(.top, Theme.Space.s).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) { rows(entries) }.padding(.vertical, 6).glassCard(padding: 0)
        }
    }

    /// Eine Zeile für alles ohne Werte. Aufgeklappt bleibt jeder Wert erreichbar, auch wenn die letzte Messung länger her ist.
    private func emptyCard(_ entries: [Entry]) -> some View {
        VStack(spacing: 0) {
            Button { withAnimation(.smooth(duration: 0.25)) { showsEmpty.toggle() } } label: {
                HStack(spacing: Theme.Space.m) {
                    Text("Ohne Werte in den letzten 30 Tagen (\(entries.count))").font(.subheadline).foregroundStyle(Theme.textSoft).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Theme.textFaint).rotationEffect(.degrees(showsEmpty ? 180 : 0)).accessibilityHidden(true)
                }
                .padding(.horizontal, Theme.Space.l).frame(minHeight: 50).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityValue(showsEmpty ? "aufgeklappt" : "zugeklappt")
            if showsEmpty { rows(entries) }
        }
        .glassCard(padding: 0).padding(.top, Theme.Space.s)
    }

    private func rows(_ entries: [Entry]) -> some View {
        ForEach(entries) { entry in
            NavigationLink { VerlaufView(metric: entry.metric) } label: { VerlaufZeile(metric: entry.metric, series: entry.series, range: entry.range) }
                .buttonStyle(.card)
            if entry.id != entries.last?.id { Divider().overlay(Theme.line).padding(.leading, 60) }
        }
    }
}

private struct VerlaufZeile: View {
    let metric: TrendMetric, series: TrendSeries, range: ClosedRange<Double>?
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Jüngster Wert. Ist er nicht von heute, steht sein Tag dabei: Der laufende Tag zählt bei Belastung oder Schritten noch nicht mit.
    private var latest: Text {
        guard let point = series.points.last else { return Text("Keine Werte") }
        let value = metric.text(point.value, lower: point.lower)
        guard point.day != .today else { return Text(value) }
        let day = point.day == DayKey.today.adding(-1) ? "gestern" : KoerperText.shortDate(point.day)
        return Text("\(value) \(Text(day).font(.footnote).foregroundStyle(Theme.textSoft))")
    }

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            Image(systemName: metric.symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(metric.color)
                .frame(width: 32, height: 32).background(metric.color.opacity(0.14), in: .circle).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(metric.shortName).font(.footnote).foregroundStyle(Theme.textSoft).accessibilityLabel(metric.name)
                latest.font(.headline.monospacedDigit())
                    .foregroundStyle(series.points.isEmpty ? Theme.textFaint : Theme.text).lineLimit(typeSize.isAccessibilitySize ? 2 : 1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if series.points.count > 1, !typeSize.isAccessibilitySize { Sparkline(series.points.map(\.value), band: range, color: metric.color).frame(width: 92, height: 34) }
            Image(systemName: "arrow.right").font(.footnote.weight(.medium)).foregroundStyle(Theme.textFaint).accessibilityHidden(true)
        }
        .padding(.horizontal, Theme.Space.l).padding(.vertical, 6).frame(minHeight: 58).contentShape(.rect).accessibilityElement(children: .combine)
    }
}
