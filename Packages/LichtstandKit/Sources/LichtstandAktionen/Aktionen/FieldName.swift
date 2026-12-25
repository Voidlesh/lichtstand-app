import Foundation

/// Deutsche Namen der Felder für Ablehnungen, die Menschen lesen. Ein Test verlangt für jedes Feld im Katalog einen Eintrag.
enum FieldName {
    static func german(_ path: String) -> String {
        let last = path.split(separator: ".").last.map { String($0.prefix { $0 != "[" }) } ?? ""
        return names[last] ?? "Angabe"
    }

    static let names: [String: String] = [
        "active": "Gleich starten", "amount": "Menge", "blocks": "Übungen", "carbs": "Kohlenhydrate", "change_id": "Änderung", "date": "Tag",
        "edits": "Änderungen", "effort": "Anstrengung", "entries": "Einträge", "equipment": "Gerät", "exercise_id": "Übung", "fat": "Fett", "fiber": "Ballaststoffe", "from": "Erster Tag",
        "goal": "Ziel", "grams": "Menge", "id": "Routine", "items": "Lebensmittel", "kcal": "Kalorien", "kind": "Art", "metric": "Messwert", "minutes": "Minuten", "muscle": "Muskel",
        "name": "Name", "plan_id": "Plan", "protein": "Protein", "query": "Suche", "question": "Frage", "repeat": "Wiederholte Wochen", "reps": "Wiederholungen", "rest_seconds": "Pause",
        "revision": "Stand der Einheit", "routine_id": "Routine", "salt": "Salz", "saturatedFat": "Gesättigte Fette", "seconds": "Sekunden", "sets": "Sätze",
        "slot": "Mahlzeit", "start": "Beginn", "status": "Status", "sugar": "Zucker", "tag_id": "Journal-Eintrag", "time": "Uhrzeit", "title": "Titel",
        "to": "Letzter Tag", "type": "Art der Änderung", "unit_id": "Einheit", "units": "Einheiten", "value": "Wert", "week": "Woche", "weekday": "Wochentag",
        "weeks": "Wochen", "weight_kg": "Gewicht",
        "check_in_id": "Check-in", "day": "Tag im Monat", "end": "Enddatum", "paused": "Pausiert", "rhythm": "Rhythmus", "task": "Aufgabe", "weekdays": "Wochentage",
    ]
}
