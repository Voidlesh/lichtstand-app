import Foundation

/// Die Dienste mit eigener Anleitung. Menünamen und Adressen stehen nur hier, sie ändern sich ab und zu.
/// Zuletzt geprüft im Dezember 2026 an den Hilfeseiten von Anthropic und OpenAI.
enum Dienst: CaseIterable {
    case claude, chatgpt, other

    var name: String { switch self { case .claude: "Claude"; case .chatgpt: "ChatGPT"; case .other: "Andere" } }

    /// Steht bei der Auswahl, bevor der Nutzer etwas freigibt.
    var note: String {
        switch self {
        case .claude: "Geht auch im kostenlosen Tarif. Dort erlaubt Claude nur einen eigenen Connector."
        case .chatgpt: "Laut OpenAI geht das nur mit ChatGPT Business, Enterprise oder Edu. Bei Business muss es ein Admin oder Besitzer einrichten. Es geht nur im Browser, nicht in der App."
        case .other: "Deine KI muss MCP können. MCP ist der Anschluss, über den eine KI andere Dienste liest."
        }
    }
    var help: (title: String, url: URL)? {
        switch self {
        case .claude: ("Hilfe von Claude", URL(string: "https://support.claude.com/de/articles/11175166")!)
        case .chatgpt: ("Hilfe von ChatGPT", URL(string: "https://help.openai.com/en/articles/12584461-connecting-custom-mcp-servers-in-chatgpt")!)
        case .other: nil
        }
    }

    /// `address`: steht zum Kopieren unter dem Schritt.
    struct Step { let text: String; var address: Address? }
    enum Address: Equatable { case page(String), lichtstand }

    /// Bis zur Seite für den Code. Wann die sich öffnet, ist je Dienst verschieden, deshalb verspricht es kein Schritt.
    var steps: [Step] {
        switch self {
        case .claude: [Step(text: "Öffne im Browser bei Claude die Seite für Connectoren, auf Englisch Connectors:", address: .page("https://claude.ai/customize/connectors")),
                       Step(text: "Tippe auf „Hinzufügen“ oder „Add“, dann auf „Benutzerdefinierten Connector hinzufügen“ oder „Add custom connector“. Als Adresse gibst du ein:", address: .lichtstand),
                       Step(text: "Tippe auf „Weiter“. Beim „Anmeldeverfahren“ bleibt „OAuth“ stehen, wie Claude es vorschlägt. Tippe auf „Hinzufügen“ und, falls es dort steht, auf „Verbinden“.")]
        case .chatgpt: [Step(text: "Öffne chatgpt.com im Browser und dort die Seite „Plugins“."),
                        Step(text: "Tippe auf das Plus und dann auf „Add custom MCP server“. Gib einen Namen ein, zum Beispiel „Lichtstand“. Unter „Connection“ gibst du als Adresse ein:", address: .lichtstand),
                        Step(text: "Wähle als Anmeldung „OAuth“. Setze das Häkchen bei „I understand and want to continue“ und tippe auf „Create as a plugin“."),
                        Step(text: "Installiere das Plugin.")]
        case .other: [Step(text: "Öffne in deiner KI die Einstellungen für MCP-Server."),
                      Step(text: "Füge einen Server hinzu. Als Adresse gibst du ein:", address: .lichtstand),
                      Step(text: "Fragt deine KI nach der Anmeldung, wähle „OAuth“. Das heißt nur, dass du das Verbinden auf unserer Seite bestätigst.")]
        }
    }
}
