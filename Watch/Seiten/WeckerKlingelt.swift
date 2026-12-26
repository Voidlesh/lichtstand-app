import LichtstandKit
import LichtstandUI
import SwiftUI

/// Liegt über allem, auch über einem Training: erst das Wecken, danach die Rückmeldung vom iPhone.
struct WeckerKlingelt: View {
    @Environment(WeckerUhr.self) private var wake

    var body: some View {
        Group {
            if wake.showsOutcome, wake.display.outcome != nil {
                // Bleibt die Ansicht bis nach dem Termin offen, ändert sich der Satz.
                TimelineView(.everyMinute) { time in
                    if let note = wake.display.note(now: wake.frozen ?? time.date) {
                        // „Fertig“ bleibt sichtbar: Auf kleinen Uhren weicht dafür das Symbol, bei großer Schrift scrollt nur der Text.
                        ViewThatFits(in: .vertical) {
                            inset(VStack(spacing: Theme.Space.m) { message(note); doneButton })
                            inset(VStack(spacing: Theme.Space.m) { message(note, showsSymbol: false); doneButton })
                            ScrollView { inset(message(note, showsSymbol: false)) }
                                #if DEBUG
                                .defaultScrollAnchor(Pruefansicht.startsAtBottom ? .bottom : nil)
                                #endif
                                .safeAreaInset(edge: .bottom, spacing: 0) { inset(doneButton).padding(.top, Theme.Space.m).background { bottomFade } }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    }
                }
                .ignoresSafeArea(.container, edges: .bottom)
            } else if case .ringing(let ticket) = wake.phase {
                ScrollView { inset(ringing(ticket)) }
                    #if DEBUG
                    .defaultScrollAnchor(Pruefansicht.startsAtBottom ? .bottom : nil)
                    #endif
            }
        }
        .background { NightGlow(color: Theme.sleep) }
    }
    private func inset(_ content: some View) -> some View {
        content.frame(maxWidth: .infinity).padding(.horizontal, Theme.Space.s).padding(.bottom, Theme.Space.s)
    }

    /// Die beiden Knöpfe liegen weit auseinander: Der eine schaltet das iPhone aus, der andere nicht.
    @ViewBuilder private func ringing(_ ticket: WakeTicket) -> some View {
        TimelineView(.everyMinute) { time in
            let now = wake.frozen ?? time.date
            VStack(spacing: Theme.Space.m) {
                VStack(spacing: -4) {
                    Text.ganz("Guten Morgen").font(.footnote.weight(.semibold)).foregroundStyle(Theme.text)
                    Text(Format.time(now)).font(.figure(30)).foregroundStyle(Theme.sleep).lineLimit(1).minimumScaleFactor(0.7)
                }
                .padding(.bottom, -10).accessibilityElement(children: .combine)
                Button { wake.confirm() } label: { Text.ganz("Ich bin wach").frame(maxWidth: .infinity) }
                    .mainButton().accessibilityHint("Schaltet auch den Wecker am iPhone für heute aus.")
                Button { wake.sleepOn() } label: {
                    Text(ticket.occurrence.timeIntervalSince(now) >= 120 ? "Weiterschlafen" : "Stopp")
                        .font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity)
                }
                .softButton().accessibilityHint("Hält nur die Uhr an.").staysVisible("Unterer Knopf", atLargeType: false)
            }
        }
    }

    private func message(_ note: WatchWakeDisplay.Note, showsSymbol: Bool = true) -> some View {
        VStack(spacing: Theme.Space.m) {
            if let text = note.text { WatchNote(symbol: showsSymbol ? symbol(note.tone) : nil, title: note.title, text: text, color: note.tone.color) } else {
                ProgressView().tint(Theme.accent).frame(height: 40)
                Text.ganz(note.title).font(.footnote).foregroundStyle(Theme.textSoft).multilineTextAlignment(.center)
            }
        }
    }
    private var doneButton: some View {
        Button { wake.closeOutcome() } label: { Text("Fertig").frame(maxWidth: .infinity) }.softButton().staysVisible("Fertig")
    }
    /// Unter dem festen Knopf läuft der Text weich aus.
    private var bottomFade: some View {
        LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.25)], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea(edges: .bottom).allowsHitTesting(false)
    }
    private func symbol(_ tone: WakeTone) -> String { tone == .good ? "checkmark.circle.fill" : "iphone.radiowaves.left.and.right" }
}
