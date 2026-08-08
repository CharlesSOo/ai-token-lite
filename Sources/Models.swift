import Foundation

/// One quota window (e.g. "5h", "Weekly", "Credits").
struct UsageWindow: Sendable {
    var label: String
    /// 0...100, nil when the provider only reports raw numbers.
    var usedPercent: Double?
    /// Free-form detail, e.g. "$12.40 left" or "resets 14:00".
    var detail: String?
}

struct UsageSnapshot: Sendable {
    var windows: [UsageWindow]
    var planName: String?
    var accountLabel: String?
    var fetchedAt: Date

    var primaryPercent: Double? { self.windows.first?.usedPercent }
}

enum ProviderID: String, CaseIterable, Identifiable, Sendable {
    case codex, claude, zai, kimi, openrouter

    var id: String { self.rawValue }

    var displayName: String {
        switch self {
        case .codex: "Codex"
        case .claude: "Claude"
        case .zai: "Z.ai"
        case .kimi: "Kimi"
        case .openrouter: "OpenRouter"
        }
    }
}

protocol UsageProvider: Sendable {
    var id: ProviderID { get }
    /// Returns nil when the provider has no credentials configured (not an error).
    func fetch() async throws -> UsageSnapshot?
}

enum ProviderError: LocalizedError {
    case http(Int)
    case badResponse(String)

    var errorDescription: String? {
        switch self {
        case let .http(code): "HTTP \(code)"
        case let .badResponse(why): why
        }
    }
}

extension URLSession {
    /// Shared ephemeral session: no cache, no cookies, small memory footprint.
    static let lite: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.urlCache = nil
        config.httpCookieStorage = nil
        return URLSession(configuration: config)
    }()
}

func percent(used: Double, limit: Double) -> Double? {
    guard limit > 0 else { return nil }
    return min(100, max(0, used / limit * 100))
}

func shortReset(_ date: Date) -> String {
    let interval = date.timeIntervalSinceNow
    guard interval > 0 else { return "now" }
    let hours = Int(interval) / 3600
    let minutes = (Int(interval) % 3600) / 60
    if hours >= 48 { return "\(hours / 24)d" }
    if hours > 0 { return "\(hours)h \(minutes)m" }
    return "\(minutes)m"
}
