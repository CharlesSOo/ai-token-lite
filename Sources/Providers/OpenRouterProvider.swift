import Foundation

/// OpenRouter credit balance (and key quota when one is configured).
struct OpenRouterProvider: UsageProvider {
    let id = ProviderID.openrouter

    private struct CreditsEnvelope: Decodable {
        struct Data: Decodable {
            var totalCredits: Double
            var totalUsage: Double

            enum CodingKeys: String, CodingKey {
                case totalCredits = "total_credits", totalUsage = "total_usage"
            }
        }

        var data: Data
    }

    private struct KeyEnvelope: Decodable {
        struct Data: Decodable {
            var limit: Double?
            var limitRemaining: Double?
            var limitReset: String?

            enum CodingKeys: String, CodingKey {
                case limit, limitRemaining = "limit_remaining", limitReset = "limit_reset"
            }
        }

        var data: Data
    }

    func fetch() async throws -> UsageSnapshot? {
        guard let key = Credentials.openrouterAPIKey() else { return nil }

        let credits = try await self.get(CreditsEnvelope.self, path: "credits", key: key).data
        let balance = max(0, credits.totalCredits - credits.totalUsage)

        var windows: [UsageWindow] = []
        // Key quota is best-effort enrichment; ignore failures.
        if let keyData = try? await self.get(KeyEnvelope.self, path: "key", key: key).data,
           let limit = keyData.limit, limit > 0 {
            let remaining = min(max(keyData.limitRemaining ?? limit, 0), limit)
            windows.append(UsageWindow(
                label: keyData.limitReset?.capitalized ?? "Key",
                usedPercent: percent(used: limit - remaining, limit: limit),
                detail: String(format: "$%.2f left", remaining)))
        }
        windows.append(UsageWindow(
            label: "Credits",
            usedPercent: percent(used: credits.totalUsage, limit: credits.totalCredits),
            detail: String(format: "$%.2f left", balance)))
        return UsageSnapshot(windows: windows, planName: nil, accountLabel: nil, fetchedAt: Date())
    }

    private func get<T: Decodable>(_ type: T.Type, path: String, key: String) async throws -> T {
        var request = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/\(path)")!)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("TokenStatusBar", forHTTPHeaderField: "X-Title")

        let (body, response) = try await URLSession.lite.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ProviderError.badResponse("no response") }
        if http.statusCode == 401 || http.statusCode == 403 {
            throw ProviderError.badResponse("API key rejected")
        }
        guard http.statusCode == 200 else { throw ProviderError.http(http.statusCode) }
        return try JSONDecoder().decode(T.self, from: body)
    }
}
