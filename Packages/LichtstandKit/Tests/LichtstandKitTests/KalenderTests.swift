import Foundation
import Testing
@testable import LichtstandAktionen
@testable import LichtstandKit

/// Termine lesen: was hinausgeht, was hierbleibt und wo Schluss ist.
@Suite struct KalenderTests {
    private func read(_ answer: CalendarAnswer, from: Int = 0, to: Int = 6, now: Date = at(lastDay, 19), channel: ActionSpec.Channel = .assistant) -> Result<JSONValue, ActionFailure> {
        var world = planWorld()
        world.now = now; world.appointments = answer
        return ActionReader.run("get_calendar", ["from": .string(lastDay.adding(from).description), "to": .string(lastDay.adding(to).description)], channel: channel, in: world.read)
    }
    private func events(_ items: [Appointment], from: Int = 0, to: Int = 6) throws -> [JSONValue] {
        try #require(try read(.read(items, calendars: ["a"]), from: from, to: to).get()["events"]?.items)
    }
    private func titled(_ title: String?) -> String? { Appointment(start: at(lastDay, 9), end: at(lastDay, 10), isAllDay: false, title: title).shareableTitle }

    @Test func nurVierAngaben() throws {
        let trip = Appointment(start: lastDay.adding(3).start(berlin), end: lastDay.adding(5).start(berlin).addingTimeInterval(-1), isAllDay: true, title: "Wochenende am See")
        let night = Appointment(start: at(lastDay, 23), end: at(lastDay.adding(1), 6), isAllDay: false, title: nil)
        let found = try events([trip, night])
        #expect(found == [
            ["date": .string(lastDay.description), "start": "23:00", "end_date": .string(lastDay.adding(1).description), "end": "06:00", "all_day": false],
            ["date": .string(lastDay.adding(3).description), "end_date": .string(lastDay.adding(4).description), "all_day": true, "title": "Wochenende am See"],
        ])
        let midnight = Appointment(start: trip.start, end: lastDay.adding(4).start(berlin), isAllDay: true, title: nil)
        #expect(try events([midnight]).first?["end_date"] == nil, "Ein ganzer Tag endet nicht am nächsten")
    }

    /// Was am Rand hineinragt, zählt. Was genau um Mitternacht endet, nicht.
    @Test func raenderDesZeitraums() throws {
        let day = lastDay.adding(1), start = day.start(berlin)
        func one(_ from: Date, _ to: Date) throws -> Int { try events([Appointment(start: from, end: to, isAllDay: false, title: "x")], from: 1, to: 1).count }
        #expect(try one(at(lastDay, 23), start) == 0)
        #expect(try one(at(lastDay, 23), start.addingTimeInterval(60)) == 1)
        #expect(try one(start, start) == 1)
        #expect(try one(day.adding(1).start(berlin), day.adding(1).start(berlin)) == 0)
        #expect(try one(at(lastDay, 1), at(day.adding(3), 1)) == 1)
    }

    @Test func zuVieleWerdenGekuerztUndGenannt() throws {
        let many = (0..<75).reversed().map { Appointment(start: at(lastDay, 8).addingTimeInterval(Double($0) * 600), end: at(lastDay, 8).addingTimeInterval(Double($0) * 600 + 300), isAllDay: false, title: "Termin \($0)") }
        let answer = try read(.read(many, calendars: ["a"])).get()
        #expect(answer["events"]?.items?.count == 60 && answer["omitted"] == 15 && answer["events"]?.items?.first?["title"] == "Termin 0")
        #expect(try read(.read([], calendars: ["a"])).get()["omitted"] == 0)
    }

    @Test func zeitraumHatGrenzen() {
        let open = CalendarAnswer.read([], calendars: ["a"])
        #expect(read(open, from: -14, to: -1).failure == nil && read(open, from: 107, to: 120).failure == nil)
        #expect(read(open, from: -15, to: -10).isInvalid && read(open, from: 115, to: 121).isInvalid && read(open, from: 0, to: 14).isInvalid && read(open, from: 2, to: 1).isInvalid)
    }

    /// Ohne Zustimmung, Recht oder Auswahl kommt nie ein Termin, und der Grund steht da.
    @Test func ohneErlaubnisNichts() throws {
        #expect(ReadContext(now: at(lastDay, 19), calendar: berlin, isDemo: false).appointments == .off)
        for answer in [CalendarAnswer.off, .noPermission, .noneChosen, .gone] {
            let failure = try #require(read(answer).failure)
            #expect(failure.code == "not_shared" && failure.userText.hasSuffix(".") && !failure.userText.contains("not_"))
            try ActionFailure.form.check(failure.reply)
        }
        #expect(read(.read(sampleAppointments, calendars: ["a"]), channel: .mcp).failure == .unknown)
        #expect(ActionCatalog.find("get_calendar")?.channels == [.assistant])
    }

    @Test func geschuetzteTitelBleibenHier() throws {
        for title in ["Zyklus Tag 1", "Blutabnahme Dr. Muster", "Laborwerte besprechen", "Meine Tage", "Vitamin D Kontrolle", "Wecker stellen", "Pille abholen", "BZ 120 nüchtern", "Kontrolle, Eisenwert"] {
            #expect(titled(title) == nil, "\(title)")
        }
        // Der Termin selbst bleibt sichtbar, nur ohne Titel, wie einer, der nie einen hatte.
        let hidden = Appointment(start: at(lastDay, 9), end: at(lastDay, 10), isAllDay: false, title: "Blutabnahme"), nameless = Appointment(start: at(lastDay, 9), end: at(lastDay, 10), isAllDay: false, title: nil)
        #expect(try events([hidden]) == events([nameless]))
    }

    @Test func titelOhneAdressenUndKurz() {
        #expect(titled("Zoom https://zoom.example/j/123?pwd=abc mit Team") == "Zoom mit Team")
        #expect(titled("Treffen www.example.org") == "Treffen" && titled("meet.example.com/abc-def") == nil && titled("Anruf von max@example.org") == "Anruf von")
        #expect(titled("Zahnarzt\nRaum\u{200B} 2") == "Zahnarzt Raum 2" && titled("  ") == nil && titled("") == nil)
        #expect(titled("Prüfung um 9.30 Uhr") == "Prüfung um 9.30 Uhr" && titled("Lauf 10 km") == "Lauf 10 km")
        #expect(titled(String(repeating: "lang ", count: 4000))?.unicodeScalars.count ?? 99 <= 80)
    }
}
