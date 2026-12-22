import Foundation

/// Vorgeschlagene Tagebuch-Einträge. Die IDs `alcohol` und `smoking` liest auch das biologische Alter.
public enum DefaultTags {
    public static let all: [JournalTag] = [
        JournalTag(id: "mood", name: "Stimmung", symbol: "face.smiling", input: .scale, daypart: .evening, isPinned: true),
        JournalTag(id: "soreness", name: "Muskelkater", symbol: "figure.strengthtraining.traditional", input: .scale, daypart: .morning),
        JournalTag(id: "illness", name: "Krank gefühlt", symbol: "facemask.fill", daypart: .morning),
        JournalTag(id: "pain", name: "Schmerzen", symbol: "bandage.fill", daypart: .morning, isActive: false),
        JournalTag(id: "morning-light", name: "Morgens Tageslicht", symbol: "sun.max.fill", daypart: .morning),
        JournalTag(id: "creatine", name: "Kreatin", symbol: "pill.fill", daypart: .morning),
        JournalTag(id: "vitamin-d", name: "Vitamin D", symbol: "sun.min.fill", daypart: .morning, isActive: false),
        JournalTag(id: "stress-day", name: "Stressiger Tag", symbol: "bolt.fill", daypart: .day, isPinned: true),
        JournalTag(id: "stretching", name: "Dehnen", symbol: "figure.flexibility", daypart: .day),
        JournalTag(id: "sauna", name: "Sauna", symbol: "thermometer.sun.fill", daypart: .day),
        JournalTag(id: "cold-shower", name: "Kalt geduscht", symbol: "snowflake", daypart: .day),
        JournalTag(id: "meditation", name: "Meditation", symbol: "brain.head.profile", daypart: .day),
        JournalTag(id: "social", name: "Zeit mit Freunden", symbol: "person.2.fill", daypart: .day),
        JournalTag(id: "travel", name: "Auf Reisen", symbol: "airplane", daypart: .day, isActive: false),
        JournalTag(id: "smoking", name: "Rauchen", symbol: "smoke.fill", input: .amount(unit: "Zigaretten", step: 1), daypart: .day),
        JournalTag(id: "late-caffeine", name: "Koffein nach 15 Uhr", symbol: "cup.and.saucer.fill", daypart: .day, isPinned: true),
        JournalTag(id: "alcohol", name: "Alkohol", symbol: "wineglass.fill", input: .amount(unit: "Gläser", step: 1), daypart: .evening, isPinned: true),
        JournalTag(id: "late-meal", name: "Spät gegessen", symbol: "fork.knife", daypart: .evening),
        JournalTag(id: "late-training", name: "Spät trainiert", symbol: "figure.run", daypart: .evening),
        JournalTag(id: "screen-in-bed", name: "Bildschirm im Bett", symbol: "iphone", daypart: .evening, isPinned: true),
        JournalTag(id: "reading", name: "Im Bett gelesen", symbol: "book.fill", daypart: .evening),
        JournalTag(id: "magnesium", name: "Magnesium", symbol: "pills.fill", daypart: .evening),
        JournalTag(id: "melatonin", name: "Melatonin", symbol: "moon.zzz.fill", daypart: .evening, isActive: false),
        JournalTag(id: "cool-bedroom", name: "Kühles Schlafzimmer", symbol: "thermometer.snowflake", daypart: .evening),
        JournalTag(id: "earplugs", name: "Ohrstöpsel", symbol: "ear.fill", daypart: .evening, isActive: false),
    ]
}
