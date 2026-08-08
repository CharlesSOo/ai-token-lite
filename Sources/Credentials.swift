import Foundation
import Security

/// Zero-setup credential discovery: reuses credentials that the provider CLIs
/// (codex, claude, kimi) and CodexBar already store on disk, plus env vars and
/// an optional own config at ~/.config/ai-token-lite/config.json.
enum Credentials {
    static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    // MARK: Own config

    struct LiteConfig: Decodable {
        var zaiToken: String?
        var kimiAPIKey: String?
        var openrouterAPIKey: String?
    }

    static func liteConfig() -> LiteConfig? {
        let url = home.appending(path: ".config/ai-token-lite/config.json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(LiteConfig.self, from: data)
    }

    // MARK: CodexBar config fallback (~/.config/codexbar/config.json)

    private struct CodexBarConfig: Decodable {
        struct Provider: Decodable {
            var id: String
            var apiKey: String?
            var tokenAccounts: TokenAccounts?
        }

        struct TokenAccounts: Decodable {
            struct Account: Decodable {
                var token: String
            }

            var accounts: [Account]
            var activeIndex: Int?
        }

        var providers: [Provider]
    }

    private static func codexBarProvider(_ id: String) -> (apiKey: String?, token: String?) {
        let url = home.appending(path: ".config/codexbar/config.json")
        guard let data = try? Data(contentsOf: url),
              let config = try? JSONDecoder().decode(CodexBarConfig.self, from: data),
              let provider = config.providers.first(where: { $0.id == id })
        else { return (nil, nil) }
        let accounts = provider.tokenAccounts
        let index = accounts?.activeIndex ?? 0
        let token = accounts.flatMap { $0.accounts.indices.contains(index) ? $0.accounts[index].token : $0.accounts.first?.token }
        return (provider.apiKey, token)
    }

    // MARK: Per-provider resolution

    static func zaiToken() -> String? {
        ProcessInfo.processInfo.environment["ZAI_API_KEY"]
            ?? liteConfig()?.zaiToken
            ?? codexBarProvider("zai").token
    }

    static func kimiAPIKey() -> String? {
        ProcessInfo.processInfo.environment["KIMI_API_KEY"]
            ?? liteConfig()?.kimiAPIKey
            ?? codexBarProvider("kimi").apiKey
    }

    static func openrouterAPIKey() -> String? {
        ProcessInfo.processInfo.environment["OPENROUTER_API_KEY"]
            ?? liteConfig()?.openrouterAPIKey
            ?? codexBarProvider("openrouter").apiKey
    }

    // MARK: Keychain (Claude Code stores OAuth creds as a generic password)

    static func keychainString(service: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
