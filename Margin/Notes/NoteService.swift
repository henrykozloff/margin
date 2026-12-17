import Foundation
import MarginKit
import os

/// What every panel's notes share: the prompt presets, the model provider and the API key.
@MainActor
final class NoteService {
    let builder: PromptBuilder
    let provider: LLMProvider
    let apiKey: CachedSecret
    /// Checks a key before it is saved. Free: it only asks the API about the model.
    let checkKey: (String) async -> AnthropicProvider.KeyCheck
    /// Finds and reads the document a selection came from.
    let findDocument: @Sendable (Capture) async -> DocumentLookup

    init(builder: PromptBuilder, provider: LLMProvider, apiKey: CachedSecret,
         checkKey: @escaping (String) async -> AnthropicProvider.KeyCheck,
         findDocument: @escaping @Sendable (Capture) async -> DocumentLookup) {
        self.builder = builder
        self.provider = provider
        self.apiKey = apiKey
        self.checkKey = checkKey
        self.findDocument = findDocument
    }

    /// The real thing: presets from the app bundle, Claude through the Anthropic API,
    /// and the key from the login keychain.
    static func live() -> NoteService {
        guard let url = Bundle.main.url(forResource: "presets", withExtension: "json"),
              let presets = try? Presets.load(from: url) else {
            preconditionFailure("presets.json is missing from the app bundle or doesn't parse")
        }
        let apiKey = CachedSecret(store: KeychainSecretStore.anthropicAPIKey)
        let provider = AnthropicProvider(apiKey: { apiKey.value() })
        return NoteService(builder: PromptBuilder(presets: presets), provider: provider, apiKey: apiKey,
                           checkKey: { await provider.check(apiKey: $0) },
                           findDocument: DocumentService.live())
    }

    /// The reader's choices, read fresh for each new panel.
    var options: PromptOptions {
        let defaults = UserDefaults.standard
        return PromptOptions(
            styleID: defaults.string(forKey: DefaultsKey.styleID) ?? builder.presets.defaultStyle,
            lengthID: defaults.string(forKey: DefaultsKey.lengthID) ?? builder.presets.defaultLength,
            background: defaults.string(forKey: DefaultsKey.background) ?? "")
    }
}

/// A secret read from its store once, then kept in memory until it changes.
/// Requests read it off the main thread, so it is guarded by a lock.
final class CachedSecret: @unchecked Sendable {
    private let store: SecretStore
    private let lock = NSLock()
    private var cached: String??

    init(store: SecretStore) {
        self.store = store
    }

    func value() -> String? {
        lock.withLock {
            if let cached { return cached }
            let value = store.read()
            cached = .some(value)
            return value
        }
    }

    var isSet: Bool {
        guard let value = value() else { return false }
        return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func save(_ value: String) throws {
        try store.write(value)
        lock.withLock { cached = .some(value) }
    }

    func remove() throws {
        try store.delete()
        lock.withLock { cached = .some(nil) }
    }
}

extension Logger {
    static let notes = Logger(subsystem: "com.hkozloff4.margin", category: "notes")
}
