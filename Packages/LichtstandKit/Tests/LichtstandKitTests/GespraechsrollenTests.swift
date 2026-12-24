import Testing
import LichtstandKit

struct GespraechsrollenTests {
    private func target(_ visible: Double, _ question: Double, _ help: Double?) -> ChatScroll {
        ChatScroll.target(visible: visible, question: question, help: help, gaps: 40)
    }

    /// Kleines iPhone: Mit offener Tastatur passt die Hilfe nicht, danach schon. Die Entscheidung folgt der Höhe.
    @Test func tastaturOffenDannZu() {
        #expect(target(175, 40, 160) == .help)
        #expect(target(435, 40, 160) == .question)
    }

    @Test func langeFrage() { #expect(target(435, 300, 160) == .help) }
    @Test func grosseSchrift() { #expect(target(450, 130, 370) == .help) }
    @Test func genauPassend() { #expect(target(240, 40, 160) == .question) }
    @Test func ohneHilfe() { #expect(target(100, 300, nil) == .question) }
}
