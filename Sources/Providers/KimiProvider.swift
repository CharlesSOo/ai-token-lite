import Foundation

/// Kimi Code usage via api.kimi.com. Works with a Kimi Code API key or the
/// Kimi CLI's OAuth access token.
struct KimiProvider: UsageProvider {
    let id = ProviderID.kimi

    /// Kimi quota numbers arrive as strings, ints, or doubles.
    private struct Flexible: Decodable {
        var value: Double?

        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let double = try? c.decode(Double.self) { self.value = double }
            else if let string = try? c.decode(String.self) { self.value = Double(string) }
            else { self.value = nil }
        }
    }

    private struct Detail: Decodable {
        var limit: Flexible?
        var used: Flexible?
        var remaining: Flexible?
        var resetTime: String?

        var usedPercent: Double? {
            guard let limit = self.limit?.value, limit > 0 else { return nil }
            let used = self.used?.value ?? self.remaining?.value.map { limit - $0 }
            guard let used else { return nil }
            return percent(used: used, limit: limit)
        }

        var counts: String? {
            guard let limit = self.limit?.value else { return nil }
            let used = self.used?.value ?? self.remaining?.value.map { limit - $0 } ?? 0
            return "\(Int(used))/\(Int(limit))"
        }
    }

    private struct RateLimit: Decodable {
        struct Window: Decodable {
            var duration: Int?
            var timeUnit: String?
        }

        var window: Window?
        var detail: Detail?
    }

    private struct UsageResponse: Decodable {
        var usage: Detail?
        var limits: [RateLimit]?
    }

    func fetch() async throws -> UsageSnapshot? {
        guard let key = self.resolveToken() else { return nil }

        var request = URLRequest(url: URL(string: "https://api.kimi.com/coding/v1/usages")!)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (body, response) = try await URLSession.lite.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ProviderError.badResponse("no response") }
        if http.statusCode == 401 || http.statusCode == 403 {
            throw ProviderError.badResponse("Credentials rejected — check Kimi API key")
        }
        guard http.statusCode == 200 else { throw ProviderError.http(http.statusCode) }

        let usage = try JSONDecoder().decode(UsageResponse.self, from: body)
        var windows: [UsageWindow] = []
        if let rateLimit = usage.limits?.first, let detail = rateLimit.detail {
            windows.append(UsageWindow(
                label: self.label(rateLimit.window),
                usedPercent: detail.usedPercent,
                detail: detail.resetTime.flatMap(Self.parseISO).map { "resets \(shortReset($0))" }))
        }
        if let weekly = usage.usage {
            windows.append(UsageWindow(label: "Weekly", usedPercent: weekly.usedPercent, detail: weekly.counts))
        }
        guard !windows.isEmpty else { throw ProviderError.badResponse("no usage data in response") }
        return UsageSnapshot(windows: windows, planName: nil, accountLabel: nil, fetchedAt: Date())
    }

    private func resolveToken() -> String? {
        let env = ProcessInfo.processInfo.environment
        if let key = env["KIMI_CODE_API_KEY"] ?? env["KIMI_API_KEY"] { return key }
        if let key = Credentials.kimiAPIKey() { return key }
        // Kimi CLI OAuth token (only when still valid; the CLI refreshes it).
        for dir in [".kimi-code", ".kimi"] {
            let url = Credentials.home.appending(path: "\(dir)/credentials/kimi-code.json")
            guard let data = try? Data(contentsOf: url),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let token = json["access_token"] as? String
            else { continue }
            if let expires = json["expires_at"] as? Double,
               Date(timeIntervalSince1970: expires) <= Date().addingTimeInterval(60) { continue }
            return token
        }
        return nil
    }

    private func label(_ window: RateLimit.Window?) -> String {
        guard let window, let duration = window.duration else { return "Limit" }
        switch window.timeUnit {
        case "TIME_UNIT_MINUTE": return duration == 300 ? "5h" : "\(duration)m"
        case "TIME_UNIT_HOUR": return "\(duration)h"
        case "TIME_UNIT_DAY": return "\(duration)d"
        default: return "Limit"
        }
    }

    private static func parseISO(_ string: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: string) ?? ISO8601DateFormatter().date(from: string)
    }
}
