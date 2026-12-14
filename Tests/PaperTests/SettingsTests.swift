import Foundation
import Testing
@testable import PaperApp

private actor TestVault: APISecretStorage {
    private var values = [UUID: APISecret]()
    private(set) var reads = 0
    private var locked = false

    func lock() { locked = true }

    func read(_ id: UUID) throws -> APISecret {
        reads += 1
        guard let value = values[id] else { throw Issue("Missing key") }
        return value
    }

    func write(_ value: APISecret?, for id: UUID) throws {
        if locked { throw Issue("Keychain locked") }
        values[id] = value
    }
}

@Suite @MainActor
struct SettingsTests {
    private let suite = "SettingsTests.\(UUID().uuidString)"
    private let vault = TestVault()

    private func profile(provider: Provider = .custom, keychain: Bool = false) -> APIConfiguration {
        var config = APIConfiguration()
        config.provider = provider
        config.model = "example-model"
        config.usesKeychain = keychain
        config.base = provider == .custom ? "https://example.org/v1" : ""
        return config
    }

    @Test func selectionAndStorage() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = APISettings(defaults: defaults, storage: vault)
        let first = profile()
        var second = profile(provider: .anthropic, keychain: true)
        try await settings.save(first, key: "session-secret", activate: false)
        try await settings.save(second, key: "stored-secret", activate: false)
        #expect(settings.configurations.count == 2)
        #expect(settings.active?.id == first.id)
        let custom = try await settings.activeProfile.request("test")
        #expect(custom.url?.path == "/v1/chat/completions")
        #expect(custom.value(forHTTPHeaderField: "Authorization") == "Bearer session-secret")
        try settings.activate(second.id)
        second.name = "Personal"
        try await settings.save(second, key: "", activate: false)
        let metadata = try #require(defaults.persistentDomain(forName: suite)?.values.first as? Data)
        #expect(!String(decoding: metadata, as: UTF8.self).contains("secret"))

        let restored = APISettings(defaults: defaults, storage: vault)
        #expect(restored.active?.name == "Personal")
        #expect(restored.activeProfile.valid)
        #expect(restored.activeProfile.key.isEmpty)
        #expect(await vault.reads == 0)
        let anthropic = try await restored.activeProfile.request("test")
        #expect(anthropic.url?.host == "api.anthropic.com")
        #expect(anthropic.value(forHTTPHeaderField: "x-api-key") == "stored-secret")
        #expect(anthropic.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(await vault.reads == 1)

        try restored.activate(first.id)
        #expect(!restored.activeProfile.valid)
        try restored.activate(second.id)
        try await restored.remove(second.id)
        #expect(restored.active == nil)
        #expect(!restored.activeProfile.valid)
        #expect(restored.configurations.count == 1)
        await #expect(throws: Issue.self) { try await vault.read(second.id) }
    }

    @Test func destinationAndKeyProtection() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = APISettings(defaults: defaults, storage: vault)
        var config = profile(keychain: true)
        try await settings.save(config, key: "original", activate: true)
        var mismatched = settings.activeProfile
        mismatched.base = "https://other.invalid"
        await #expect(throws: Issue.self) { try await mismatched.request("test") }
        config.base = "https://other.invalid"
        await #expect(throws: Issue.self) { try await settings.save(config, key: "", activate: true) }
        #expect(settings.activeProfile.url?.host == "example.org")
        config.usesKeychain = false
        try await settings.save(config, key: "temporary", activate: true)
        await #expect(throws: Issue.self) { try await vault.read(config.id) }
        #expect(settings.activeProfile.key == "temporary")
        config.model = "revised-model"
        try await settings.save(config, key: "", activate: false)
        #expect(settings.activeProfile.key == "temporary")
        try await settings.clearKey(config.id)
        #expect(!settings.activeProfile.valid)
        #expect(settings.active?.model == "revised-model")
        #expect(settings.configurations.count == 1)
    }

    @Test func failedKeychainOperationsLeaveProfilesUntouched() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = APISettings(defaults: defaults, storage: vault)
        var config = profile(provider: .openAI, keychain: true)
        try await settings.save(config, key: "key", activate: true)
        await vault.lock()
        config.model = "replacement"
        await #expect(throws: Issue.self) { try await settings.save(config, key: "new", activate: false) }
        await #expect(throws: Issue.self) { try await settings.remove(config.id) }
        #expect(!settings.busy)
        #expect(settings.active?.model == "example-model")
        let request = try await settings.activeProfile.request("confirm")
        #expect(request.url?.host == "api.openai.com")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer key")
    }

    @Test func restrictEndpoints() {
        for base in ["http://example.org", "https:///v1", "https://user:pass@example.org",
                     "https://example.org/path?key=a", "https://example.org/#x", "https://example.org:90000"] {
            #expect(Profile(base: base).url == nil)
        }
        for base in ["http://[::1]:8080/v1", "http://localhost:3000", "http://127.0.0.1:8080/v1"] {
            #expect(Profile(base: base).url != nil)
        }
        #expect(!Profile(provider: .openAI, model: "model", key: "prefix\r\nsuffix").valid)
    }

    @Test func releaseComparison() {
        let release = Data(#"{"tag_name":"v1.10.0","draft":false,"prerelease":false}"#.utf8)
        #expect(ReleaseCheck.evaluate(status: 200, data: release, installed: "1.9.9") == .newer("v1.10.0"))
        #expect(ReleaseCheck.evaluate(status: 200, data: release, installed: "1.10") == .current("v1.10.0"))
        #expect(ReleaseCheck.evaluate(status: 200, data: release, installed: "dev") == .unversioned)
        #expect(ReleaseCheck.evaluate(status: 200, data: Data(), installed: "1.0") == .unversioned)
        #expect(ReleaseCheck.evaluate(status: 500, data: release, installed: "1.0") == .failed(500))
    }

    @Test func privateReleaseComparison() {
        let releases = Data(#"[{"tag_name":"v3.0","draft":true,"prerelease":false},{"tag_name":"v2.0","draft":false,"prerelease":false}]"#.utf8)
        #expect(ReleaseCheck.cliResult(releases, installed: "1.0") == .newer("v2.0"))
        #expect(ReleaseCheck.cliResult(Data("[]".utf8), installed: "1.0") == .noRelease)
        #expect(ReleaseCheck.cliResult(Data(), installed: "1.0") == .cliFailed)
    }

    @Test func releaseAccessErrors() async {
        let empty = await ReleaseCheck.check(installed: "1.0") { url in
            url.path.hasSuffix("/latest") ? (404, Data()) : (200, Data("[]".utf8))
        }
        #expect(empty == .noRelease)
        let inaccessible = await ReleaseCheck.check(installed: "1.0") { _ in (404, Data()) }
        #expect(inaccessible == .inaccessible)
        let offline = await ReleaseCheck.check(installed: "1.0") { _ in throw URLError(.notConnectedToInternet) }
        #expect(offline == .networkError)
    }
}
