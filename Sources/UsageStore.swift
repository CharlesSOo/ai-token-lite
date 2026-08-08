import Foundation
import Observation

enum ProviderState: Sendable {
    case idle
    case loading
    case ready(UsageSnapshot)
    case unconfigured
    case failed(String)
}

@MainActor
@Observable
final class UsageStore {
    private(set) var states: [ProviderID: ProviderState] = [:]
    private(set) var lastRefresh: Date?

    private let providers: [any UsageProvider]
    private var refreshTask: Task<Void, Never>?

    static let refreshInterval: Duration = .seconds(300)

    init(providers: [any UsageProvider]) {
        self.providers = providers
        for provider in providers {
            self.states[provider.id] = .idle
        }
    }

    func startRefreshLoop() {
        guard self.refreshTask == nil else { return }
        self.refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshAll()
                try? await Task.sleep(for: Self.refreshInterval)
            }
        }
    }

    func refreshAll() async {
        for provider in self.providers where !self.isReady(provider.id) {
            self.states[provider.id] = .loading
        }
        await withTaskGroup(of: (ProviderID, ProviderState).self) { group in
            for provider in self.providers {
                group.addTask {
                    do {
                        if let snapshot = try await provider.fetch() {
                            return (provider.id, .ready(snapshot))
                        }
                        return (provider.id, .unconfigured)
                    } catch {
                        return (provider.id, .failed(error.localizedDescription))
                    }
                }
            }
            for await (id, state) in group {
                self.states[id] = state
            }
        }
        self.lastRefresh = Date()
    }

    private func isReady(_ id: ProviderID) -> Bool {
        if case .ready = self.states[id] { return true }
        return false
    }

    /// Highest primary usage across configured providers, for the menu bar label.
    var headlinePercent: Double? {
        let values = ProviderID.allCases.compactMap { id -> Double? in
            if case let .ready(snapshot) = self.states[id] { return snapshot.primaryPercent }
            return nil
        }
        return values.max()
    }
}
