import Foundation
import LichtstandKit
import SwiftUI
import UniformTypeIdentifiers

/// Inhalt der Exportdatei.
struct ExportPaket: Encodable, Sendable {
    var app = "Lichtstand", format = 1, created = Date()
    let profile: UserProfile, settings: AppSettings
    let journal: [JournalEntry], tags: [JournalTag], meals: [MealEntry], foods: [Food]
    let routines: [Routine], customExercises: [Exercise], sessions: [StrengthSession], plans: [TrainingPlan], manualWorkouts: [Workout]
    let efforts: [String: Double]
    /// Tageswerte aus Apple Health, nur auf Wunsch.
    let days: [DayRecord]?

    init(_ data: UserCollections, records: [DayKey: DayRecord]?) {
        profile = data.profile; settings = data.settings; journal = data.journal; tags = data.tags; meals = data.meals; foods = data.foods
        routines = data.routines; customExercises = data.customExercises; sessions = data.sessions; plans = data.plans; manualWorkouts = data.manualWorkouts
        efforts = Dictionary(uniqueKeysWithValues: data.efforts.map { ($0.key.uuidString, $0.value) })
        days = records.map { $0.values.sorted { $0.day < $1.day } }
    }

    func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return try encoder.encode(self)
    }
}

struct JSONDokument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
