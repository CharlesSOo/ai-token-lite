import SwiftUI

@main
struct TokenStatusBarApp: App {
    @State private var store = UsageStore(providers: [
        CodexProvider(),
        ClaudeProvider(),
        ZaiProvider(),
        KimiProvider(),
        OpenRouterProvider(),
    ])

    var body: some Scene {
        MenuBarExtra {
            MenuContent(store: self.store)
        } label: {
            MenuBarLabel(store: self.store)
        }
        .menuBarExtraStyle(.window)
    }
}

struct MenuBarLabel: View {
    let store: UsageStore

    var body: some View {
        if let percent = self.store.headlinePercent {
            Text("\(Int(percent.rounded()))%")
                .monospacedDigit()
        } else {
            Image(systemName: "gauge.medium")
        }
        // Kick the refresh loop off from the always-rendered label view.
        Color.clear.frame(width: 0, height: 0)
            .onAppear { self.store.startRefreshLoop() }
    }
}
