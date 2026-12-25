import Foundation

/// Die Dienste mit eigener Anleitung. Menünamen und Adressen stehen nur hier, sie ändern sich ab und zu.
/// Zuletzt geprüft im Dezember 2026 an den Hilfeseiten von Anthropic und OpenAI.
enum Dienst: CaseIterable {
    case claude, chatgpt, other

    var name: String { switch self { case .claude: "Claude"; case .chatgpt: "ChatGPT"; case .other: "Andere" } }

    /// Steht bei der Auswahl, bevor der Nutzer etwas freigibt.
    var note: String {
        switch self {
        case .claude: "Geht auch im kostenlosen Tarif, dort mit einer eigenen Verbindung."
        case .chatgpt: "Ob ChatGPT eigene Verbindungen erlaubt, hängt von deinem Tarif ab. Sieh dort zuerst nach."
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

    /// Wohin die Adresse von Lichtstand gehört. Unter dem letzten Schritt steht sie selbst.
    var steps: [String] {
        switch self {
        case .claude: ["Öffne claude.ai/customize/connectors im Browser. Das ist die Seite „Connectoren“ (Connectors).",
                       "Tippe auf „Hinzufügen“ (Add), dann auf „Benutzerdefinierten Connector hinzufügen“ (Add custom connector). Als Adresse gibst du ein:"]
        case .chatgpt: ["Öffne chatgpt.com im Browser und dort die Seite „Plugins“. In der App geht es nicht.",
                        "Füge mit „Add custom MCP server“ einen eigenen Server hinzu. Als Adresse gibst du ein:"]
        case .other: ["Öffne in deiner KI die Einstellungen für MCP-Server.",
                      "Füge einen Server hinzu. Wähle als Anmeldung „OAuth“, falls deine KI danach fragt. Als Adresse gibst du ein:"]
        }
    }

}
