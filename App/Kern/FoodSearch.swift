import Foundation
import LichtstandKit

/// Lebensmittelsuche: zuerst eigene und Grundnahrungsmittel, dann Open Food Facts (offene Datenbank, ODbL).
/// Open Food Facts erlaubt 10 Suchen je Minute und keine Suche bei jedem Tastendruck: `online` erst beim Absenden aufrufen.
enum FoodSearch {
    enum Problem: LocalizedError {
        case tooMany, badCode, noNutrition(String)
        var errorDescription: String? {
            switch self {
            case .tooMany: "Das waren viele Suchen in kurzer Zeit. Warte eine Minute und versuche es noch einmal."
            case .badCode: "Das ist kein gültiger Barcode für Lebensmittel."
            case .noNutrition(let name): "Zu „\(name)“ sind keine Nährwerte hinterlegt. Lege es als eigenes Lebensmittel an."
            }
        }
    }

    /// Nur Open Food Facts; lokale Treffer liefert `local`. Bei Netzfehlern wirft die Suche.
    static func online(_ text: String) async throws -> [Food] {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2 else { return [] }
        do { return try await remote(query) } catch { throw NetworkText.problem(error) }
    }

    /// Sofort und ohne Netz, geeignet für die Suche beim Tippen.
    static func local(_ text: String) -> [Food] {
        let words = normalized(text).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [] }
        var seen: Set<String> = []
        let hits: [(food: Food, name: String)] = (LocalStore.storedFoods() + BasicFoods.all).compactMap { food in
            let name = normalized(food.name), all = name + " " + normalized(food.brand ?? "")
            guard words.allSatisfy(all.contains), seen.insert(food.id).inserted else { return nil }
            return (food, name)
        }
        // Treffer am Wortanfang zuerst, sonst bleibt die Reihenfolge: eigene vor allgemeinen.
        let front = hits.filter { $0.name.hasPrefix(words[0]) }, rest = hits.filter { !$0.name.hasPrefix(words[0]) }
        return (front + rest).prefix(25).map(\.food)
    }

    static func barcode(_ code: String) async throws -> Food? {
        let digits = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (8...14).contains(digits.count), digits.allSatisfy({ $0.isASCII && $0.isNumber }) else { throw Problem.badCode }
        if let known = LocalStore.storedFoods().first(where: { $0.id == foodID(digits) }) { return known }
        guard await Limiter.products.allows() else { throw Problem.tooMany }
        do {
            var parts = URLComponents(string: "https://world.openfoodfacts.org/api/v2/product/\(digits)")!
            parts.queryItems = [URLQueryItem(name: "fields", value: fields)]
            let (data, response) = try await URLSession.shared.data(for: request(parts))
            if (response as? HTTPURLResponse)?.statusCode == 404 { return nil }
            try NetworkText.check(response, service: "Open Food Facts")
            guard let answer = try JSONSerialization.jsonObject(with: data) as? [String: Any], let product = answer["product"] as? [String: Any] else { return nil }
            if let food = food(from: product, code: digits) { return food }
            throw Problem.noNutrition(name(of: product) ?? digits)
        } catch { throw NetworkText.problem(error) }
    }

    // MARK: Online

    private static let fields = "code,product_name,product_name_de,brands,nutriments,serving_quantity,serving_quantity_unit"

    private static func remote(_ query: String) async throws -> [Food] {
        let key = normalized(query)
        if let known = await Cache.shared.foods(for: key) { return known }
        guard await Limiter.searches.allows() else { throw Problem.tooMany }
        var foods: [Food]
        do { foods = try await searchService(query) } catch {
            // Ohne Netz hilft der zweite Weg auch nicht.
            if error is URLError || Task.isCancelled { throw error }
            guard await Limiter.searches.allows() else { throw error }
            foods = try await classicSearch(query)
        }
        var seen: Set<String> = []
        foods = foods.filter { seen.insert($0.id).inserted }
        await Cache.shared.keep(foods, for: key)
        return foods
    }

    /// Eigener Suchdienst von Open Food Facts: schnell und nach Treffergüte sortiert.
    private static func searchService(_ query: String) async throws -> [Food] {
        var parts = URLComponents(string: "https://search.openfoodfacts.org/search")!
        parts.queryItems = [
            // Sonderzeichen sind dort Suchbefehle, deshalb nur Buchstaben und Ziffern.
            URLQueryItem(name: "q", value: String(query.map { $0.isLetter || $0.isNumber ? $0 : " " })),
            URLQueryItem(name: "langs", value: "de"), URLQueryItem(name: "page_size", value: "40"), URLQueryItem(name: "fields", value: fields),
        ]
        return try await products(parts, list: "hits")
    }

    /// Klassische Suche als Ersatz, falls der Suchdienst ausfällt.
    private static func classicSearch(_ query: String) async throws -> [Food] {
        var parts = URLComponents(string: "https://world.openfoodfacts.org/cgi/search.pl")!
        parts.queryItems = [
            URLQueryItem(name: "search_terms", value: query), URLQueryItem(name: "search_simple", value: "1"), URLQueryItem(name: "action", value: "process"),
            URLQueryItem(name: "json", value: "1"), URLQueryItem(name: "lc", value: "de"), URLQueryItem(name: "page_size", value: "40"), URLQueryItem(name: "fields", value: fields),
        ]
        return try await products(parts, list: "products")
    }

    private static func products(_ parts: URLComponents, list: String) async throws -> [Food] {
        let (data, response) = try await URLSession.shared.data(for: request(parts))
        try NetworkText.check(response, service: "Open Food Facts")
        guard let answer = try JSONSerialization.jsonObject(with: data) as? [String: Any], let items = answer[list] as? [[String: Any]] else { throw NetworkText.Unreadable() }
        return items.compactMap { item in (item["code"] as? String).flatMap { food(from: item, code: $0) } }
    }

    private static func request(_ parts: URLComponents) -> URLRequest {
        var request = URLRequest(url: parts.url!); request.timeoutInterval = 15
        request.setValue("Lichtstand/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        return request
    }

    // MARK: Einträge lesen

    private static func foodID(_ code: String) -> String { "off-" + code }

    private static func name(of product: [String: Any]) -> String? {
        for key in ["product_name_de", "product_name"] {
            if let name = (product[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty { return name }
        }
        return nil
    }

    /// `nil`, wenn Name oder Kalorien fehlen oder die Angaben nicht stimmen können.
    private static func food(from product: [String: Any], code: String) -> Food? {
        guard let name = name(of: product), let values = product["nutriments"] as? [String: Any] else { return nil }
        func gram(_ key: String) -> Double? { number(values[key + "_100g"]).flatMap { (0...100).contains($0) ? $0 : nil } }
        let kilojoule = number(values["energy-kj_100g"]) ?? number(values["energy_100g"])
        guard let kcal = number(values["energy-kcal_100g"]) ?? kilojoule.map({ $0 / 4.184 }), (0...950).contains(kcal) else { return nil }
        let fiber = gram("fiber"), sugar = gram("sugars"), saturated = gram("saturated-fat"), salt = gram("salt") ?? gram("sodium").map { $0 * 2.5 }
        let gaps = [(Nutrients.Extra.fiber, fiber), (.sugar, sugar), (.saturatedFat, saturated), (.salt, salt)].filter { $0.1 == nil }.map(\.0)
        let nutrients = Nutrients(kcal: kcal, protein: gram("proteins") ?? 0, carbs: gram("carbohydrates") ?? 0, fat: gram("fat") ?? 0, fiber: fiber ?? 0,
                                  sugar: sugar ?? 0, saturatedFat: saturated ?? 0, salt: salt ?? 0, gaps: gaps)
        let unit = (product["serving_quantity_unit"] as? String)?.lowercased() ?? "g"
        let serving = number(product["serving_quantity"]).flatMap { ["g", "ml"].contains(unit) && (1...2000).contains($0) ? $0 : nil }
        return Food(id: foodID(code), name: name, brand: brand(product["brands"]), per100g: nutrients, servingGrams: serving)
    }

    /// Je nach Schnittstelle „Arla, Skyr“ oder ["xx:arla"].
    private static func brand(_ raw: Any?) -> String? {
        let first = (raw as? [String])?.first ?? (raw as? String)?.split(separator: ",").first.map(String.init)
        guard var brand = first?.trimmingCharacters(in: .whitespaces), !brand.isEmpty else { return nil }
        if brand.hasPrefix("xx:") {
            brand = String(brand.dropFirst(3)).replacingOccurrences(of: "-", with: " ")
            if brand == brand.lowercased() { brand = brand.capitalized }
        }
        return brand.isEmpty ? nil : brand
    }

    /// Zahlen kommen mal als Zahl, mal als Text.
    private static func number(_ raw: Any?) -> Double? {
        let value = (raw as? NSNumber)?.doubleValue ?? (raw as? String).flatMap { Double($0.replacingOccurrences(of: ",", with: ".")) }
        return value.flatMap { $0.isFinite ? $0 : nil }
    }

    private static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_DE")).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Hält die Grenzen des Dienstes ein, sonst sperrt er die Adresse.
    private actor Limiter {
        static let searches = Limiter(perMinute: 9), products = Limiter(perMinute: 14)
        private let limit: Int
        private var calls: [Date] = []
        init(perMinute: Int) { limit = perMinute }
        func allows() -> Bool {
            calls.removeAll { Date().timeIntervalSince($0) > 60 }
            guard calls.count < limit else { return false }
            calls.append(Date()); return true
        }
    }

    private actor Cache {
        static let shared = Cache()
        private var entries: [String: [Food]] = [:]
        func foods(for key: String) -> [Food]? { entries[key] }
        func keep(_ foods: [Food], for key: String) {
            if entries.count > 50 { entries = [:] }
            entries[key] = foods
        }
    }
}

/// Netzfehler als verständliche deutsche Sätze.
enum NetworkText {
    struct Unreadable: LocalizedError { var errorDescription: String? { "Die Antwort aus dem Internet war unlesbar. Versuche es später noch einmal." } }
    struct Status: LocalizedError {
        var service: String, code: Int
        var errorDescription: String? {
            switch code {
            case 429: "\(service) nimmt gerade keine weiteren Anfragen an. Warte eine Minute und versuche es noch einmal."
            case 500...: "\(service) ist gerade überlastet oder in Wartung. Versuche es später noch einmal."
            default: "\(service) hat die Anfrage abgelehnt (Fehler \(code))."
            }
        }
    }
    struct Connection: LocalizedError { var errorDescription: String? }

    static func check(_ response: URLResponse, service: String) throws {
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw Status(service: service, code: code) }
    }

    /// Übersetzt technische Fehler; eigene Meldungen und Abbrüche bleiben, wie sie sind.
    static func problem(_ error: Error) -> Error {
        if let url = error as? URLError {
            switch url.code {
            case .cancelled: return CancellationError()
            case .notConnectedToInternet, .dataNotAllowed: return Connection(errorDescription: "Du bist offline. Verbinde dich mit dem Internet und versuche es noch einmal.")
            case .timedOut: return Connection(errorDescription: "Die Verbindung dauert zu lange. Versuche es noch einmal.")
            default: return Connection(errorDescription: "Die Verbindung hat nicht geklappt. Versuche es noch einmal.")
            }
        }
        return error is LocalizedError || error is CancellationError ? error : Unreadable()
    }

    static func german(_ error: Error) -> String { problem(error).localizedDescription }
}
