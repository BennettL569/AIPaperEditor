import Foundation
import Observation
import Security

// This is the entire persisted record. Secrets live in memory or in Keychain.
struct APIConfiguration: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    var name = ""
    var provider = Provider.custom
    var base = ""
    var model = ""
    var usesKeychain = false

    init(id: UUID = UUID()) { self.id = id }

    var profile: Profile { Profile(provider: provider, base: base, model: model) }

    var normalized: Self {
        var result = self
        result.base = provider == .custom ? base.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        result.model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        result.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.name.isEmpty { result.name = result.model }
        return result
    }
}

// Bind each saved secret to its destination. Changing UserDefaults alone must
// never redirect an existing Keychain credential to a different API.
struct APISecret: Codable, Sendable {
    let endpoint: URL
    let provider: Provider
    let key: String
}

protocol APISecretStorage: Sendable {
    func read(_ id: UUID) async throws -> APISecret
    func write(_ value: APISecret?, for id: UUID) async throws
}

private actor APIKeychain: APISecretStorage {
    private func query(_ id: UUID) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword,
         kSecAttrService: "AIPaperEditor.API",
         kSecAttrAccount: id.uuidString,
         kSecAttrSynchronizable: false]
    }

    private func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else {
            throw Issue(tr("无法访问钥匙串（\(status)）。请解锁钥匙串，或在设置中重新输入密钥。",
                           "Keychain is unavailable (\(status)). Unlock it or re-enter the API key in Settings."))
        }
    }

    func read(_ id: UUID) throws -> APISecret {
        var search = query(id)
        search[kSecReturnData] = true
        search[kSecMatchLimit] = kSecMatchLimitOne
        var item: CFTypeRef?
        try check(SecItemCopyMatching(search as CFDictionary, &item))
        guard let data = item as? Data, let value = try? JSONDecoder().decode(APISecret.self, from: data) else {
            throw Issue(tr("无法读取密钥，请在设置中重新输入。", "Re-enter the unreadable API key in Settings."))
        }
        return value
    }

    func write(_ value: APISecret?, for id: UUID) throws {
        var attributes = query(id)
        guard let value else {
            let status = SecItemDelete(attributes as CFDictionary)
            if status != errSecItemNotFound { try check(status) }
            return
        }
        let data = try JSONEncoder().encode(value)
        let status = SecItemUpdate(attributes as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
            attributes[kSecValueData] = data
            attributes[kSecAttrLabel] = "AIPaperEditor API"
            try check(SecItemAdd(attributes as CFDictionary, nil))
        } else {
            try check(status)
        }
    }
}

@MainActor @Observable
final class APISettings {
    private struct Archive: Codable {
        var configurations = [APIConfiguration]()
        var activeID: UUID?
    }
    private static let key = "apiConfigurations.v1"
    private let defaults: UserDefaults
    private let storage: any APISecretStorage
    private var archive: Archive
    private var sessionKeys = [UUID: String]()
    private(set) var busy = false

    init(defaults: UserDefaults = .standard, storage: any APISecretStorage = APIKeychain()) {
        self.defaults = defaults
        self.storage = storage
        if let data = defaults.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(Archive.self, from: data) {
            archive = saved
        } else {
            archive = Archive()
        }
    }

    var configurations: [APIConfiguration] { archive.configurations }
    var active: APIConfiguration? { configurations.first { $0.id == archive.activeID } }

    func hasKey(_ config: APIConfiguration) -> Bool {
        config.usesKeychain || sessionKeys[config.id] != nil
    }

    var activeProfile: Profile {
        guard let config = active else { return Profile() }
        var result = config.profile
        if config.usesKeychain {
            result.savedKey = (config.id, storage)
        } else {
            result.key = sessionKeys[config.id] ?? ""
        }
        return result
    }

    func activate(_ id: UUID) throws {
        guard !busy, configurations.contains(where: { $0.id == id }) else { return }
        var next = archive
        next.activeID = id
        defaults.set(try JSONEncoder().encode(next), forKey: Self.key)
        archive = next
    }

    func save(_ input: APIConfiguration, key: String, activate: Bool) async throws {
        let config = input.normalized
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let original = configurations.first { $0.id == config.id }
        guard !config.model.isEmpty, let endpoint = config.profile.url else {
            throw Issue(tr("请填写模型和有效的 API 地址。", "Enter a model and a valid API URL."))
        }
        if key.isEmpty {
            guard let original, original.provider == config.provider, original.base == config.base,
                  original.usesKeychain == config.usesKeychain, hasKey(original) else {
                throw Issue(tr("请输入此配置的 API 密钥。", "Enter an API key for this configuration."))
            }
        } else if !Profile.validKey(key) {
            throw Issue(tr("API 密钥不能包含空格或换行。", "Remove spaces and line breaks from the API key."))
        }

        var next = archive
        if let index = configurations.firstIndex(where: { $0.id == config.id }) {
            next.configurations[index] = config
        } else {
            next.configurations.append(config)
        }
        if activate || configurations.isEmpty { next.activeID = config.id }
        let resolved = key.isEmpty ? sessionKeys[config.id] : key
        let secret = resolved.map { APISecret(endpoint: endpoint, provider: config.provider, key: $0) }
        try await commit(next, id: config.id, replacement: secret)
    }

    func remove(_ id: UUID) async throws {
        var next = archive
        next.configurations.removeAll { $0.id == id }
        // Never silently switch the user's next request to a different service.
        if next.activeID == id { next.activeID = nil }
        try await commit(next, id: id, replacement: nil)
    }

    func clearKey(_ id: UUID) async throws {
        var next = archive
        guard let index = configurations.firstIndex(where: { $0.id == id }) else { return }
        next.configurations[index].usesKeychain = false
        try await commit(next, id: id, replacement: nil)
    }

    private func commit(_ next: Archive, id: UUID, replacement: APISecret?) async throws {
        guard !busy else { throw Issue(tr("请等上次修改保存完成。", "Wait for the previous change to finish.")) }
        busy = true
        defer { busy = false }
        let encoded = try JSONEncoder().encode(next)
        let wasSaved = configurations.first { $0.id == id }?.usesKeychain == true
        let saveKey = next.configurations.first { $0.id == id }?.usesKeychain == true
        if wasSaved && !saveKey || saveKey && replacement != nil {
            try await storage.write(saveKey ? replacement : nil, for: id)
        }
        sessionKeys[id] = saveKey ? nil : replacement?.key
        defaults.set(encoded, forKey: Self.key)
        archive = next
    }
}
