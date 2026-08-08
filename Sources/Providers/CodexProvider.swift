import Foundation

/// Codex (ChatGPT) usage via ~/.codex/auth.json. On 401 the OAuth token is
/// refreshed and written back (refresh tokens rotate, so the CLI must see the
/// new one too — same behavior as the codex CLI itself).
struct CodexProvider: UsageProvider {
    let id = ProviderID.codex

    private static let refreshURL = URL(string: "https://auth.openai.com/oauth/token")!
    private static let clientID = "app_EMoamEEZ73f0CkXaXp7hrann"

    private struct AuthFile: Decodable {
        struct Tokens: Decodable {
            var accessToken: String?
            var accountId: String?

            enum CodingKeys: String, CodingKey {
                case accessToken = "access_token", camelAccess = "accessToken"
                case accountId = "account_id", camelAccount = "accountId"
            }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                self.accessToken = try c.decodeIfPresent(String.self, forKey: .accessToken)
                    ?? c.decodeIfPresent(String.self, forKey: .camelAccess)
                self.accountId = try c.decodeIfPresent(String.self, forKey: .accountId)
                    ?? c.decodeIfPresent(String.self, forKey: .camelAccount)
            }
        }

        var tokens: Tokens?
        var apiKey: String?

        enum CodingKeys: String, CodingKey {
            case tokens
            case apiKey = "OPENAI_API_KEY"
        }
    }

    private struct UsageResponse: Decodable {
        struct Window: Decodable {
            var usedPercent: Double
            var resetAt: Double?

            enum CodingKeys: String, CodingKey {
                case usedPercent = "used_percent", resetAt = "reset_at"
            }
        }

        struct RateLimit: Decodable {
            var primaryWindow: Window?
            var secondaryWindow: Window?

            enum CodingKeys: String, CodingKey {
                case primaryWindow = "primary_window", secondaryWindow = "secondary_window"
            }
        }

        var planType: String?
        var rateLimit: RateLimit?

        enum CodingKeys: String, CodingKey {
            case planType = "plan_type", rateLimit = "rate_limit"
        }
    }

    func fetch() async throws -> UsageSnapshot? {
        let authURL = Credentials.home.appending(path: ".codex/auth.json")
        guard let data = try? Data(contentsOf: authURL),
              let auth = try? JSONDecoder().decode(AuthFile.self, from: data),
              let token = auth.tokens?.accessToken ?? auth.apiKey
        else { return nil }

        var (body, status) = try await self.usageRequest(token: token, accountId: auth.tokens?.accountId)
        if status == 401 || status == 403 {
            guard let fresh = try await self.refreshToken(authURL: authURL) else {
                throw ProviderError.badResponse("Token expired — run codex to refresh")
            }
            (body, status) = try await self.usageRequest(token: fresh, accountId: auth.tokens?.accountId)
        }
        guard status == 200 else { throw ProviderError.http(status) }

        let usage = try JSONDecoder().decode(UsageResponse.self, from: body)
        var windows: [UsageWindow] = []
        if let primary = usage.rateLimit?.primaryWindow {
            windows.append(self.window(label: "5h", primary))
        }
        if let secondary = usage.rateLimit?.secondaryWindow {
            windows.append(self.window(label: "Weekly", secondary))
        }
        guard !windows.isEmpty else { throw ProviderError.badResponse("no usage windows in response") }
        return UsageSnapshot(windows: windows, planName: usage.planType?.capitalized, accountLabel: nil, fetchedAt: Date())
    }

    private func usageRequest(token: String, accountId: String?) async throws -> (Data, Int) {
        var request = URLRequest(url: URL(string: "https://chatgpt.com/backend-api/wham/usage")!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("TokenStatusBar", forHTTPHeaderField: "User-Agent")
        if let accountId {
            request.setValue(accountId, forHTTPHeaderField: "ChatGPT-Account-Id")
        }
        let (body, response) = try await URLSession.lite.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ProviderError.badResponse("no response") }
        return (body, http.statusCode)
    }

    /// Refreshes the OAuth token and rewrites auth.json in place, preserving
    /// every field we don't own. Returns the new access token.
    private func refreshToken(authURL: URL) async throws -> String? {
        guard let data = try? Data(contentsOf: authURL),
              var root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              var tokens = root["tokens"] as? [String: Any],
              let refreshToken = (tokens["refresh_token"] ?? tokens["refreshToken"]) as? String
        else { return nil }

        var request = URLRequest(url: Self.refreshURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "client_id": Self.clientID,
            "grant_type": "refresh_token",
            "refresh_token": refreshToken,
            "scope": "openid profile email",
        ])

        let (body, response) = try await URLSession.lite.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let accessToken = json["access_token"] as? String
        else { return nil }

        tokens["access_token"] = accessToken
        if let newRefresh = json["refresh_token"] as? String { tokens["refresh_token"] = newRefresh }
        if let idToken = json["id_token"] as? String { tokens["id_token"] = idToken }
        root["tokens"] = tokens
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        root["last_refresh"] = formatter.string(from: Date())
        let output = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try output.write(to: authURL, options: .atomic)
        return accessToken
    }

    private func window(label: String, _ window: UsageResponse.Window) -> UsageWindow {
        var detail: String?
        if let reset = window.resetAt {
            detail = "resets \(shortReset(Date(timeIntervalSince1970: reset)))"
        }
        return UsageWindow(label: label, usedPercent: window.usedPercent, detail: detail)
    }
}
