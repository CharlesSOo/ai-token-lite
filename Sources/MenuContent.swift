import SwiftUI

struct MenuContent: View {
    @Bindable var store: UsageStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(ProviderID.allCases) { id in
                ProviderRow(id: id, state: self.store.states[id] ?? .idle)
            }
            Divider()
            HStack {
                if let last = self.store.lastRefresh {
                    Text("Updated \(last.formatted(date: .omitted, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Refresh") {
                    Task { await self.store.refreshAll() }
                }
                .controlSize(.small)
                Button("Quit") {
                    NSApp.terminate(nil)
                }
                .controlSize(.small)
            }
        }
        .padding(12)
        .frame(width: 300)
    }
}

private struct ProviderRow: View {
    let id: ProviderID
    let state: ProviderState

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(self.id.displayName)
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                self.trailing
            }
            switch self.state {
            case let .ready(snapshot):
                ForEach(Array(snapshot.windows.enumerated()), id: \.offset) { _, window in
                    WindowRow(window: window)
                }
                if let account = snapshot.accountLabel {
                    Text(account)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            case let .failed(message):
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            case .unconfigured:
                Text("No credentials found")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            case .idle, .loading:
                EmptyView()
            }
        }
    }

    @ViewBuilder
    private var trailing: some View {
        switch self.state {
        case .loading, .idle:
            ProgressView()
                .controlSize(.mini)
        case let .ready(snapshot):
            if let plan = snapshot.planName {
                Text(plan)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        case .unconfigured:
            Image(systemName: "minus.circle")
                .font(.caption)
                .foregroundStyle(.tertiary)
        case .failed:
            Image(systemName: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }
}

private struct WindowRow: View {
    let window: UsageWindow

    var body: some View {
        HStack(spacing: 6) {
            Text(self.window.label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 58, alignment: .leading)
            if let percent = self.window.usedPercent {
                ProgressView(value: percent, total: 100)
                    .tint(percent > 90 ? .red : percent > 70 ? .orange : .accentColor)
                Text("\(Int(percent.rounded()))%")
                    .font(.caption)
                    .monospacedDigit()
                    .frame(width: 34, alignment: .trailing)
            }
            if let detail = self.window.detail {
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
    }
}
