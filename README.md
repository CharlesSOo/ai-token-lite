# Token Status Bar

A tiny macOS menu bar app that shows how much of your AI coding quota you've burned — and nothing else.

Supported providers:

| Provider | What it shows | Credentials |
|---|---|---|
| **Codex** | 5h + weekly rate limits, plan | `~/.codex/auth.json` (auto-refreshes the OAuth token like the CLI does) |
| **Claude** | 5h + weekly + model limits, plan | Claude Code credentials (`~/.claude/.credentials.json` or the `Claude Code-credentials` keychain item) |
| **Z.ai** | GLM coding plan 5h + weekly quota | `Z_AI_API_KEY`, own config, or CodexBar config |
| **Kimi** | 5h rate limit + weekly requests | `KIMI_CODE_API_KEY` / `KIMI_API_KEY`, own config, CodexBar config, or the Kimi CLI OAuth token |
| **OpenRouter** | Key quota + credit balance | `OPENROUTER_API_KEY` or own config |

## Design goals

- **Efficient.** One small native process (~a few MB binary, idle CPU ≈ 0%). No Electron, no helpers, no updater daemons, no widgets. One HTTP request per provider every 5 minutes over an ephemeral `URLSession` with caching disabled.
- **Zero setup.** It reuses the credentials your CLIs already have on disk. Providers without credentials just show "No credentials found".
- **Small.** ~900 lines of Swift, no dependencies.

## Build & run

```bash
./Scripts/package_and_run.sh
```

That builds a release binary, wraps it into `Token Status Bar.app` (menu-bar-only, no Dock icon), and launches it.

## Optional config

`~/.config/ai-token-lite/config.json`:

```json
{
  "zaiToken": "…",
  "kimiAPIKey": "…",
  "openrouterAPIKey": "…"
}
```

Environment variables (`Z_AI_API_KEY`, `KIMI_CODE_API_KEY`, `OPENROUTER_API_KEY`) take precedence over config files.

## Credits

Provider probe logic (endpoints, auth sources, response shapes) is derived from [CodexBar](https://github.com/steipete/CodexBar) by Peter Steinberger — the full-featured menu bar app this is a stripped-down, resource-frugal take on. If you want ~60 providers, cost tracking, widgets, and much more, use CodexBar.
