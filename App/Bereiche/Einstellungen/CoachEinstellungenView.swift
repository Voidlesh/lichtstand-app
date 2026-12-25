import LichtstandKit
import LichtstandUI
import SwiftUI

/// Wer im Gespräch antwortet und Essen schätzt, dazu Schlüssel, Modell und Zustimmungen für Claude.
struct CoachEinstellungenView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(ClaudeCoach.consentKey) private var hasConsent = false
    @AppStorage(ClaudeCoach.mealConsentKey) private var hasMealConsent = false
    @State private var key = ""
    @State private var hasKey = false
    @State private var isChecking = false
    @State private var message: String?

    private static let models: [(value: String, name: String)] = ClaudeModell.all.map { ($0.id, $0.name) }

    var body: some View {
        Form {
            providers
            if model.data.settings.coach == .claude {
                keySection
                modelSection
                consentSection
            }
        }
        .lichtForm()
        .navigationTitle("Assistent").navigationBarTitleDisplayMode(.inline)
        .onAppear { hasKey = SchluesselTresor.read() != nil }
    }

    private var providers: some View {
        Section {
            ForEach(AppSettings.CoachProvider.allCases, id: \.self) { provider in
                Button { model.update(\.settings, recompute: false) { $0.coach = provider } } label: { ProviderZeile(provider: provider, isSelected: model.data.settings.coach == provider) }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(model.data.settings.coach == provider ? .isSelected : [])
            }
        } header: { Text("Wer in Lichtstand antwortet") } footer: { Text("Beim Wechsel beginnt ein neues Gespräch.") }
        .listRowBackground(Theme.card)
    }

    private var keySection: some View {
        Section {
            if hasKey {
                Label("Schlüssel gespeichert", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.good)
                Button("Schlüssel löschen", role: .destructive, action: deleteKey)
            } else {
                SecureField("sk-ant-…", text: $key, prompt: Text("sk-ant-…").foregroundStyle(Theme.textSoft)).textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityLabel("Claude-Schlüssel")
                Button(action: saveKey) { HStack { Text("Prüfen und sichern"); Spacer(); if isChecking { ProgressView() } } }
                    .disabled(isChecking || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let message { Text(message).font(.footnote).foregroundStyle(Theme.textSoft) }
            Link("Schlüssel in der Claude Console anlegen", destination: URL(string: "https://platform.claude.com/settings/keys")!)
        } header: { Text("Eigener Schlüssel") } footer: {
            Text("Der Schlüssel liegt nur im Schlüsselbund dieses iPhones. Anthropic rechnet jede Antwort über dein Konto dort ab. Ein Claude-Abo reicht dafür nicht.")
        }
        .listRowBackground(Theme.card)
    }

    private var modelSection: some View {
        Section {
            MenueFeld(title: "Modell", selection: selectedModel, options: Self.models)
            Text(ClaudeModell.find(model.data.settings.claudeModel).note).font(.footnote).foregroundStyle(Theme.textSoft)
        } footer: { Text("Preise von Anthropic, Stand Dezember 2026.") }
        .listRowBackground(Theme.card)
    }

    private var consentSection: some View {
        Section {
            Toggle("Gespräche mit Lichtstand", isOn: withdrawal($hasConsent)).disabled(!hasConsent)
            Toggle("Essen beschreiben oder fotografieren", isOn: withdrawal($hasMealConsent)).disabled(!hasMealConsent)
        } header: { Text("Übertragung an Anthropic erlaubt") } footer: {
            Text("Hier kannst du nur widerrufen. Zustimmen kannst du dort, wo Claude zum ersten Mal gebraucht wird. Lichtstand zeigt dir vorher, was gesendet wird.")
        }
        .listRowBackground(Theme.card)
    }

    /// Ausschalten geht hier, einschalten nur dort, wo steht, was übertragen wird.
    private func withdrawal(_ consent: Binding<Bool>) -> Binding<Bool> {
        Binding(get: { consent.wrappedValue }, set: { if !$0 { consent.wrappedValue = false } })
    }

    private var selectedModel: Binding<String> {
        Binding(get: { ClaudeModell.find(model.data.settings.claudeModel).id }, set: { id in model.update(\.settings, recompute: false) { $0.claudeModel = id } })
    }

    private func saveKey() {
        let candidate = key.trimmingCharacters(in: .whitespacesAndNewlines)
        isChecking = true; message = nil
        Task {
            defer { isChecking = false }
            do {
                try await ClaudeCoach.check(key: candidate)
                try SchluesselTresor.save(candidate)
                key = ""; hasKey = true
            } catch { message = error.localizedDescription }
        }
    }

    private func deleteKey() {
        do { try SchluesselTresor.delete(); hasKey = false; message = nil } catch { message = error.localizedDescription }
    }
}

private struct ProviderZeile: View {
    let provider: AppSettings.CoachProvider, isSelected: Bool

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            FarbSymbol(symbol: symbol, color: isSelected ? Theme.accent : Theme.textFaint)
            VStack(alignment: .leading, spacing: 2) {
                Text(provider.coachName).foregroundStyle(Theme.text)
                Text(note).font(.footnote).foregroundStyle(Theme.textSoft)
            }
            Spacer(minLength: Theme.Space.s)
            if isSelected { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Theme.accent).accessibilityHidden(true) }
        }
        .frame(minHeight: 44).contentShape(.rect).accessibilityElement(children: .combine)
    }

    private var symbol: String { switch provider { case .rules: "list.bullet"; case .onDevice: "iphone"; case .claude: "cloud.fill" } }

    private var note: String {
        switch provider {
        case .rules: "Kurze Antworten aus deinen Berichten, nach festen Regeln. Ohne Internet, kostenlos."
        case .onDevice: GeraeteCoach.unavailableReason ?? "Freie Fragen, Apple Intelligence antwortet auf dem iPhone. Kostenlos."
        case .claude: "Freie Fragen, ausführlichere Antworten. Braucht Internet und einen eigenen, kostenpflichtigen Schlüssel."
        }
    }
}

extension AppSettings.CoachProvider {
    var coachName: String { switch self { case .rules: "Ohne Sprachmodell"; case .onDevice: "Auf dem iPhone"; case .claude: "Claude" } }
}
