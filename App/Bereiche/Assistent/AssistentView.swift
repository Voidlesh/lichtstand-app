import Accessibility
import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI
import UIKit

/// Gespräch mit Lichtstand.
struct AssistentView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var talks = Gespraeche.shared
    @State private var showsTalks = false
    @State private var showsSettings = false
    @State private var showsSetup = false
    /// Mitgebrachte Frage, die auf das Ende einer laufenden Antwort wartet.
    @State private var pending: CoachQuestion?
    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var isTyping: Bool
    /// Gespräch, für das jemand gerade ein Foto wählt.
    @State private var picking: Fotoziel?
    /// Weg, den jemand auf dem Fotoblatt gewählt hat. Er beginnt erst, wenn das Blatt zu ist.
    @State private var wayOut: ServerProblem.Remedy?
    /// Tag des offenen Blatts „Essen eintragen“. Er bleibt, auch über Mitternacht.
    @State private var byHand: DayKey?
    @State private var checking: Basket?
    @State private var emptying: Basket?
    /// Sichtbare Höhe des Gesprächs und gemessene Höhen: der Fragen je Frage, der Notrufblöcke je Antwort.
    @State private var visibleHeight: CGFloat = 0
    /// Das Feld einer Karte wurde gerade angetippt und soll ganz zu sehen sein.
    @State private var showsField = false
    @State private var heights: [UUID: CGFloat] = [:]
    @State private var failureHeight: CGFloat = 0
    /// Die Tastatur fährt gerade ein oder aus.
    @State private var keyboardMoves = false
    private static let failureID = UUID(), waysID = UUID()
    /// Zählt mit, wie oft in dieser Runde gerollt wurde und ob sie zur Ruhe gekommen ist.
    @State private var scrolling = ChatScroll.Round()
    /// Ein Finger bewegt das Gespräch, oder hat es eben getan.
    @State private var drag: ChatScroll.Drag?

    init() {}

    private var provider: AppSettings.CoachProvider { model.coach }
    private var talk: CoachGespraech { talks.current }
    /// Sonst steht die Startseite da.
    private var showsConversation: Bool { !talk.messages.isEmpty || talk.failure != nil || talk.failureNote != nil }

    var body: some View {
        #if DEBUG
        let _ = RollZaehler.shared.drewConversation()
        #endif
        NavigationStack {
            content.unterLeisteAusblenden()
                // Ein Gespräch endet schon über dem Übergang. Damit kennt ihn jedes Rollziel: Kein Notrufknopf und keine Zeile mit der Schreibmarke bleibt darin stehen.
                .untenFest(distance: showsConversation ? Theme.Space.xl : 0) { input }
                #if DEBUG
                .overlay(alignment: .topLeading) { RollZaehlerAnzeige() }
                #endif
                .pageBackground(isConfidential ? Theme.textSoft : Theme.sleep, trailing: isConfidential ? Theme.textFaint : Theme.load, strength: isConfidential ? 0.3 : 0.26)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { barItems }
                .navigationDestination(isPresented: $showsSettings) { CoachEinstellungenView() }
                .navigationDestination(isPresented: $showsTalks) { GespraecheView { talks.open($0, model); showsTalks = false } }
        }
        .sheet(isPresented: $showsSetup) { ClaudeEinrichtung { talk.allowRetry() } }
        .sheet(item: $picking, onDismiss: { if let way = wayOut { wayOut = nil; help(way) } }) { target in
            FotoBlatt(used: talk.photos) { attach($0, to: target) } leave: { wayOut = $0; picking = nil }
        }
        // Läuft ein vertrauliches Gespräch ab, gehört ein eben gewähltes Foto nicht ins nächste.
        .onChange(of: talk.id) { picking = nil; wayOut = nil }
        .sheet(item: $byHand) { day in EssenEintragenView(slot: TagebuchDatum.currentSlot(), day: day) }
        .sheet(item: $checking) { EssenSchaetzungView(checking: $0.record, meals: $0.foods) }
        .rueckfrage("Korb leeren?", isPresented: Binding(get: { emptying != nil }, set: { if !$0 { emptying = nil } }), presenting: emptying) { basket in
            Button("Korb leeren", role: .destructive) { empty(basket) }
            Button("Abbrechen", role: .cancel) { emptying = nil }
        } message: { _ in Text("Die Schätzung wird verworfen. Eingetragen wird nichts.") }
        // Fotos versteht nur Claude.
        .onChange(of: provider) { talk.entry.removePhoto() }
        .modifier(Tastaturweg(isMoving: $keyboardMoves))
        .onAppear { talks.isVisible = true; talks.prepare(for: model); talks.seen(model); takeQuestion(); takeOther() }
        .onDisappear { talks.isVisible = false }
        // Läuft ein vertrauliches Gespräch ab, während jemand liest, verschwindet es auch hier.
        .task(id: model.data.talks.nextExpiry) {
            guard let next = model.data.talks.nextExpiry else { return }
            try? await Task.sleep(for: .seconds(max(1, next.timeIntervalSince(Gespraeche.now) + 1)))
            if !Task.isCancelled { talks.prune(model) }
        }
        .onChange(of: router.question) { takeQuestion() }
        .onChange(of: router.checkIn) { takeOther() }
        .onChange(of: showsSettings) { talks.prepare(for: model); askPending() }
        .onChange(of: talk.isAnswering) { _, answering in
            guard !answering else { return }
            if let last = talk.messages.last, last.role == .coach { announce(last.spoken) }
            askPending()
        }
        .onChange(of: talk.failure) {
            if let failure = talk.failure { announce([talk.failureNote, failure.message].compactMap { $0 }.joined(separator: " ")) }
        }
        .onChange(of: talk.messages.count) {
            // Antworten ohne Sprachmodell und Vorrangfälle sind sofort da, `isAnswering` ändert sich dabei nicht.
            if let last = talk.messages.last, last.role == .coach, last.state == .done, last.isOwn { announce(last.spoken) }
        }
    }

    private func announce(_ text: String) { if !text.isEmpty { AccessibilityNotification.Announcement(text).post() } }

    // MARK: Fragen

    private var attached: Fotoanhang? { talk.entry.photo }

    private func takeQuestion() {
        guard let question = router.question else { return }
        router.question = nil
        // Text aus einer anderen KI kommt aus den Einstellungen und bekommt immer ein eigenes Gespräch.
        if router.startsNewTalk { router.startsNewTalk = false; showsSettings = false; showsTalks = false; talks.startNew(.normal) }
        pending = question
        askPending()
    }

    /// Check-in oder Karte: immer ein eigenes Gespräch. Was im Eingabefeld steht, bleibt dort, und eine laufende Antwort läuft weiter.
    private func takeOther() {
        if let target = router.checkIn { router.checkIn = nil; showsSettings = false; showsTalks = false; talks.open(target, model) }
        if let card = router.card { router.card = nil; talks.begin(CoachGespraech(about: card)); talks.ask(CoachQuestion(about: card), model) }
    }

    /// Stellt die mitgebrachte Frage, sobald keine Antwort mehr läuft. Nichts steht davor: Fehlt dem gewählten Sprachmodell noch etwas,
    /// sagt das Gespräch das unter der Frage, und was das iPhone nicht verlassen darf, beantwortet es gleich selbst.
    /// Nur solange die Einstellungen offen sind, wartet sie. Danach beginnt bei neuem Anbieter ein neues Gespräch.
    private func askPending() {
        guard let question = pending, !talk.isAnswering, !showsSettings else { return }
        pending = nil
        talks.ask(question, model)
    }

    /// `suggestion`: ein Vorschlag unter dem Foto. Was schon im Feld steht, geht mit.
    private func send(_ suggestion: PhotoQuestion? = nil) {
        guard let question = Fotoanhang.question(suggestion, typed: talk.entry.trimmed, over: talk.entry.origin, attached, describesMeal: talk.entry.isDescribing) else { return }
        send(question)
    }
    /// Der Inhalt des Feldes ist jetzt die Frage.
    private func send(_ question: CoachQuestion, withoutClaude: Bool = false) {
        talk.entry = CoachGespraech.Eingabe()
        // Die Tastatur gäbe sonst zu wenig Höhe für Frage und Hilfe.
        isTyping = false
        talks.ask(question, model, withoutClaude: withoutClaude)
    }

    /// „Nochmal versuchen“ und „Antwort ohne Claude“. Was sie fragen, steht für beide in `QuestionAgain`.
    private var nextQuestion: QuestionAgain {
        QuestionAgain(returned: talk.returned, field: talk.entry.trimmed, photo: attached?.photo, describesMeal: talk.entry.isDescribing, over: talk.entry.origin)
    }
    private func again(withoutClaude: Bool) {
        switch nextQuestion {
        case .inConversation: if withoutClaude { talk.answerWithoutClaude(model) } else { talk.retry(model) }
        case .refill(let question): talk.entry.put(question)
        case .nothing: isTyping = true
        case .ask(let question): send(question, withoutClaude: withoutClaude)
        }
    }

    /// Was die App nach einem Fehler anbietet.
    private func help(_ remedy: ServerProblem.Remedy) {
        switch remedy {
        case .retry: again(withoutClaude: false)
        case .withoutClaude: again(withoutClaude: true)
        case .newChat: talks.restart(model)
        case .signIn: showsSetup = true
        case .settings: showsSettings = true
        case .describe:
            talk.entry.removePhoto(); talk.entry.isDescribing = true; isTyping = true
            talk.dismissFailure()
        case .byHand: isTyping = false; byHand = model.day
        }
    }

    // MARK: Korb und Foto

    /// Im Notfall weicht auch der Korb, ebenso beim Tippen mit Foto oder in sehr großer Schrift: Sonst bliebe auf kleinen iPhones nichts vom Gespräch. Seine Zeile dort führt weiter zur Prüfseite.
    private var basket: Basket? {
        guard let basket = model.actions.basket(in: talk.id), !hidesExtras, !(isTyping && attached != nil), !(typeSize.isAccessibilitySize && (isTyping || attached != nil)) else { return nil }
        return basket
    }

    private func empty(_ basket: Basket) {
        Task {
            await model.actions.decline(basket.id)
            talks.noted(.declined, basket.record, model)
            announce("Korb geleert")
        }
    }

    private func attach(_ new: Fotoanhang, to target: Fotoziel) {
        picking = nil
        guard target.id == talk.id else { return }
        talk.entry.attach(new)
        announce("Foto angehängt")
    }

    // MARK: Vertraulich

    private var isConfidential: Bool { talk.lifetime != nil }
    private var hasUnread: Bool { model.data.talks.hasUnread }

    /// Nur vor der ersten Frage.
    private func toggleConfidential() {
        let settings = model.data.settings
        withAnimation(reduceMotion ? nil : .smooth) {
            // Was für ein vertrauliches Gespräch gedacht war, gehört nicht in ein normales, und umgekehrt.
            talk.entry.removePhoto()
            talk.lifetime = isConfidential ? nil : settings.confidentialLifetime
            talk.usesMemory = isConfidential ? settings.confidentialUsesMemory : true
        }
        announce(isConfidential ? "Vertrauliches Gespräch" : "Normales Gespräch")
    }

    /// Steht im Gespräch die ganze Zeit über dem Eingabefeld, damit niemand ein vertrauliches für ein normales hält. Auch neben der
    /// Fehlerkarte, wenn die erste Frage zurückkam.
    @ViewBuilder private var confidentialLine: some View {
        if let lifetime = talk.lifetime, showsConversation {
            Label { Text.ganz(hidesExtras ? "Vertraulich" : "Vertraulich, noch \(lifetime.title) ohne Nutzung") } icon: { Image(systemName: "eye.slash.fill") }.labelStyle(ZeichenUeberText())
                .font(.footnote.weight(.medium)).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity)
        }
    }

    // MARK: Aufbau

    @ToolbarContentBuilder private var barItems: some ToolbarContent {
        // Allein ganz links, wie auf jedem Blatt.
        ToolbarItem(placement: .topBarLeading) { Button("Schließen", systemImage: "xmark") { dismiss() } }
        ToolbarSpacer(.fixed, placement: .topBarLeading)
        ToolbarItem(placement: .topBarLeading) {
            Button { isTyping = false; showsTalks = true } label: { Image(systemName: "clock.arrow.circlepath").ungelesen(hasUnread) }
                .accessibilityLabel(hasUnread ? "Gespräche, eine Antwort ist ungelesen" : "Gespräche")
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            if talk.messages.isEmpty {
                Button(isConfidential ? "Vertraulich ausschalten" : "Vertrauliches Gespräch", systemImage: isConfidential ? "eye.slash.fill" : "eye.slash") { toggleConfidential() }
            } else {
                Button("Neues Gespräch", systemImage: "square.and.pencil") { talks.startNew(.normal) }
            }
            Button("Assistent einstellen", systemImage: "slider.horizontal.3") { showsSettings = true }
        }
    }

    @ViewBuilder private var content: some View {
        if showsConversation { conversation }
        else if provider == .onDevice, let reason = GeraeteCoach.unavailableReason {
            blocked(reason)
        } else { start }
    }

    private func blocked(_ reason: String) -> some View {
        ScrollView {
            VStack(spacing: Theme.Space.xl) {
                AssistentKopf(size: 92)
                EmptyNote(symbol: "iphone.slash", title: "Sprachmodell nicht verfügbar", text: reason)
                // Kein Glas: Unter `unterLeisteAusblenden()` sähe es seinen Hintergrund nicht.
                Button(ganz: "Anderes Sprachmodell wählen") { showsSettings = true }.buttonStyle(GleicherKnopf())
            }
            .padding(Theme.Space.l)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    /// Kugel und Begrüßung in der Mitte, die Fragekarten direkt über dem Eingabefeld.
    private var start: some View {
        GeometryReader { geo in
            if isConfidential, !isTyping { confidentialStart(geo.size.height) } else { openStart(geo) }
        }
    }

    /// Die Fragekarten stehen ganz da oder gar nicht. Zuerst wird das Zeichen kleiner, dann fällt es weg. Was „vertraulich“ heißt und die Auswahl bleiben.
    private func confidentialStart(_ height: CGFloat) -> some View {
        func page(_ extent: VertraulichKopf.Extent, showsQuestions: Bool) -> some View {
            startPage(VertraulichKopf(talk: talk, extent: extent, hasChoice: true), height: height, showsQuestions: showsQuestions)
        }
        return ViewThatFits(in: .vertical) {
            page(.full, showsQuestions: true)
            page(.small, showsQuestions: true)
            page(.text, showsQuestions: true)
            page(.full, showsQuestions: false)
            page(.small, showsQuestions: false)
            page(.text, showsQuestions: false)
            // In sehr großer Schrift passt nichts ohne Rollen.
            ScrollView { page(.full, showsQuestions: true) }.scrollDismissesKeyboard(.interactively)
        }
    }

    private func startPage(_ head: some View, height: CGFloat, showsQuestions: Bool) -> some View {
        VStack(spacing: Theme.Space.xl) {
            // In sehr großer Schrift läge der offene Check-in, auf den der Punkt hinweist, unter dem Rand.
            if typeSize.isAccessibilitySize { OffeneCheckIns { talks.open($0, model) } }
            Spacer(minLength: 0)
            head.padding(.horizontal, Theme.Space.xl)
            Spacer(minLength: 0)
            if !typeSize.isAccessibilitySize { OffeneCheckIns { talks.open($0, model) } }
            // Mit Foto stehen seine eigenen Vorschläge darunter.
            if showsQuestions, attached == nil { AssistentFragen { talks.ask($0, model) } }
            if model.needsHealthAccess {
                HealthZugriffHinweis(text: "Ohne Apple Health kennt Lichtstand deine Messwerte nicht und kann das meiste nur allgemein beantworten.").padding(.horizontal, Theme.Space.l)
            }
        }
        .padding(.vertical, Theme.Space.m).frame(minHeight: height)
    }

    private func openStart(_ geo: GeometryProxy) -> some View {
        // Auf dem kleinen iPhone lägen die Fragen unter einem offenen Check-in sonst unter dem Rand.
        let isTight = geo.size.height < 520 && !talks.shownCheckIns(model, isLarge: false).isEmpty
        return ScrollView {
            if isTyping {
                // Unten ragt der Übergang der Eingabe herein, dort wäre Text kaum zu lesen.
                typingStart.frame(height: max(geo.size.height - Theme.Space.m - Theme.Space.xl, 0)).padding(.top, Theme.Space.m).padding(.bottom, Theme.Space.xl)
            } else {
                startPage(VStack(spacing: 0) {
                    AssistentKopf(size: typeSize.isAccessibilitySize || isTight ? 72 : 136, note: provider.answerNote)
                    if provider == .rules { modelLine }
                }, height: geo.size.height, showsQuestions: true)
            }
        }
        // Mit Tastatur immer beweglich: Ein Wischen nach unten schließt sie.
        .scrollBounceBehavior(isTyping ? .always : .basedOnSize).scrollDismissesKeyboard(.interactively)
    }

    /// Mit Tastatur steht nur da, was ganz hineinpasst. Zuerst fallen Kugel und Fragekarten weg, dann der Satz, in der größten Schrift zuletzt alles.
    @ViewBuilder private var typingStart: some View {
        if isConfidential { confidentialTypingStart } else { normalTypingStart }
    }

    /// Dieselbe Reihenfolge. Dass das Gespräch vertraulich ist, fällt zuletzt weg.
    private var confidentialTypingStart: some View {
        ViewThatFits(in: .vertical) {
            typingPage(VertraulichKopf(talk: talk, extent: .small), showsQuestions: true)
            typingPage(VertraulichKopf(talk: talk, extent: .small), showsQuestions: false)
            typingPage(VertraulichKopf(talk: talk, extent: .text), showsQuestions: false)
            typingPage(VertraulichKopf(talk: talk, extent: .short), showsQuestions: false)
            typingPage(VertraulichKopf(talk: talk, extent: .title), showsQuestions: false)
            Color.clear
        }
    }

    private var normalTypingStart: some View {
        ViewThatFits(in: .vertical) {
            typingPage(AssistentKopf(size: 72, note: provider.answerNote), showsQuestions: true)
            typingPage(AssistentKopf(note: provider.answerNote), showsQuestions: attached == nil)
            typingPage(AssistentKopf(size: 72, note: provider.answerNote), showsQuestions: false)
            typingPage(AssistentKopf(note: provider.answerNote), showsQuestions: false)
            typingPage(AssistentKopf(), showsQuestions: false)
            typingPage(AssistentKopf(showsDate: false), showsQuestions: false)
            Color.clear
        }
    }

    private func typingPage(_ head: some View, showsQuestions: Bool) -> some View {
        VStack(spacing: Theme.Space.xl) {
            Spacer(minLength: 0)
            head.padding(.horizontal, Theme.Space.xl)
            Spacer(minLength: 0)
            if showsQuestions { AssistentFragen { talks.ask($0, model) } }
        }
    }

    /// Nach dem Absenden steht die Frage oben, darunter Hinweis, Nummern und der Anfang der Antwort.
    private var conversation: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    ForEach(talk.messages) { message in
                        let isLast = message.id == talk.messages.last?.id
                        VStack(alignment: .leading, spacing: Theme.Space.xl) {
                            // Von einer gescheiterten Antwort ohne Inhalt bliebe nur eine Lücke vor der Fehlerkarte.
                            if !message.isBlank, !(isLast && message.isUnfinished && talk.failure != nil) { NachrichtZeile(talk: talk, message: message, check: { checking = $0 }, measuredText: { note($0, message.heldID) }) { note($0, message.id) } }
                            if isLast, talk.failure == nil, !message.isEmergency, !message.suggestions.isEmpty {
                                AssistentFragen(questions: message.suggestions) { talks.ask($0, model) }.padding(.horizontal, -Theme.Space.l)
                            }
                            if isLast, message.isHeld, talk.entry.isEmpty {
                                // Der Abstand gehört dazu, sonst klebten die Knöpfe nach dem Rollen an der Eingabe.
                                heldWays.padding(.bottom, Theme.Space.s).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { note($0, Self.waysID) }.id(Self.waysID)
                            }
                            // Innerhalb der gefüllten Höhe, sonst läge die Karte unter dem sichtbaren Bereich.
                            if isLast, message.role == .coach { failureCard }
                        }
                        // Die letzte Antwort füllt den Rest der Höhe, sonst kann ihre Frage nicht nach oben rollen.
                        .frame(minHeight: isLast && message.role == .coach ? restHeight : nil, alignment: .top)
                    }
                    if talk.messages.last?.role != .coach { failureCard }
                }
                .padding(Theme.Space.l)
            }
            .scrollDismissesKeyboard(.interactively)
            // Höhe ohne Kopfleiste, Eingabe und Tastatur.
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if let new = changed($0, visibleHeight) { resize(to: new) } }
            .onScrollPhaseChange { _, phase, context in
                let place = Double(context.geometry.contentOffset.y)
                if phase == .interacting { scrolling.settle(turn); showsField = false; drag = .grabbed(after: drag, turn: turn, at: place, isTyping: isTyping) }
                if phase == .idle { drag?.rest(at: place) }
            }
            .task(id: drag) {
                guard let done = drag, done.isResting else { return }
                // Geht die Tastatur in dieser Zeit zu, beginnt die Aufgabe mit dem neuen Stand von vorn.
                if done.mayStillClose { try? await Task.sleep(for: .milliseconds(500)) }
                guard !Task.isCancelled else { return }
                if done.isOwn, done.turn == turn { scrolling.leave(turn) }
                drag = nil
            }
            // Ob zuerst das Feld den Fokus meldet oder zuerst die Höhe schrumpft, ist egal: Beides öffnet die Runde.
            .onChange(of: isTyping) { if isTyping { showHelpAgain() } else { drag?.closeKeyboard(); scrolling.close(turn) } }
            .onChange(of: talk.editedResearch) { showsField = talk.editedResearch != nil }
            // Wer weiterschreibt, will die Zeile sehen, auch wenn er vorher gerollt hat.
            .onChange(of: editedQuestion) { showsField = talk.editedResearch != nil }
            // Beim Ändern der Frage für die Suche bleibt deren Feld über der Tastatur. Mit jedem Buchstaben neu: Die Frage bekommt eine Zeile mehr, oder darüber erscheint eine Warnung.
            .task(id: [talk.editedResearch?.uuidString ?? "", "\(Int(visibleHeight))", "\(keyboardMoves)", editedQuestion ?? ""]) {
                guard let id = talk.editedResearch else { return }
                scrolling.leave(turn)
                try? await Task.sleep(for: calm)
                // Wer selbst rollt, etwa um die Tastatur zu schließen, wird nicht mehr bewegt.
                guard !Task.isCancelled, showsField else { return }
                withAnimation(reduceMotion ? nil : .default) { reader.scrollTo(RechercheFeld(id: id), anchor: fieldAnchor) }
            }
            // Solange sich Höhe oder Messwerte ändern oder die Tastatur noch fährt, wird neu entschieden.
            .task(id: layout) {
                #if DEBUG
                RollZaehler.shared.moved(turn: turn, layout: layout)
                #endif
                guard scrolling.isOpen(turn) else { return }
                try? await Task.sleep(for: calm)
                // Wer in dieser Zeit selbst rollt, wird nicht mehr bewegt.
                guard !Task.isCancelled, let target = scrollTarget, scrolling.roll(turn) else { return }
                #if DEBUG
                RollZaehler.shared.roll()
                #endif
                withAnimation(reduceMotion ? nil : .default) { reader.scrollTo(target.id, anchor: target.anchor) }
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled { scrolling.settle(turn) }
            }
        }
    }

    /// Nimmt die Tastatur Platz weg, muss der Notrufhinweis der letzten Antwort trotzdem ganz zu sehen sein, auch lange nach dem letzten Rollen.
    private func resize(to height: CGFloat) {
        if height < visibleHeight, isTyping { showHelpAgain() }
        visibleHeight = height
    }

    private func showHelpAgain() {
        guard drag?.holds != true, talk.editedResearch == nil, talk.failureNote != nil || talk.messages.last?.calls.isEmpty == false else { return }
        scrolling.reopen(turn)
    }

    /// Die Frage für die Suche, die gerade jemand ändert.
    private var editedQuestion: String? { talk.editedResearch.flatMap { id in talk.messages.first { $0.id == id }?.research?.question } }

    /// `nil`: Das ganze Feld passt, dann rollt es nur so weit wie nötig. Sonst zählt die Zeile mit der Schreibmarke, in größter Schrift passt nicht mehr.
    private var fieldAnchor: UnitPoint? {
        guard let line = Schreibmarke.line else { return .bottom }
        let edge = Double(RechercheKarte.fieldPadding)
        return ChatScroll.anchor(visible: Double(visibleHeight), field: Double(line.field) + 2 * edge, lineEnd: Double(line.end) + edge, edge: edge).map { UnitPoint(x: 0.5, y: $0) }
    }

    private var lastQuestion: CoachGespraech.Message? { talk.messages.last { $0.role == .user } }

    /// Mit der Zahl der Nummern: Kommt die Hilfe erst nach einer abgelehnten Eintragung dazu, wird auch nach der Ruhe neu gerollt.
    private var turn: String { "\(talk.messages.last?.id.uuidString ?? "") \(talk.failure != nil) \(talk.messages.last?.calls.count ?? 0)" }

    /// So lange muss die Lage gleich bleiben, bevor gerollt wird. Fährt die Tastatur noch, beendet erst ihre Meldung das Warten. Bliebe sie aus, geht es nach einer Sekunde weiter.
    private var calm: Duration { keyboardMoves ? .seconds(1) : .milliseconds(100) }

    /// Alles, wovon das Rollziel abhängt, und ob die Tastatur ruht.
    private var layout: [String] {
        let parts: [UUID?] = [lastQuestion?.id, talk.messages.last?.id, held?.heldID, held == nil ? nil : Self.waysID]
        let measured = parts.map { $0.flatMap { heights[$0] } ?? 0 }
        let sizes = ([visibleHeight, failureHeight] + measured).map { "\(Int($0))" }
        return [turn] + sizes + [keyboardMoves ? "fährt" : "ruht"]
    }

    /// Nach „Antwort ohne Claude“ stehen zwei Antworten unter einer Frage.
    private var isSecondAnswer: Bool { talk.messages.suffix(2).map(\.role) == [.coach, .coach] }
    /// Neue Höhe, oder `nil`, wenn sie praktisch gleich ist. Jedes Schreiben zeichnete das Gespräch neu.
    private func changed(_ measured: CGFloat, _ old: CGFloat?) -> CGFloat? {
        let new = CGFloat(ChatScroll.height(Double(measured), after: Double(old ?? 0)))
        return new == old ? nil : new
    }

    private func note(_ measured: CGFloat, _ id: UUID) { if let new = changed(measured, heights[id]) { heights[id] = new } }

    private var restHeight: CGFloat {
        let question = isSecondAnswer ? 0 : (lastQuestion.flatMap { heights[$0.id] } ?? 0) + Theme.Space.xl
        return max(0, visibleHeight - question - 2 * Theme.Space.l)
    }

    /// Die Frage. Passt die Hilfe darunter nicht mehr ganz hin, die Hilfe. Karten und Text einer laufenden Antwort zählen nicht mit: Sie wächst nach unten, ohne dass etwas springt.
    private var scrollTarget: Rollziel? {
        let last = talk.messages.last, failed = talk.failureNote != nil
        // Ohne Netz ist die Frage wieder im Feld, darüber steht höchstens eine ältere Antwort.
        if failed { return Rollziel(id: Self.failureID) }
        // Mit Tastatur reicht der Platz selten für mehr als den Hinweis, dann geht er allem vor.
        if scrolling.isAgain(turn), let last, !last.calls.isEmpty { return helpTarget }
        // Auch unter einem Notrufhinweis: Die 112 steht unten immer da, der Weg aus dem Fehler nur auf der Karte. Nur bei einer Ablehnung geht der Hinweis vor.
        if let failure = talk.failure {
            if let last, !last.calls.isEmpty,
               ChatScroll.putsHelpFirst(isRefused: failure.code == .refused, visible: Double(visibleHeight), help: Double(heights[last.id] ?? 0), card: Double(failureHeight), gap: Double(Theme.Space.xl)) {
                return Rollziel(id: last.id)
            }
            return Rollziel(id: Self.failureID, anchor: failureHeight > visibleHeight ? .top : nil)
        }
        if !isSecondAnswer, let question = lastQuestion, let held { return target(held, below: question) }
        return helpTarget
    }

    /// Frage und Hinweis zusammen, sonst der Hinweis. Passt auch er nicht ganz, steht der Anfang seines Satzes oben.
    private var helpTarget: Rollziel? {
        let last = talk.messages.last
        if isSecondAnswer, let last { return Rollziel(id: last.id) }
        guard let question = lastQuestion else { return nil }
        let reply = last.flatMap { $0.role == .coach && !$0.calls.isEmpty ? $0 : nil }
        let help = reply.flatMap { heights[$0.id] }
        switch ChatScroll.target(visible: Double(visibleHeight), question: Double(heights[question.id] ?? 0), help: help.map(Double.init), gaps: Double(Theme.Space.xl + Theme.Space.l)) {
        case .question: return Rollziel(id: question.id)
        case .help: return Rollziel(id: reply?.id ?? question.id)
        }
    }

    /// Zurückgehaltene Beschreibung, unter der die Knöpfe gerade stehen.
    private var held: CoachGespraech.Message? { talk.messages.last.flatMap { $0.isHeld && talk.entry.isEmpty ? $0 : nil } }

    /// Der Satz, warum die Beschreibung hier bleibt, und seine Knöpfe gehören zusammen. In sehr großer Schrift zählt der Anfang des Satzes.
    private func target(_ held: CoachGespraech.Message, below question: CoachGespraech.Message) -> Rollziel {
        func height(_ id: UUID) -> CGFloat { heights[id] ?? 0 }
        let help = held.calls.isEmpty ? 0 : height(held.id) + Theme.Space.s
        let above = height(question.id) + Theme.Space.xl + help, part = height(held.heldID) + Theme.Space.xl + height(Self.waysID)
        return switch ChatScroll.piece(visible: Double(visibleHeight), above: Double(above), height: Double(part)) {
        case .everything: Rollziel(id: question.id)
        case .whole: Rollziel(id: Self.waysID, anchor: .bottom)
        case .start: Rollziel(id: held.heldID)
        }
    }

    /// Die Beschreibung klang nach einem Laborwert. Text und Foto sind noch da. Nur bei leerem Feld: Sobald dort etwas steht, geht nur das hinaus,
    /// mit „Senden“ und neu geprüft.
    private var heldWays: some View {
        VStack(spacing: Theme.Space.m) {
            Button(ganz: "Trotzdem schätzen") { talks.askAnyway(model) }.buttonStyle(.main)
            Button { if let held = talk.held { talk.entry.put(held); isTyping = true } } label: { Text.ganz("Beschreibung ändern").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text).frame(maxWidth: .infinity) }
                .buttonStyle(TextButtonStyle()).padding(.vertical, -Theme.Space.xs)
        }
    }

    @ViewBuilder private var failureCard: some View {
        if talk.failure != nil || talk.failureNote != nil {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                if let note = talk.failureNote { Notrufblock(note: note, calls: HelpLine.offered(note: note, ownAnswer: nil)) }
                if let failure = talk.failure { FehlerKarte(original: failure, fitting: fitting, help: help) }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if let new = changed($0, failureHeight) { failureHeight = new } }
            .id(Self.failureID)
        }
    }

    /// Nur Wege, die mit dem jetzigen Feld weiterführen.
    private func fitting(_ failure: CoachFehler) -> CoachFehler {
        guard talk.returned != nil else { return failure }
        // Ein Foto versteht nur Claude, auch wenn es erst nach dem Fehler dazukam.
        if attached != nil { return failure.without(.withoutClaude).with(.byHand) }
        // Foto und Text sind weg: Es gibt nichts mehr zu senden.
        return nextQuestion == .nothing ? failure.without(.retry).without(.withoutClaude) : failure
    }

    /// Sonst beginnt die nächste Frage ein neues Gespräch, und eine Anschlussfrage ginge dort ins Leere.
    private var goesOn: Bool { talks.continuation(model) == .possible }

    private var input: some View {
        let basket = basket
        return VStack(spacing: Theme.Space.m) {
            if showsStrip(hasBasket: basket != nil) {
                AssistentVorschlaege(following: talk.isAnswering || !goesOn ? [] : talk.followUps(model.data.changes), isDisabled: talk.isAnswering,
                                     wayOut: talk.needsWayOut(model.data.changes) ? { help($0) } : nil, ask: { talks.ask($0, model) }, follow: { talks.ask(following: $0, model) })
                    .accessibilityElement(children: .contain).accessibilityIdentifier("vorschlaege")
            }
            if talk.restartNote != nil || talk.hasCarry(model), !hidesExtras, !isEditingResearch, !talk.isAnswering { restartLine }
            if let reason = talks.continuation(model).text, !hidesExtras, !isEditingResearch {
                Label { Text.ganz(reason) } icon: { Image(systemName: "info.circle") }.labelStyle(ZeichenUeberText()).font(.footnote).foregroundStyle(Theme.textSoft)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Theme.Space.l)
            }
            confidentialLine.padding(.horizontal, Theme.Space.l)
            if !isEditingResearch {
                if let basket { Esskorb(basket: basket, check: { isTyping = false; checking = basket }, empty: { emptying = basket }).padding(.horizontal, Theme.Space.l) }
                if let attached {
                    AnhangLeiste(attached: attached, showsQuestions: !(typeSize.isAccessibilitySize && isTyping), isDisabled: talk.isAnswering, ask: { send($0) }, remove: { talk.entry.removePhoto() })
                }
                VStack(spacing: 0) {
                    // Auf der Startseite stehen sie als Karten. Beim Tippen bleibt der Platz für den Verlauf. Ob einer offen ist, prüft die Zeile jede Minute selbst.
                    if !isTyping, showsConversation { OffeneCheckIns(isNarrow: true) { talks.open($0, model) } }
                    AssistentEingabe(draft: Bindable(talk).entry.text, isTyping: $isTyping, isAnswering: talk.isAnswering, hasPhoto: attached != nil, isDescribing: talk.entry.isDescribing,
                                     plus: provider == .claude ? { isTyping = false; picking = Fotoziel(id: talk.id) } : nil, send: { send() }, stop: { talk.stop() }).padding(.horizontal, Theme.Space.l)
                }
            }
            // Immer allein in der Zeile: Daneben läse sich jeder andere Text in sie hinein.
            Notrufzeile.talk.padding(.top, isEditingResearch ? 0 : -Theme.Space.m)
        }
        .padding(.top, Theme.Space.m)
        .accessibilityElement(children: .contain).accessibilityIdentifier("eingabe")
    }

    /// Vorschläge weichen im Notfall immer, auch auf einer Karte „Im Netz suchen“, sonst bei sehr großer Schrift, wenn die Hilfe den Platz braucht.
    private var hidesExtras: Bool {
        guard let last = talk.messages.last else { return false }
        return last.isEmergency || last.research?.isUrgent == true || typeSize.isAccessibilitySize && !last.calls.isEmpty
    }

    /// Solange die Tastatur zum Feld auf der Karte gehört, braucht dieses den Platz. Der Entwurf bleibt, „Abbrechen“ einer Antwort auch.
    private var isEditingResearch: Bool { talk.editedResearch != nil && !talk.isAnswering }

    /// Unter einer Antwort mit eigenen Fragekarten wäre die Leiste doppelt.
    /// In sehr großer Schrift bliebe mit ihr über der Tastatur nichts von der Antwort. Mit Foto stehen dessen Vorschläge da, und beim Tippen oder in sehr großer Schrift braucht der Korb den Platz.
    /// Dort weicht sie auch einem offenen Check-in, sonst bliebe vom Gespräch eine Zeile.
    /// Solange eine Karte auf eine Entscheidung wartet, gehört ihr der Platz: Auf dem kleinen iPhone lägen ihre Knöpfe sonst unter der Leiste.
    private func showsStrip(hasBasket: Bool) -> Bool {
        guard !talk.waitsForDecision(model.data.changes) else { return false }
        return talk.failure == nil && talk.failureNote == nil && !hidesExtras && !isEditingResearch && attached == nil && !(isTyping && typeSize.isAccessibilitySize) && !((isTyping || typeSize.isAccessibilitySize) && hasBasket) && !(typeSize.isAccessibilitySize && !talks.shownCheckIns(model, isLarge: true).isEmpty) && talk.messages.last.map { $0.suggestions.isEmpty && !$0.isHeld } ?? false
    }

    /// Was aus dem beendeten Gespräch bleibt: Erledigtes und das Ende der letzten Antwort, das sich weglassen lässt.
    private var restartLine: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            if let note = talk.restartNote {
                Label { Text.ganz(note).foregroundStyle(Theme.text) } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent) }.labelStyle(ZeichenUeberText())
            }
            if talk.hasCarry(model) {
                HStack(spacing: Theme.Space.s) {
                    Label(ganz: "Das Ende der letzten Antwort geht mit deiner Frage mit.", systemImage: "text.quote").labelStyle(ZeichenUeberText()).foregroundStyle(Theme.textSoft)
                    Spacer(minLength: 0)
                    Button { talk.dropCarry() } label: { Text("Weglassen").fontWeight(.semibold).underline().foregroundStyle(Theme.text) }.buttonStyle(TextButtonStyle(alignment: .trailing))
                }
            }
        }
        .font(.footnote).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Theme.Space.l)
    }

    /// Nur auf der Startseite. Im Gespräch führt der Regler oben rechts dorthin.
    private var modelLine: some View {
        Button { showsSettings = true } label: {
            Text.ganz("Ausführlicher mit Sprachmodell").font(.footnote.weight(.semibold)).underline().foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
        }
        .buttonStyle(TextButtonStyle()).accessibilityHint("Öffnet die Auswahl")
    }
}

private extension CoachGespraech.Message {
    /// Claude ist gescheitert, bevor etwas dastand.
    var isBlank: Bool {
        guard calls.isEmpty, let reply, reply.parts.isEmpty, case .failed(_, false) = reply.state else { return false }
        return true
    }
    /// Nach einem Neustart: Von dieser Antwort war noch nichts da.
    var isUnfinished: Bool { role == .coach && state == .stopped && text.isEmpty && calls.isEmpty && change == nil && reply?.parts.isEmpty ?? true }
}

extension Fotoanhang {
    /// Was mit „Senden“ oder einem Vorschlag hinausgeht: nur Getipptes, der Vorschlag und das Foto. `nil`, wenn nichts davon da ist.
    static func question(_ suggestion: PhotoQuestion?, typed: String, over old: CoachQuestion?, _ attached: Fotoanhang?, describesMeal: Bool = false) -> CoachQuestion? {
        // Ohne Netz liegt die Frage zum Foto wieder im Feld. Ein anderer Vorschlag ersetzt ihren Satz dann.
        let own = suggestion == nil ? typed : PhotoQuestion.own(typed)
        let text = [suggestion?.text ?? "", own].filter { !$0.isEmpty }.joined(separator: " ")
        guard !text.isEmpty || attached != nil else { return nil }
        return CoachQuestion(typed: text.isEmpty ? CoachQuestion.onlyPhoto : text, over: old, photo: attached?.photo, describesMeal: describesMeal)
    }
}

/// Das Gespräch, zu dem ein gewähltes Foto gehört.
private struct Fotoziel: Identifiable { let id: UUID }

private struct Rollziel {
    let id: UUID
    /// `nil` rollt nur so weit, bis alles zu sehen ist.
    var anchor: UnitPoint? = .top
}

private extension AppSettings.CoachProvider {
    /// Ein Satz, woher die Antwort kommt.
    var answerNote: String {
        switch self {
        case .rules: "Tippe eine Frage an oder schreib deine eigene. Die Antwort entsteht auf deinem iPhone aus deinen Berichten."
        case .onDevice: "Apples Sprachmodell antwortet auf deinem iPhone. Es kann sich irren, prüfe Wichtiges an deinen Werten."
        case .claude: "Claude bekommt eine Übersicht deines Tages und liest nach, was es sonst noch braucht. Claude kann sich irren, prüfe Wichtiges an deinen Werten."
        }
    }
}

/// Große Kugel, Datum und Begrüßung. Ohne `size` keine Kugel.
private struct AssistentKopf: View {
    var size: CGFloat?
    var showsDate = true
    var note: String?
    @Environment(AppModel.self) private var model

    private var greeting: String {
        let name = model.data.profile.name.split(separator: " ").first.map(String.init) ?? ""
        return name.isEmpty ? "Was möchtest du wissen?" : "Hallo \(name)!"
    }

    var body: some View {
        VStack(spacing: Theme.Space.xs) {
            if let size {
                LightOrb(isMoving: true).frame(width: size, height: size).shadow(color: Theme.load.opacity(0.28), radius: size * 0.22, y: size * 0.1).padding(.bottom, Theme.Space.l)
            }
            if showsDate { Text.ganz(KoerperText.weekdayDate(model.day)).font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSoft) }
            Text.ganz(greeting).font(.pageTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            if let note { Text.ganz(note).font(.footnote).foregroundStyle(Theme.textFaint).padding(.top, Theme.Space.xs) }
        }
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity)
    }
}

/// Fragen als Karten zum Wischen: vor dem Gespräch alle, danach die passenden, wenn eine Antwort fehlt.
private struct AssistentFragen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    var questions: [CoachFrage] = CoachFrage.allCases
    let ask: (CoachFrage) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(questions) { question in
                    Button { ask(question) } label: { card(question) }.buttonStyle(.card)
                }
            }
            .fixedSize(horizontal: false, vertical: true).scrollTargetLayout()
        }
        .contentMargins(.horizontal, Theme.Space.l, for: .scrollContent).scrollTargetBehavior(.viewAligned).scrollIndicators(.hidden)
    }

    private func card(_ question: CoachFrage) -> some View {
        HStack(spacing: Theme.Space.m) {
            Image(systemName: question.symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(question.color)
                .frame(width: 42, height: 42).background(question.color.opacity(0.16), in: .circle).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text.ganz(question.title(model)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                Text.ganz(question.hint).font(.footnote).foregroundStyle(Theme.textSoft)
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14).frame(width: typeSize.isAccessibilitySize ? 320 : 264).frame(maxHeight: .infinity)
        .glassCard(padding: 0, radius: 22).accessibilityElement(children: .combine)
    }
}

/// Meldet, ob die Tastatur gerade fährt. Bleibt das Ende aus, etwa weil die App in den Hintergrund ging, gilt sie nach einer Sekunde als ruhig.
private struct Tastaturweg: ViewModifier {
    @Binding var isMoving: Bool
    @Environment(\.scenePhase) private var scenePhase
    private static func event(_ name: Notification.Name) -> NotificationCenter.Publisher { NotificationCenter.default.publisher(for: name) }

    func body(content: Content) -> some View {
        content
            .onReceive(Self.event(UIResponder.keyboardWillShowNotification)) { _ in isMoving = true }
            .onReceive(Self.event(UIResponder.keyboardWillHideNotification)) { _ in isMoving = true }
            .onReceive(Self.event(UIResponder.keyboardDidShowNotification)) { _ in isMoving = false }
            .onReceive(Self.event(UIResponder.keyboardDidHideNotification)) { _ in isMoving = false }
            .onChange(of: scenePhase) { if scenePhase == .active { isMoving = false } }
            .task(id: isMoving) {
                guard isMoving else { return }
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled { isMoving = false }
            }
    }
}

/// Statt der Begrüßung: was „vertraulich“ heißt, und was sich dafür einstellen lässt.
private struct VertraulichKopf: View {
    @Bindable var talk: CoachGespraech
    /// `full` mit großem, `small` mit kleinem Zeichen, `text` ohne Zeichen, `short` ohne Erklärung, `title` nur die Überschrift.
    enum Extent { case full, small, text, short, title }
    var extent = Extent.full
    /// Mit Tastatur fehlt die Auswahl.
    var hasChoice = false
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: Theme.Space.m) {
            if extent == .full || extent == .small {
                let size: CGFloat = extent == .full ? 84 : 56
                Image(systemName: "eye.slash.fill").font(.system(size: size * 0.4, weight: .semibold)).foregroundStyle(Theme.text)
                    .frame(width: size, height: size).background(Theme.cardStrong, in: .circle).accessibilityHidden(true)
            }
            Text.ganz("Vertrauliches Gespräch").font(.pageTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            if extent != .short, extent != .title {
                Text.ganz("Benutzt du es \(lifetime.wrappedValue.title) nicht, wird es gelöscht, spätestens beim nächsten Öffnen der App. Bis dahin steht es unter „Gespräche“, aber in keinem Export und in keiner Gerätesicherung. Ein offener Korb verschwindet mit. Gemerkt wird daraus nichts. Was der Assistent einträgt, bleibt unter „Änderungen“.").font(.footnote).foregroundStyle(Theme.textSoft)
            }
            if model.coach == .claude, extent != .title { Text.ganz(SharedWithClaude.deletion).font(.footnote.weight(.medium)).foregroundStyle(Theme.text) }
            if hasChoice {
                VStack(spacing: 0) {
                    MenueFeld(title: "Verschwindet nach", selection: lifetime, options: Conversation.Lifetime.allCases.map { ($0, $0.title) }).frame(minHeight: 44)
                    if model.coach == .claude, model.data.settings.usesMemory {
                        Divider().overlay(Theme.line)
                        Toggle(ganz: "Gemerktes verwenden", isOn: $talk.usesMemory).toggleStyle(SchalterStil()).foregroundStyle(Theme.text).frame(minHeight: 44)
                    }
                }
                .padding(.vertical, Theme.Space.xs).glassCard().tint(Theme.accent)
            }
        }
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity)
    }

    private var lifetime: Binding<Conversation.Lifetime> { Binding(get: { talk.lifetime ?? .hour }, set: { talk.lifetime = $0 }) }
}

/// Fragen klein über dem Eingabefeld, sobald ein Gespräch läuft: was zur letzten Antwort passt, sonst die festen.
private struct AssistentVorschlaege: View {
    @Environment(AppModel.self) private var model
    let following: [String]
    let isDisabled: Bool
    /// Auf dem Foto war nichts zum Eintragen: Dann stehen die beiden anderen Wege vorn.
    let wayOut: ((ServerProblem.Remedy) -> Void)?
    let ask: (CoachFrage) -> Void, follow: (String) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: Theme.Space.s) {
                HStack(spacing: Theme.Space.s) {
                    if let wayOut {
                        way(.describe, "text.bubble", wayOut)
                        way(.byHand, "square.and.pencil", wayOut)
                    }
                    ForEach(following, id: \.self) { question in
                        Button { follow(question) } label: {
                            Label(question, systemImage: "arrow.turn.down.right").lineLimit(1).font(.footnote.weight(.semibold)).foregroundStyle(Theme.text).padding(.horizontal, Theme.Space.xs).frame(minHeight: 32)
                        }
                        .buttonStyle(.glass)
                    }
                    ForEach(following.isEmpty ? CoachFrage.allCases : []) { question in
                        Button { ask(question) } label: {
                            Label(question.title(model), systemImage: question.symbol).lineLimit(1).font(.footnote.weight(.semibold)).foregroundStyle(Theme.text).padding(.horizontal, Theme.Space.xs).frame(minHeight: 32)
                        }
                        .buttonStyle(.glass)
                    }
                }
                .padding(.horizontal, Theme.Space.l)
            }
        }
        .scrollIndicators(.hidden).disabled(isDisabled)
    }

    private func way(_ remedy: ServerProblem.Remedy, _ symbol: String, _ open: @escaping (ServerProblem.Remedy) -> Void) -> some View {
        Button { open(remedy) } label: {
            Label(remedy.title, systemImage: symbol).lineLimit(1).font(.footnote.weight(.semibold)).foregroundStyle(Theme.text).padding(.horizontal, Theme.Space.xs).frame(minHeight: 32)
        }
        .buttonStyle(.glass)
    }
}

private struct NachrichtZeile: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let talk: CoachGespraech
    let message: CoachGespraech.Message
    let check: (Basket) -> Void
    /// Höhe des Satzes, mit dem die App eine Beschreibung zurückhält.
    let measuredText: (CGFloat) -> Void
    /// Höhe der Frage oder des Notrufblocks.
    let measured: (CGFloat) -> Void

    var body: some View {
        if message.role == .user {
            HStack {
                // In sehr großer Schrift zählt jeder Punkt Breite, sonst steht das Fragezeichen allein in einer Zeile.
                Spacer(minLength: typeSize.isAccessibilitySize ? Theme.Space.l : 56)
                VStack(alignment: .trailing, spacing: Theme.Space.s) {
                    if hasPhoto { FotoImGespraech(photo: message.question?.photo) }
                    Text.ganz(message.text.withGluedNumbers).font(.subheadline.weight(.medium)).foregroundStyle(Theme.onAccent)
                        .padding(.horizontal, Theme.Space.l).padding(.vertical, 11)
                        .background(Theme.selected, in: .rect(cornerRadius: 22, style: .continuous))
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(!hasPhoto ? "Du: \(message.text)" : message.question?.photo == nil ? "Du: \(message.text) \(FotoImGespraech.lost)" : "Du, mit Foto: \(message.text)")
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measured($0) }
        } else if message.reply != nil {
            ClaudeAntwort(talk: talk, message: message, check: check, measured: measured)
        } else {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                // Wie bei Claude: In sehr großer Schrift gehört die Breite dem Text.
                if !typeSize.isAccessibilitySize { LightOrb(isMoving: message.state == .running).frame(width: 28, height: 28) }
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    if !message.calls.isEmpty { Notrufblock(note: message.note, calls: message.calls, main: message.mainCalls, measured: measured) }
                    if message.text.isEmpty, message.state == .running {
                        Text.ganz("Lichtstand denkt nach").font(.subheadline).foregroundStyle(Theme.textSoft).padding(.top, 4)
                    } else if !message.isEmergency, let change = model.data.changes.first(where: { $0.id == message.change }) {
                        Aktionszeile(record: change).padding(Theme.Space.m).glassCard(padding: 0, radius: 22)
                    } else if message.isHeld {
                        AntwortText(message.text).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measuredText($0) }.id(message.heldID)
                    } else if !message.text.isEmpty {
                        AntwortText(message.text)
                    }
                    if let reason = message.reason { Text.ganz(reason).font(.caption).foregroundStyle(Theme.textSoft) }
                    if message.state == .stopped { Text.ganz("Abgebrochen").font(.footnote).foregroundStyle(Theme.textFaint) }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
    }
}

private extension NachrichtZeile { var hasPhoto: Bool { message.question?.hasPhoto == true } }

/// Antwort von Claude: Text, gelesene Werte und Einträge in der Reihenfolge, in der sie entstanden, nur die Suche im Netz steht hinter dem Text. Karten nutzen die ganze Breite.
private struct ClaudeAntwort: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let talk: CoachGespraech
    let message: CoachGespraech.Message
    let check: (Basket) -> Void
    let measured: (CGFloat) -> Void

    var body: some View {
        let parts = message.reply?.parts ?? [], hasHelp = !message.calls.isEmpty
        let order = parts.shownOrder, first = hasHelp ? nil : order.first { if case .change = parts[$0] { false } else { true } }
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            // Bleibt an derselben Stelle stehen, während die Antwort darunter wächst.
            if hasHelp { beside(true) { Notrufblock(note: message.note, calls: message.calls, measured: measured) } }
            ForEach(order, id: \.self) { index in
                switch parts[index] {
                case .text(let text): beside(index == first) {
                    VStack(alignment: .leading, spacing: 2) {
                        // „Prüf sie kurz“ klänge nach dem Eintragen wie ein offener Schritt. Der Text selbst bleibt, wie er ist.
                        if let note = outdated(index, parts) { Text.ganz(note).font(.caption).foregroundStyle(Theme.textSoft) }
                        AntwortText(text, isTorn: isTorn && index == parts.count - 1)
                    }
                }
                case .read(let activity): beside(index == first) {
                    if activity.isRefusal { Ablehnung(activity: activity) } else { Lesezeile(activity: activity) }
                }
                case .change(let id): if let record = model.data.changes.first(where: { $0.id == id }) { change(record) }
                case .chart(let request): GespraechsDiagramm(request: request)
                case .research: if let card = message.research { RechercheKarte(talk: talk, id: message.id, card: card) }
                }
            }
            if hasFooter(parts) { beside(first == nil && !hasHelp) { footer(parts) } }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var isTorn: Bool { if case .failed(_, true) = message.reply?.state { true } else { false } }
    private var isThinking: Bool { message.reply?.state == .thinking }

    /// Die Kugel steht nur vor der ersten Zeile, alles darunter ist eingerückt. In sehr großer Schrift zählt jeder Punkt Breite: Dann fällt
    /// sie weg, und alles beginnt am selben Rand.
    private func beside(_ showsOrb: Bool, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            if !typeSize.isAccessibilitySize {
                if showsOrb { LightOrb(isMoving: message.state == .running).frame(width: 28, height: 28) } else { Color.clear.frame(width: 28, height: 1).accessibilityHidden(true) }
            }
            content().frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Davor steht ein Eintrag, der inzwischen zurückgenommen ist, oder ein Vorschlag, über den der Nutzer entschieden hat.
    private func outdated(_ index: Int, _ parts: [ChatReply.Part]) -> String? {
        switch ChatReply.outdated(parts, at: index, changes: model.data.changes) {
        case .undone: "Geschrieben, bevor du das zurückgenommen hast"
        case .undoneByAssistant: "Geschrieben, bevor der Eintrag zurückgenommen wurde"
        case .decided: "Geschrieben, bevor du entschieden hast"
        case .replaced: "Geschrieben, bevor neue Mengen kamen"
        case nil: nil
        }
    }

    @ViewBuilder private func change(_ record: ChangeRecord) -> some View {
        if let chat = record.chat, let basket = model.actions.basket(in: chat), basket.id == record.id { Korbzeile(basket: basket) { check(basket) } }
        else if record.state == .waiting { PlanVorschlag(record: record, hasReadCalendar: hasReadCalendar(before: record.id), followsPhoto: followsPhoto) }
        else { Aktionszeile(record: record, showsContent: true).padding(Theme.Space.m).glassCard(padding: 0, radius: 22) }
    }

    /// Ob der Vorschlag vom Foto oder aus dem Text daneben kommt, weiß die App nicht. Sicher ist nur, worauf Claude geantwortet hat.
    private var followsPhoto: Bool { talk.messages.prefix { $0.id != message.id }.last { $0.role == .user }?.question?.hasPhoto == true }

    private func hasReadCalendar(before id: UUID) -> Bool { talk.messages.flatMap { $0.reply?.parts ?? [] }.readCalendar(before: id) }

    private func hasFooter(_ parts: [ChatReply.Part]) -> Bool { isThinking || isTorn || message.state == .stopped }

    private func footer(_ parts: [ChatReply.Part]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            if isThinking { Text.ganz("Lichtstand denkt nach").font(.subheadline).foregroundStyle(Theme.textSoft).padding(.top, 4) }
            if isTorn { Text.ganz("Unterbrochen").font(.footnote.weight(.medium)).foregroundStyle(Theme.textSoft) }
            if message.state == .stopped { Text.ganz("Abgebrochen").font(.footnote).foregroundStyle(Theme.textFaint) }
        }
    }
}

/// „Getränk nicht eingetragen“ mit Grund. Steht offen da: Ein „Gemerkt.“ im Text darunter soll niemanden täuschen.
private struct Ablehnung: View {
    let activity: ReadActivity

    var body: some View {
        ZeichenReihe(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.attention).accessibilityHidden(true)
        } content: {
            VStack(alignment: .leading, spacing: 2) {
                Text.ganz(activity.title).font(.subheadline.weight(.semibold))
                ForEach(activity.lines.indices, id: \.self) { Text.ganz(activity.lines[$0].text).font(.subheadline) }
            }
            .foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline).padding(Theme.Space.m).glassCard(padding: 0, radius: 18).accessibilityElement(children: .combine)
    }
}

/// „Schlaf der letzten 14 Tage gelesen“. Ein Tipp zeigt genau das, was Claude dabei bekommen hat.
private struct Lesezeile: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let activity: ReadActivity
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { isOpen.toggle() } } label: {
                HStack(spacing: Theme.Space.s) {
                    Image(systemName: activity.isFailed ? "exclamationmark.circle" : "checkmark.circle").foregroundStyle(activity.isFailed ? Theme.attention : Theme.textFaint).accessibilityHidden(true)
                    Text.ganz(activity.title).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true).padding(.vertical, Theme.Space.s)      // sonst stoßen zweizeilige aneinander
                    Image(systemName: "chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(Theme.textFaint).rotationEffect(.degrees(isOpen ? 180 : 0)).accessibilityHidden(true)
                }
                .font(.footnote)
            }
            .buttonStyle(TextButtonStyle(alignment: .leading)).padding(.vertical, -Theme.Space.s)
            .accessibilityValue(isOpen ? "Aufgeklappt" : "Zugeklappt").accessibilityHint("Zeigt die gelesenen Werte")
            if isOpen {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    ForEach(activity.lines.indices, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 1) {
                            if let title = activity.lines[index].title { Text.ganz(title).font(.footnote.weight(.semibold)).foregroundStyle(Theme.text) }
                            Text.ganz(activity.lines[index].text).font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(Theme.Space.m).glassCard(padding: 0, radius: 18).padding(.top, Theme.Space.s)
            }
        }
    }
}

private struct FehlerKarte: View {
    let original: CoachFehler, fitting: (CoachFehler) -> CoachFehler, help: (ServerProblem.Remedy) -> Void
    @Environment(\.scenePhase) private var scenePhase
    /// Zeitpunkt des letzten Blicks auf die Uhr. Endet eine Kontingentsperre, tauscht die Karte nur Text und Knopf. Gesendet wird erst mit einem Tipp.
    @State private var now = Gespraeche.now

    var body: some View {
        let failure = fitting(original.updated(at: now))
        return VStack(alignment: .leading, spacing: Theme.Space.m) {
            Label { Text.ganz(failure.message).foregroundStyle(Theme.text) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.attention) }.labelStyle(ZeichenUeberText())
                .fixedSize(horizontal: false, vertical: true)
            if let first = failure.remedies.first { Button(ganz: first.title) { help(first) }.buttonStyle(.main) }
            ForEach(failure.remedies.dropFirst(), id: \.self) { remedy in
                Button { help(remedy) } label: { Text.ganz(remedy.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text).frame(maxWidth: .infinity) }
                    .buttonStyle(TextButtonStyle()).padding(.vertical, -Theme.Space.xs)
            }
        }
        .font(.subheadline).glassCard()
        .onChange(of: scenePhase) { if scenePhase == .active { now = Gespraeche.now } }
        .task(id: original.resetsAt) {
            now = Gespraeche.now
            guard let end = original.pause(at: now) else { return }
            await Gespraeche.wait(until: end)
            if !Task.isCancelled { now = Gespraeche.now }
        }
        // Einen neuen Fehler sagt schon die Seite an, hier nur das Ende der Sperre.
        .onChange(of: original.updated(at: now).message) { if original.updated(at: now) != original { AccessibilityNotification.Announcement(failure.message).post() } }
    }
}

extension ServerProblem.Remedy {
    @MainActor var title: String {
        switch self {
        case .retry: "Nochmal versuchen"
        case .newChat: "Neues Gespräch"
        case .withoutClaude: "Antwort ohne Claude"
        case .signIn: ServerZugang.shared.codeTitle
        case .settings: "Assistent einstellen"
        case .describe: "Beschreiben"
        case .byHand: "Von Hand eintragen"
        }
    }
}

/// Glasfeld mit rundem Sendeknopf. Während einer Antwort hält derselbe Knopf sie an.
private struct AssistentEingabe: View {
    @Binding var draft: String
    let isTyping: FocusState<Bool>.Binding
    let isAnswering: Bool, hasPhoto: Bool, isDescribing: Bool
    /// `nil`, wo niemand ein Foto versteht.
    let plus: (() -> Void)?
    let send: () -> Void, stop: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    private var canSend: Bool { hasPhoto || !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            if let plus { circle("plus", label: "Foto anhängen", isOn: false, color: Theme.text, action: plus).disabled(isAnswering) }
            TextField(leise: placeholder, text: $draft, axis: .vertical).lineLimit(1...5).foregroundStyle(Theme.text).focused(isTyping).accessibilityIdentifier("frage")
                .padding(.leading, plus == nil ? 20 : 0).padding(.vertical, 15).frame(minHeight: 52).tippKasten(isTyping)
            if isAnswering {
                circle("stop.fill", label: "Antwort abbrechen", isOn: true, action: stop)
            } else {
                circle("arrow.up", label: "Senden", isOn: canSend, action: send).disabled(!canSend)
            }
        }
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 26))
    }

    private var placeholder: String {
        let isLarge = typeSize.isAccessibilitySize
        // Neben Plus und Pfeil passt in den größten Stufen nur ein kurzes Wort.
        if typeSize >= .accessibility4 { return isDescribing ? "Essen" : "Frage" }
        if isDescribing { return isLarge ? "Dein Essen" : "Beschreib dein Essen" }
        return isLarge ? "Frag etwas" : "Frag Lichtstand etwas"
    }

    private func circle(_ symbol: String, label: String, isOn: Bool, color: Color = Theme.textFaint, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 16, weight: .bold)).foregroundStyle(isOn ? Theme.onAccent : color)
                .frame(width: 36, height: 36).background(isOn ? Theme.selected : Theme.cardStrong, in: .circle)
                .frame(width: 52, height: 52).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }
}
