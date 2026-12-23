import CoreLocation
import Foundation
import MapKit
import Observation

/// Aktuelles Wetter von Open-Meteo, der Ortsname dazu von Apple. Beide bekommen nur auf zwei Nachkommastellen gerundete
/// Koordinaten (rund 1 km).
@MainActor @Observable
final class WeatherService {
    static let shared = WeatherService()

    /// Was für das Wetter das iPhone verlässt. Steht überall, wo man es einschalten kann.
    static let privacy = "Dafür schickt Lichtstand deinen auf etwa einen Kilometer gerundeten Standort an Open-Meteo und für den Ortsnamen an Apple. Gesundheitswerte sind nicht dabei."

    struct Current { var temperature: Double, symbol: String, text: String, place: String? }
    private(set) var current: Current?
    private(set) var problem: String?

    @ObservationIgnored private var loaded: Date?
    @ObservationIgnored private var isLoading = false
    /// Falsch, sobald das Wetter ausgeschaltet ist. Eine laufende Abfrage hört dann auf, bevor der Standort das iPhone verlässt.
    @ObservationIgnored private var isWanted = false
    @ObservationIgnored private let locator = Locator()
    private static let lifetime: TimeInterval = 30 * 60

    private init() {}

    #if DEBUG
    /// Festes Wetter für die Bilder der CI, dort gibt es keinen Standort.
    func show(_ sample: Current) { current = sample; loaded = Date() }
    #endif

    /// Nach dem Ausschalten: laufende Abfrage verwerfen, Werte vergessen.
    func stop() { isWanted = false; current = nil; problem = nil; loaded = nil }

    func refresh() async {
        isWanted = true
        if let loaded, Date().timeIntervalSince(loaded) < Self.lifetime { return }
        guard !isLoading else { return }
        isLoading = true; defer { isLoading = false }
        do {
            let exact = try await locator.locate()
            guard isWanted else { return }
            let latitude = Self.rounded(exact.coordinate.latitude), longitude = Self.rounded(exact.coordinate.longitude)
            async let place = Self.placeName(latitude: latitude, longitude: longitude)
            let answer = try await Self.fetch(latitude: latitude, longitude: longitude)
            let (symbol, text) = Self.describe(answer.current.weather_code, isDay: answer.current.is_day == 1)
            let name = await place
            guard isWanted else { return }
            current = Current(temperature: answer.current.temperature_2m, symbol: symbol, text: text, place: name)
            problem = nil; loaded = Date()
        } catch is CancellationError {
        } catch {
            guard isWanted else { return }
            // Ein paar Stunden altes Wetter hilft nicht mehr weiter.
            if loaded.map({ Date().timeIntervalSince($0) > 2 * 3600 }) ?? true { current = nil }
            problem = NetworkText.german(error)
        }
    }

    private static func rounded(_ value: Double) -> Double { (value * 100).rounded() / 100 }

    private struct Answer: Decodable, Sendable {
        struct Now: Decodable, Sendable { var temperature_2m: Double, weather_code: Int, is_day: Int }
        var current: Now
    }

    private static func fetch(latitude: Double, longitude: Double) async throws -> Answer {
        var parts = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        parts.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.2f", latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day"),
        ]
        var request = URLRequest(url: parts.url!); request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        try NetworkText.check(response, service: "Der Wetterdienst")
        return try JSONDecoder().decode(Answer.self, from: data)
    }

    private static func placeName(latitude: Double, longitude: Double) async -> String? {
        guard let request = MKReverseGeocodingRequest(location: CLLocation(latitude: latitude, longitude: longitude)) else { return nil }
        request.preferredLocale = Locale(identifier: "de_DE")
        let items = try? await request.mapItems
        return items?.first?.addressRepresentations?.cityName
    }

    /// WMO-Wettercodes, wie Open-Meteo sie liefert.
    private static func describe(_ code: Int, isDay: Bool) -> (String, String) {
        switch code {
        case 0: (isDay ? "sun.max.fill" : "moon.stars.fill", "Klar")
        case 1: (isDay ? "sun.max.fill" : "moon.stars.fill", "Überwiegend klar")
        case 2: (isDay ? "cloud.sun.fill" : "cloud.moon.fill", "Teils bewölkt")
        case 3: ("cloud.fill", "Bedeckt")
        case 45, 48: ("cloud.fog.fill", "Nebel")
        case 51, 53, 55: ("cloud.drizzle.fill", "Nieselregen")
        case 56, 57: ("cloud.sleet.fill", "Gefrierender Niesel")
        case 61, 63: ("cloud.rain.fill", "Regen")
        case 65: ("cloud.heavyrain.fill", "Starker Regen")
        case 66, 67: ("cloud.sleet.fill", "Gefrierender Regen")
        case 71, 73, 75, 77: ("cloud.snow.fill", "Schnee")
        case 80, 81: (isDay ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill", "Schauer")
        case 82: ("cloud.heavyrain.fill", "Kräftige Schauer")
        case 85, 86: ("cloud.snow.fill", "Schneeschauer")
        case 95: ("cloud.bolt.rain.fill", "Gewitter")
        case 96, 99: ("cloud.hail.fill", "Gewitter mit Hagel")
        default: ("cloud.fill", "Wechselhaft")
        }
    }
}

/// Fragt den ungefähren Standort genau einmal ab.
@MainActor
private final class Locator: NSObject, CLLocationManagerDelegate {
    enum Problem: LocalizedError {
        case denied, notFound
        var errorDescription: String? {
            switch self {
            case .denied: "Für das Wetter fehlt der Standort. Du kannst ihn in den iOS-Einstellungen unter Lichtstand erlauben."
            case .notFound: "Dein Standort ließ sich gerade nicht bestimmen."
            }
        }
    }

    private let manager = CLLocationManager()
    private var waiting: CheckedContinuation<CLLocation, any Error>?

    override init() {
        super.init()
        manager.desiredAccuracy = kCLLocationAccuracyReduced
        manager.delegate = self
    }

    func locate() async throws -> CLLocation {
        try await withCheckedThrowingContinuation { continuation in
            finish(.failure(CancellationError()))       // höchstens eine Anfrage zur Zeit
            waiting = continuation
            if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() } else { proceed() }
        }
    }

    private func proceed() {
        guard waiting != nil else { return }
        switch manager.authorizationStatus {
        case .notDetermined: break
        case .authorizedAlways, .authorizedWhenInUse: manager.requestLocation()
        default: finish(.failure(Problem.denied))
        }
    }

    private func finish(_ result: Result<CLLocation, any Error>) {
        waiting?.resume(with: result); waiting = nil
    }

    // Core Location ruft auf dem Thread zurück, auf dem der Manager entstand: dem Hauptthread.
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated { proceed() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        MainActor.assumeIsolated { finish(.success(location)) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        let isDenied = (error as? CLError)?.code == .denied
        MainActor.assumeIsolated { finish(.failure(isDenied ? Problem.denied : Problem.notFound)) }
    }
}
