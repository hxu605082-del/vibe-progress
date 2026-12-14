# Security

## Scope

`vibe-progress` is a local desktop tool. It:

- reads **one** JSON file and renders it
- writes that JSON only when you use the in-window editor
- writes hook configuration into `~/.claude/settings.json` **only** when you run `install.ps1`
- makes **no network requests**

It is not a sandbox and not intended to run untrusted input. Treat `progress.json` as data: it is parsed with `ConvertFrom-Json` and its strings are rendered as text (WPF `TextBlock`), never evaluated.

## What it touches

| Path | When |
|---|---|
| `<data>\progress.json` | read every 1.5 s |
| `<data>\widget_state.json`, `widget.pid`, `progress.json.last.json` | widget runtime state |
| `<data>\hook_error.log` | only when the hook writer fails |
| `~/.claude/settings.json` | `install.ps1` (backed up first, existing hooks preserved) |

`-Uninstall` removes only entries containing the `desktop-progress` marker.

## Hook execution

Claude Code runs the installed hooks with `powershell -NoProfile -ExecutionPolicy Bypass -File src\hook-writer.ps1 …`. The script:

- reads the event JSON from stdin
- writes a small frame atomically
- **always exits 0** so a broken progress file never blocks Claude Code

If you do not want hooks, skip `install.ps1` and drive the widget from your own script — see `docs/protocol.md`.

## Reporting a vulnerability

Open a private security advisory on the repository (Security tab → Report a vulnerability) rather than a public issue.
