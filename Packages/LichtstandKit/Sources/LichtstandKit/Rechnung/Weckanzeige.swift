import Foundation

/// Was jede Stelle der App über den Wecker sagt. Alle Texte entstehen hier aus demselben Zustand, damit nirgends „klingelt“ steht,
/// wenn iOS den Wecker nicht führt.
public enum WakeTone: Sendable, Hashable { case good, soft, hint, warn }

public struct WakeLine: Equatable, Sendable {
    public var text: String, tone: WakeTone
    public init(_ text: String, _ tone: WakeTone) { self.text = text; self.tone = tone }
}

/// Weg aus einem Ausfall: iPhone-Einstellungen öffnen oder noch einmal stellen.
public enum WakeFix: Sendable, Equatable { case settings, retry }

public struct WakeAlert: Equatable, Sendable {
    public var title: String, text: String, fix: WakeFix?
}

/// Zustand am iPhone.
public struct WakeDisplay: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        case off, example, denied, notArmed
        /// Die App läuft vor diesem Termin ab.
        case expiring(Date)
        /// iOS führt den Wecker für diesen Termin.
        case rings(Date)
        /// Nach „Ich bin wach“ abgesagt, mit dem nächsten Termin.
        case done(next: Date?)
    }
    public struct Own: Equatable, Sendable {
        public var alarm: WakeAlarm, status: WakeStatus
        public init(alarm: WakeAlarm, status: WakeStatus) { self.alarm = alarm; self.status = status }
    }

    public var alarm: WakeAlarm, status: WakeStatus, watch: WatchStatus
    /// Ende einer selbst installierten App.
    public var expiry: Date?
    /// Nur im Demo-Modus: der echte Wecker. `alarm` ist dann das Beispiel.
    public var own: Own?

    public init(alarm: WakeAlarm, status: WakeStatus, watch: WatchStatus, expiry: Date? = nil, own: Own? = nil) {
        self.alarm = alarm; self.status = status; self.watch = watch; self.expiry = expiry; self.own = own
    }

    public var isDemo: Bool { own != nil }
    public var isOn: Bool { status != .off }
    public var hasWatch: Bool { watch != .noWatch }

    public func state(now: Date, calendar: Calendar = .current) -> State {
        var from = now, isDone = false
        if case .confirmed(let date, _) = status, date > now { from = date; isDone = true }
        let next = alarm.next(after: from, calendar: calendar)
        guard isOn, next != nil || isDone else { return .off }
        if isDemo { return .example }
        if status == .denied { return .denied }
        if status == .notArmed { return .notArmed }
        if isDone { return .done(next: next.flatMap { runsOut(before: $0) ? nil : $0 }) }
        return next.map { runsOut(before: $0) ? .expiring($0) : .rings($0) } ?? .off
    }

    /// Einzige Quelle für „klingelt“.
    public func rings(now: Date, calendar: Calendar = .current) -> Date? {
        switch state(now: now, calendar: calendar) { case .rings(let next): next; case .done(let next): next; default: nil }
    }

    private func runsOut(before date: Date) -> Bool { expiry.map { $0 < date } ?? false }

    // MARK: Wecker-Seite

    /// In der Zeitkarte unter der Uhrzeit.
    public func card(now: Date, calendar: Calendar = .current) -> WakeLine {
        switch state(now: now, calendar: calendar) {
        case .off: return WakeLine("Aus", .soft)
        case .example: return WakeLine("Nur ein Beispiel. Er klingelt nicht.", .hint)
        case .denied: return WakeLine("Klingelt nicht. Die Erlaubnis fehlt.", .warn)
        case .notArmed: return WakeLine("Nicht gestellt. Verlass dich nicht auf ihn.", .warn)
        case .expiring: return WakeLine("Klingelt vielleicht nicht. Lichtstand läuft vorher ab.", .warn)
        case .rings(let next): return WakeLine("\(WakeText.moment(next, now: now, calendar: calendar)), \(WakeText.distance(to: next, now: now))", .soft)
        case .done(let next): return WakeLine("Für heute aus." + following(next, now, calendar), .good)
        }
    }

    /// Knopf in der Zeitkarte und auf der Übersicht.
    public func fix(now: Date, calendar: Calendar = .current) -> WakeFix? {
        switch state(now: now, calendar: calendar) { case .denied: .settings; case .notArmed: .retry; default: nil }
    }

    /// Zeile „iPhone“.
    public func phone(now: Date, calendar: Calendar = .current) -> WakeLine? {
        switch state(now: now, calendar: calendar) {
        case .off, .example: return nil
        case .denied: return WakeLine("Darf nicht klingeln. Erlaube Lichtstand Wecker in den iPhone-Einstellungen.", .warn)
        case .notArmed, .expiring: return WakeLine(Self.backup, .warn)
        case .rings(let next): return WakeLine("Klingelt spätestens \(WakeText.inline(next, now: now, calendar: calendar))", .good)
        case .done(let next): return WakeLine("Für heute aus, du bist schon wach." + following(next, now, calendar), .good)
        }
    }
    private static let runsOutShort = "Klingelt vielleicht nicht, App läuft ab"
    private static let backup = "Stell dir zur Sicherheit einen Wecker in der iPhone-App „Uhr“."

    /// Zeile „Apple Watch“.
    public func watchLine(now: Date, calendar: Calendar = .current) -> WakeLine? {
        // Einmalig und schon bestätigt: Für die Uhr gibt es nichts mehr vorzubereiten.
        guard isOn, !isDemo, let next = target(now, calendar) else { return nil }
        switch watch {
        // Die Uhr-App kommt mit der iPhone-App und läuft mit ihr ab.
        case .ready where runsOut(before: next): return WakeLine("Weckt dich vielleicht nicht, die App läuft vorher ab.", .warn)
        case .ready:
            let opens = next.addingTimeInterval(-Double(alarm.windowMinutes) * 60)
            return WakeLine(WakeText.ready(opens: opens, now: now, calendar: calendar), .good)
        case .notOpened: return WakeLine("Noch nicht bereit. Öffne vor dem Schlafen kurz Lichtstand auf der Uhr.", .hint)
        case .appMissing: return WakeLine("Installiere Lichtstand in der Watch-App auf deiner Uhr.", .soft)
        case .noWatch: return WakeLine("Keine Uhr gekoppelt. Der Wecker läuft nur am iPhone.", .soft)
        case .problem(.tooFar):
            return WakeLine("\(target(now, calendar).map { WakeText.evening(before: $0, now: now, calendar: calendar) } ?? "Am Abend davor") Lichtstand auf der Uhr öffnen. Sie stellt sich höchstens 36 Stunden vorher.", .soft)
        case .problem(.backgroundOff):
            return WakeLine("Schalte in der Watch-App unter Allgemein die Hintergrundaktualisierung für Lichtstand ein und öffne es dann auf der Uhr.", .warn)
        case .problem(.notApproved): return WakeLine("Die Uhr lässt Lichtstand gerade nicht wecken. Öffne Lichtstand auf der Uhr und tippe auf „Noch einmal stellen“.", .warn)
        case .problem(.stuck): return WakeLine("Die Uhr hält noch am alten Wecker fest. Starte sie neu und öffne dort Lichtstand.", .warn)
        case .problem(.other): return WakeLine("Die Uhr konnte sich nicht stellen. Öffne Lichtstand auf der Uhr noch einmal.", .warn)
        }
    }

    /// Zusatz unter der Uhr, wenn sie nicht bereit ist.
    public func reassurance(now: Date, calendar: Calendar = .current) -> String? {
        guard hasWatch, watch != .ready, case .rings = state(now: now, calendar: calendar) else { return nil }
        return "Das iPhone klingelt trotzdem."
    }

    /// Was bei leerer Uhr passiert. Nur, wenn das iPhone wirklich klingelt.
    public func emptyWatch(now: Date, calendar: Calendar = .current) -> String? {
        guard hasWatch, let next = rings(now: now, calendar: calendar) else { return nil }
        return "Ist deine Uhr leer, klingelt das iPhone \(WakeText.inline(next, now: now, calendar: calendar))."
    }

    /// Ablauf der App in den nächsten zwei Tagen oder vor dem nächsten Termin.
    public func expiryNote(now: Date, calendar: Calendar = .current) -> String? {
        guard isOn, !isDemo, let expiry, expiry < now.addingTimeInterval(48 * 3600) || target(now, calendar).map({ expiry < $0 }) == true else { return nil }
        return WakeText.expiry(expiry, calendar: calendar)
    }

    // MARK: Übrige Stellen

    /// Schlafseite: Uhrzeit, mit Tag, wenn er nicht in den nächsten 24 Stunden liegt.
    public func sleepTitle(now: Date, calendar: Calendar = .current) -> String {
        guard !alarm.isUntouched else { return "Wecker stellen" }
        guard isOn, let next = target(now, calendar), next.timeIntervalSince(now) > 86_400 else { return WakeText.bareTime(alarm) }
        return WakeText.moment(next, now: now, calendar: calendar)
    }

    public func sleep(now: Date, calendar: Calendar = .current) -> WakeLine {
        switch state(now: now, calendar: calendar) {
        case .off: return WakeLine(alarm.isUntouched ? "Kein Wecker gestellt" : "Aus", .soft)
        case .example: return WakeLine("Beispiel, klingelt nicht", .hint)
        case .denied: return WakeLine("Klingelt nicht, Erlaubnis fehlt", .warn)
        case .notArmed: return WakeLine("Nicht gestellt", .warn)
        case .expiring: return WakeLine(Self.runsOutShort, .warn)
        case .done: return WakeLine("Für heute aus", .good)
        case .rings: break
        }
        switch watch {
        case .ready: return WakeLine("iPhone gestellt, Uhr bereit", .good)
        case .notOpened: return WakeLine("iPhone gestellt. Öffne Lichtstand auf der Uhr.", .hint)
        case .problem(.tooFar): return WakeLine("iPhone gestellt. Öffne Lichtstand am Abend davor auf der Uhr.", .soft)
        case .problem: return WakeLine("iPhone gestellt, Uhr nicht bereit", .warn)
        case .noWatch, .appMissing: return WakeLine("iPhone gestellt", .good)
        }
    }

    /// Karte „Heute Nacht“, wenn sich der Plan nach dem Wecker richtet: ob er zur geplanten Zeit auch klingelt.
    public func tonight(_ plan: TonightPlan, now: Date, calendar: Calendar = .current) -> WakeLine? {
        guard plan.followsAlarm else { return nil }
        let time = WakeText.bareTime(plan, calendar: calendar), planned = "Geplant für \(time)."
        switch state(now: now, calendar: calendar) {
        case .off: return WakeLine("\(planned) Dein Wecker ist aus.", .soft)
        case .example: return WakeLine("Beispielwecker um \(time), er klingelt nicht", .hint)
        case .denied: return WakeLine("\(planned) Dein Wecker klingelt nicht, die Erlaubnis fehlt.", .warn)
        case .notArmed: return WakeLine("\(planned) Dein Wecker ist nicht gestellt.", .warn)
        case .expiring, .rings, .done:
            // Der Plan gilt dem nächsten Morgen, der nächste Termin kann noch davor liegen.
            if runsOut(before: plan.wakeTime) { return WakeLine("\(planned) Dein Wecker klingelt vielleicht nicht, die App läuft vorher ab.", .warn) }
            if case .confirmed(let date, _) = status, abs(date.timeIntervalSince(plan.wakeTime)) <= 60 { return WakeLine("\(planned) Dein Wecker ist für heute aus.", .soft) }
            guard alarm.day(ringingAt: plan.wakeTime, calendar: calendar) != nil else { return WakeLine(planned, .soft) }
            return WakeLine("Aufstehen mit deinem Wecker um \(time)", .soft)
        }
    }

    /// Zeile in den Einstellungen.
    public func settings(now: Date, calendar: Calendar = .current) -> String {
        switch state(now: now, calendar: calendar) {
        case .off: "Aus"
        case .example: "Beispiel"
        case .denied: "Erlaubnis fehlt"
        case .notArmed: "Nicht gestellt"
        case .expiring: Self.runsOutShort
        case .rings, .done: WakeText.name(alarm)
        }
    }

    /// Karte auf der Übersicht, Hinweis beim Start und Mitteilung aus dem Hintergrund. Gilt immer dem echten Wecker, auch im Demo-Modus.
    /// `isLasting`: Der Text wird erst später gelesen und nennt statt „morgen“ den Wochentag.
    public func alert(now: Date, isLasting: Bool = false, calendar: Calendar = .current) -> WakeAlert? {
        if let own { return WakeDisplay(alarm: own.alarm, status: own.status, watch: watch, expiry: expiry).alert(now: now, isLasting: isLasting, calendar: calendar) }
        let time = target(now, calendar).map { isLasting ? WakeText.lasting($0, now: now, calendar: calendar) : WakeText.inline($0, now: now, calendar: calendar) } ?? "zur Weckzeit"
        switch state(now: now, calendar: calendar) {
        case .denied: return WakeAlert(title: "Dein Wecker klingelt nicht", text: "Lichtstand darf keinen Wecker stellen. Erlaube es in den iPhone-Einstellungen, sonst bleibt es \(time) still.", fix: .settings)
        case .notArmed: return WakeAlert(title: "Dein Wecker ist nicht gestellt", text: "Verlass dich \(time) nicht auf ihn. \(Self.backup)", fix: .retry)
        case .expiring: return WakeAlert(title: "Dein Wecker klingelt vielleicht nicht", text: expiry.map { WakeText.expiry($0, calendar: calendar) } ?? "", fix: nil)
        case .off, .example, .rings, .done: return nil
        }
    }

    /// Im Demo-Modus über der Zeitkarte und im Blatt: was mit dem echten Wecker ist.
    public func demo(now: Date, calendar: Calendar = .current) -> WakeLine? {
        guard let own else { return nil }
        let real = WakeDisplay(alarm: own.alarm, status: own.status, watch: watch, expiry: expiry), intro = "Du siehst ein Beispiel, es klingelt nicht."
        switch real.state(now: now, calendar: calendar) {
        case .off, .example: return WakeLine(intro, .hint)
        case .rings(let next): return WakeLine("\(intro) Dein eigener Wecker klingelt \(WakeText.inline(next, now: now, calendar: calendar)).", .hint)
        case .done: return WakeLine("\(intro) Dein eigener Wecker ist für heute aus.", .hint)
        case .denied, .notArmed: return WakeLine("\(intro) Dein eigener Wecker\(real.target(now, calendar).map { " für \(WakeText.inline($0, now: now, calendar: calendar))" } ?? "") ist nicht gestellt.", .warn)
        case .expiring(let next): return WakeLine("\(intro) Dein eigener Wecker für \(WakeText.inline(next, now: now, calendar: calendar)) ist nicht sicher, Lichtstand läuft vorher ab.", .warn)
        }
    }


    /// Der Termin, um den es geht, egal ob er klingelt.
    private func target(_ now: Date, _ calendar: Calendar) -> Date? {
        if case .confirmed(let date, _) = status, date > now { return alarm.next(after: date, calendar: calendar) }
        return alarm.next(after: now, calendar: calendar)
    }
    private func following(_ next: Date?, _ now: Date, _ calendar: Calendar) -> String {
        next.map { " Nächster Termin: \(WakeText.inline($0, now: now, calendar: calendar))." } ?? ""
    }
}

// MARK: Uhr

/// Was nach „Ich bin wach“ herauskam.
public struct WakeOutcome: Codable, Equatable, Sendable {
    public enum Result: Codable, Equatable, Sendable {
        case sending, off
        /// Das iPhone hat geantwortet, aber nicht abgesagt. Mit seinem nächsten Termin.
        case stays(Date?)
        /// Die Nachricht ging nachweislich nicht hinaus.
        case notSent
        /// Keine Antwort: Vielleicht hat das iPhone abgesagt, vielleicht nicht.
        case unclear
        /// Bestätigt, als das iPhone schon klingeln durfte.
        case morning
    }
    public var confirmation: WakeConfirmation, result: Result
    public var occurrence: Date { confirmation.occurrence }
    public init(_ confirmation: WakeConfirmation, _ result: Result) { self.confirmation = confirmation; self.result = result }
}

/// Zustand auf der Uhr.
public struct WatchWakeDisplay: Equatable, Sendable {
    public enum Action: Sendable, Equatable { case none, confirm, retry }
    public struct Note: Equatable, Sendable { public var title: String, text: String?, tone: WakeTone }

    public var wake: PhoneWake?, machine: WakeMachine, outcome: WakeOutcome?
    public init(wake: PhoneWake?, machine: WakeMachine, outcome: WakeOutcome? = nil) { self.wake = wake; self.machine = machine; self.outcome = outcome }

    /// Termin, den die Uhr gerade bearbeitet oder als nächsten vorhat.
    private func next(_ now: Date, _ calendar: Calendar) -> Date? {
        switch machine.phase {
        case .listening(let ticket), .ringing(let ticket): ticket.occurrence
        case .idle, .planned: machine.upcoming(wake?.alarm, now: now, calendar: calendar)
        }
    }
    /// Die Bestätigung gilt einem Termin, der noch bevorsteht und seitdem nicht neu gestellt wurde.
    private func pending(_ now: Date) -> WakeOutcome? {
        outcome.flatMap { $0.occurrence > now && $0.confirmation.at >= wake?.alarm.changed ?? .distantPast ? $0 : nil }
    }

    public func hasAlarm(now: Date, calendar: Calendar = .current) -> Bool {
        guard wake?.alarm.isOn == true || isWaking else { return false }
        return next(now, calendar) != nil || pending(now) != nil
    }
    private var isWaking: Bool { switch machine.phase { case .listening, .ringing: true; case .idle, .planned: false } }

    /// Ob noch ein Termin bevorsteht, für den das iPhone nicht ausfällt. Sonst steht die Uhrzeit grau da.
    public func isExpected(now: Date, calendar: Calendar = .current) -> Bool {
        guard phone(now: now, calendar: calendar)?.tone != .warn else { return false }
        // Einmalig und auf der Uhr bestätigt, aber das iPhone klingelt trotzdem: Die Uhr selbst hat dann keinen Termin mehr.
        switch pending(now)?.result { case .notSent, .stays: return true; default: return next(now, calendar) != nil }
    }

    /// Was über das iPhone sicher ist.
    public func phone(now: Date, calendar: Calendar = .current) -> WakeLine? {
        guard let wake, wake.alarm.isOn else { return nil }
        if let pending = pending(now) {
            let time = WakeText.inline(pending.occurrence, now: now, calendar: calendar)
            switch pending.result {
            case .off: return WakeLine("Für heute aus.", .good)
            case .sending, .unclear, .morning: return WakeLine("Unklar, ob das iPhone \(time) klingelt. Sieh dort nach.", .hint)
            case .stays(let next): return next.map { WakeLine("Das iPhone klingelt \(WakeText.inline($0, now: now, calendar: calendar)).", .soft) } ?? WakeLine(Self.unsafe, .warn)
            case .notSent: return wake.isArmed ? WakeLine("Das iPhone klingelt \(time).", .soft) : WakeLine(Self.unsafe, .warn)
            }
        }
        guard wake.isArmed else { return WakeLine(Self.unsafe, .warn) }
        guard let next = next(now, calendar), wake.skipped.map({ abs($0.timeIntervalSince(next)) > 60 }) ?? true else { return nil }
        return WakeLine("Das iPhone klingelt \(WakeText.inline(next, now: now, calendar: calendar)).", .soft)
    }
    private static let unsafe = "Das iPhone ist nicht gestellt. Öffne dort Lichtstand."

    /// Was die Uhr selbst tut. `nil`: Sie stellt sich gerade.
    public func watch(now: Date, calendar: Calendar = .current) -> WakeLine? {
        // Ohne die Absicherung am iPhone verspricht auch die Uhr nichts.
        let isAlone = phone(now: now, calendar: calendar)?.tone == .warn
        switch machine.phase {
        case .listening, .ringing: return WakeLine("Achtet auf Bewegung", isAlone ? .hint : .good)
        case .planned(let ticket):
            guard machine.isReady else { return nil }
            if isAlone { return WakeLine("Die Uhr ist gestellt. Verlass dich nicht auf sie allein.", .hint) }
            if ticket.windowMinutes == 0 { return WakeLine("Bereit. Weckt dich \(WakeText.inline(ticket.occurrence, now: now, calendar: calendar)).", .good) }
            return WakeLine(WakeText.ready(opens: ticket.opens, now: now, calendar: calendar), .good)
        case .idle:
            guard let next = next(now, calendar) else { return WakeLine("Kein weiterer Termin", .soft) }
            switch machine.problem {
            case .tooFar: return WakeLine("\(WakeText.evening(before: next, now: now, calendar: calendar)) wieder öffnen. Die Uhr stellt sich höchstens 36 Stunden vorher.", .soft)
            case .backgroundOff: return WakeLine("Uhr nicht bereit. Schalte am iPhone in der Watch-App unter Allgemein die Hintergrundaktualisierung ein.", .warn)
            case .notApproved: return WakeLine("Die Uhr lässt Lichtstand gerade nicht wecken.", .warn)
            case .stuck: return WakeLine("Die Uhr hält am alten Wecker fest. Starte sie neu.", .warn)
            case .other, nil: return WakeLine("Die Uhr ist nicht gestellt.", .warn)
            }
        }
    }

    public func action(now: Date, calendar: Calendar = .current) -> Action {
        switch machine.phase {
        case .listening, .ringing: .confirm
        case .planned: .none
        case .idle: machine.problem == .tooFar || next(now, calendar) == nil ? .none : .retry
        }
    }

    /// Nach dem Termin: nennt keine vergangene Uhrzeit.
    private static let stillRinging = "Klingelt das iPhone noch, stoppe den Wecker dort."

    /// Ansicht direkt nach „Ich bin wach“.
    public func note(now: Date, calendar: Calendar = .current) -> Note? {
        guard let outcome else { return nil }
        let time = WakeText.inline(outcome.occurrence, now: now, calendar: calendar)
        switch outcome.result {
        case .sending: return Note(title: "iPhone wird benachrichtigt", text: nil, tone: .soft)
        case .off: return Note(title: "Guten Morgen", text: "Der iPhone-Wecker ist für heute aus.", tone: .good)
        case .stays(let next?) where next <= now: return Note(title: "iPhone-Wecker noch\u{00A0}an", text: Self.stillRinging, tone: .hint)
        case .stays(let next?): return Note(title: "iPhone-Wecker noch\u{00A0}an", text: "\(WakeText.moment(next, now: now, calendar: calendar)). Stell den Wecker dort aus.", tone: .hint)
        case .stays(nil): return Note(title: "Nicht abgesagt", text: "Sieh am iPhone nach, ob ein Wecker gestellt ist.", tone: .hint)
        case .notSent where outcome.occurrence <= now: return Note(title: "iPhone nicht erreicht", text: Self.stillRinging, tone: .hint)
        case .notSent where wake?.isArmed == true: return Note(title: "iPhone nicht erreicht", text: "Es klingelt \(time). Stell den Wecker dort aus.", tone: .hint)
        case .notSent: return Note(title: "iPhone nicht erreicht", text: "Sieh dort nach, ob ein Wecker gestellt ist.", tone: .hint)
        case .unclear where outcome.occurrence <= now: return Note(title: "Keine Antwort", text: Self.stillRinging, tone: .hint)
        case .unclear: return Note(title: "Keine Antwort", text: "Unklar, ob das iPhone \(time) klingelt. Sieh dort nach.", tone: .hint)
        case .morning: return Note(title: "Guten Morgen", text: Self.stillRinging, tone: .good)
        }
    }
}
