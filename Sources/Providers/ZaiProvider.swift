import Foundation

/// Z.ai GLM Coding Plan quota via the monitor API. API-key based.
struct ZaiProvider: UsageProvider {
    let id = ProviderID.zai

    private struct Envelope: Decodable {
        struct Payload: Decodable {
            var limits: [Limit]?
            var planName: String?
            var plan: String?
            var level: String?
        }

        var success: Bool?
        var msg: String?
        var data: Payload?
    }

    private struct Limit: Decodable {
        var type: String
        var unit: Int?
        var number: Int?
        /// NOTE: the API's `usage` field is the LIMIT, not the used amount.
        var usage: Int?
        var currentValue: Int?
        var remaining: Int?
        var percentage: Int?
        var nextResetTime: Double? // epoch milliseconds

        var windowMinutes: Int {
            let count = self.number ?? 0
            switch self.unit {
            case 1: return count * 24 * 60 // days
            case 3: return count * 60 // hours
            case 5: return count // minutes
            case 6: return count * 7 * 24 * 60 // weeks
            default: return 0
            }
        }

        var usedPercent: Double? {
            if let limit = self.usage, limit > 0 {
                let fromRemaining = self.remaining.map { limit - $0 } ?? 0
                let used = max(fromRemaining, self.currentValue ?? 0)
                return percent(used: Double(min(max(used, 0), limit)), limit: Double(limit))
            }
            return self.percentage.map { Double(min(max($0, 0), 100)) }
        }
    }

    func fetch() async throws -> UsageSnapshot? {
        guard let token = Credentials.zaiToken() else { return nil }

        var request = URLRequest(url: URL(string: "https://api.z.ai/api/monitor/usage/quota/limit")!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "accept")

        let (body, response) = try await URLSession.lite.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ProviderError.badResponse("no response") }
        if http.statusCode == 401 || http.statusCode == 403 {
            throw ProviderError.badResponse("API key rejected")
        }
        guard http.statusCode == 200 else { throw ProviderError.http(http.statusCode) }

        let envelope = try JSONDecoder().decode(Envelope.self, from: body)
        guard envelope.success == true, let payload = envelope.data else {
            if envelope.msg?.contains("coding plan") == true {
                throw ProviderError.badResponse("No active GLM coding plan on this account")
            }
            throw ProviderError.badResponse(envelope.msg ?? "empty response (region mismatch?)")
        }

        let quotas = (payload.limits ?? [])
            .filter { $0.type == "TOKENS_LIMIT" || $0.type == "CREDIT_LIMIT" }
            .sorted { $0.windowMinutes < $1.windowMinutes }
        guard !quotas.isEmpty else { throw ProviderError.badResponse("no quota entries") }

        var windows: [UsageWindow] = []
        for (index, quota) in quotas.enumerated() {
            let label = index == 0 && quotas.count > 1 ? "5h" : self.label(minutes: quota.windowMinutes)
            var detail: String?
            if let reset = quota.nextResetTime {
                detail = "resets \(shortReset(Date(timeIntervalSince1970: reset / 1000)))"
            }
            windows.append(UsageWindow(label: label, usedPercent: quota.usedPercent, detail: detail))
        }
        let plan = payload.planName ?? payload.plan ?? payload.level
        return UsageSnapshot(windows: windows, planName: plan?.capitalized, accountLabel: nil, fetchedAt: Date())
    }

    private func label(minutes: Int) -> String {
        switch minutes {
        case 300: "5h"
        case 10080: "Weekly"
        case 0: "Quota"
        default: minutes % 1440 == 0 ? "\(minutes / 1440)d" : "\(minutes / 60)h"
        }
    }
}
