import Foundation

/// Claude usage via the Claude Code OAuth credential (credentials file or the
/// "Claude Code-credentials" keychain item). The claude CLI owns token
/// refresh; when the token is expired we say so instead of refreshing.
struct ClaudeProvider: UsageProvider {
    let id = ProviderID.claude

    private struct CredentialFile: Decodable {
        struct OAuth: Decodable {
            var accessToken: String
            var expiresAt: Double? // milliseconds
            var subscriptionType: String?
        }

        var claudeAiOauth: OAuth?
    }

    private struct UsageResponse: Decodable {
        struct Window: Decodable {
            var utilization: Double?
            var resetsAt: String?

            enum CodingKeys: String, CodingKey {
                case utilization, resetsAt = "resets_at"
            }
        }

        var fiveHour: Window?
        var sevenDay: Window?
        var sevenDayOpus: Window?
        var sevenDaySonnet: Window?

        enum CodingKeys: String, CodingKey {
            case fiveHour = "five_hour"
            case sevenDay = "seven_day"
            case sevenDayOpus = "seven_day_opus"
            case sevenDaySonnet = "seven_day_sonnet"
        }
    }

    func fetch() async throws -> UsageSnapshot? {
        guard let oauth = self.loadOAuth() else { return nil }
        if let expiresAt = oauth.expiresAt, Date(timeIntervalSince1970: expiresAt / 1000) <= Date() {
            throw ProviderError.badResponse("Token expired — run claude to refresh")
        }

        var request = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
        request.setValue("Bearer \(oauth.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        request.setValue("claude-code/2.1.0", forHTTPHeaderField: "User-Agent")

        let (body, response) = try await URLSession.lite.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ProviderError.badResponse("no response") }
        if http.statusCode == 401 || http.statusCode == 403 {
            throw ProviderError.badResponse("Token rejected — run claude to refresh")
        }
        guard http.statusCode == 200 else { throw ProviderError.http(http.statusCode) }

        let usage = try JSONDecoder().decode(UsageResponse.self, from: body)
        var windows: [UsageWindow] = []
        if let window = usage.fiveHour, let row = self.window(label: "5h", window) { windows.append(row) }
        if let window = usage.sevenDay, let row = self.window(label: "Weekly", window) { windows.append(row) }
        if let window = usage.sevenDaySonnet ?? usage.sevenDayOpus,
           let row = self.window(label: "Model", window) { windows.append(row) }
        guard !windows.isEmpty else { throw ProviderError.badResponse("no usage windows in response") }
        return UsageSnapshot(
            windows: windows,
            planName: oauth.subscriptionType?.capitalized,
            accountLabel: nil,
            fetchedAt: Date())
    }

    private func window(label: String, _ window: UsageResponse.Window) -> UsageWindow? {
        guard let utilization = window.utilization else { return nil }
        var detail: String?
        if let iso = window.resetsAt, let date = Self.parseISO(iso) {
            detail = "resets \(shortReset(date))"
        }
        return UsageWindow(label: label, usedPercent: utilization, detail: detail)
    }

    private func loadOAuth() -> CredentialFile.OAuth? {
        let configDir = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] ?? "~/.claude"
        let fileURL = URL(filePath: (configDir as NSString).expandingTildeInPath)
            .appending(path: ".credentials.json")
        let json: String? = (try? String(contentsOf: fileURL, encoding: .utf8))
            ?? Credentials.keychainString(service: "Claude Code-credentials")
        guard let json,
              let data = json.data(using: .utf8),
              let file = try? JSONDecoder().decode(CredentialFile.self, from: data)
        else { return nil }
        return file.claudeAiOauth
    }

    private static func parseISO(_ string: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: string) { return date }
        return ISO8601DateFormatter().date(from: string)
    }
}
