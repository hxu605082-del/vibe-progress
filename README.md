<div align="center">

# vibe-progress

**A tiny always-on-top progress bar for Claude Code / Cursor.**

See what your agent is doing at a glance — without switching windows.

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-Windows%2010%2F11-lightgrey.svg)](#requirements)
[![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE.svg)](#requirements)
[![Release](https://img.shields.io/github/v/release/hxu605082-del/vibe-progress)](https://github.com/hxu605082-del/vibe-progress/releases)
[![CI](https://github.com/hxu605082-del/vibe-progress/actions/workflows/ci.yml/badge.svg)](https://github.com/hxu605082-del/vibe-progress/actions/workflows/ci.yml)

<img src="assets/demo.gif" width="300" alt="vibe-progress demo">

</div>

---

## Why

When Claude Code or Cursor runs a long task, you tab away. Then you're stuck with two bad options: keep switching back to the terminal, or wait blindly until it's done.

**vibe-progress** is a small dark card that sits on your desktop and answers three questions at a glance:

| | |
|---|---|
| **Is it done?** | turns green + flashes the taskbar |
| **How far along?** | big percentage + progress bar |
| **Is it stuck?** | step name + "last updated N minutes ago" |

No account. No cloud. No app to open. One PowerShell file, one JSON file, three Claude Code hooks.

## Features

- **Zero-config with Claude Code** — three hooks write the progress for you (`SessionStart` / `PostToolUse` / `Stop`)
- **Honest progress** — when the agent doesn't know the total, `percent` is `null` and the card says "进行中" instead of inventing a number
- **Mini mode** — drag it to any screen edge and it collapses into a 332×94 bar; drag away or double-click to expand
- **Stays out of your way** — frameless, always-on-top, adjustable opacity, resizable, remembers position
- **Two ways to get your attention on completion** — taskbar flash and a 6-second toast in the corner (click it to jump back)
- **Never shows a blank card** — half-written JSON is ignored, the last good frame is kept, and a cached frame covers cold starts
- **Taskbar flash on completion** — because you've already tabbed away
- **`-Validate`** — check any frame before wiring up a producer; exits non-zero with the exact problem
- **Multi-task dashboard** — when a JSON has a `tasks` array, it shows every task with its own bar
- **Click-to-edit** — right-click → 编辑任务 to fix the title or tick off steps (writes back atomically, preserves unknown fields)

## Requirements

- Windows 10 / 11
- PowerShell 5.1 (preinstalled) — no separate runtime
- [Claude Code](https://claude.com/claude-code) or any agent that can write a JSON file (optional, for auto-tracking)

> macOS / Linux: not supported. The renderer is WPF, which is Windows-only.

## Install

```powershell
git clone https://github.com/hxu605082-del/vibe-progress.git
cd vibe-progress

# 1. install the Claude Code hooks (merges into ~/.claude/settings.json, keeps your existing hooks)
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1

# 2. that's it — start a Claude Code session and the card appears
```

`install.ps1` writes hooks that call `src/hook-writer.ps1`. It backs up your settings first and is safe to run twice.

Want to try it without Claude Code?

```powershell
powershell -File .\src\widget.ps1 -Data .\examples\v1-simple.progress.json
```

Then edit that JSON — the card updates within 1.5 seconds.

## Usage

### Automatic (Claude Code)

| Hook | What it writes |
|---|---|
| `SessionStart` | task title = current folder, `running`, launches the widget |
| `PostToolUse` | `step` = tool name (`Bash`, `Edit`, `Grep`…), `detail` = file path or command |
| `Stop` | `status: done`, `percent: 100` → green + taskbar flash |

Prefer to remove it?

```powershell
powershell -File .\install.ps1 -Uninstall
```

### Manual

Any process can drive the card — just write the JSON atomically:

```powershell
$frame = '{"v":1,"title":"build","status":"running","step":"tests","detail":"12/20","percent":null}'
[IO.File]::WriteAllText("$env:USERPROFILE\.vibe-progress\progress.json.tmp", $frame)
Move-Item -Force "$env:USERPROFILE\.vibe-progress\progress.json.tmp" "$env:USERPROFILE\.vibe-progress\progress.json"
```

### Validate a frame

Before wiring up your own producer, check a frame (no window is opened):

```powershell
powershell -File .\src\widget.ps1 -Validate .\progress.json
# OK  mode=v1  title=build  status=running  percent=null
```

Invalid frames exit non-zero and list the problems (missing title, `percent` out of range, bad `status`, malformed `updatedAt`).

## Protocol

The full contract lives in [docs/protocol.md](docs/protocol.md). The short version:

```json
{
  "v": 1,
  "id": "session-20261214",
  "title": "重构登录模块",
  "status": "running",
  "step": "抽离校验逻辑",
  "detail": "auth/validators.py",
  "percent": 38,
  "updatedAt": "2026-12-14T10:02:00Z"
}
```

- `percent` may be `null` — **do not fabricate a number** when the agent can't know the total
- `updatedAt` is ISO-8601 UTC; older than 5 minutes while `running` shows "已中断？N 分钟未更新"
- Legacy profiles (`stages[]`, `tasks[]`) are still supported and auto-detected

## Screenshots

| Running (unknown total) | Done | Mini mode |
|---|---|---|
| ![running](assets/shot-unknown.png) | ![done](assets/shot-done.png) | ![mini](assets/shot-mini.png) |

| Stages mode (legacy) | Multi-task dashboard | Completion toast |
|---|---|---|
| ![stages](assets/shot-stages.png) | ![multi](assets/shot-multi.png) | ![toast](assets/shot-toast.png) |

## How it works

```
Claude Code hooks ──stdin JSON──▶ hook-writer.ps1 ──atomic replace──▶ progress.json
                                                                          │
                                                              poll 1.5s   ▼
                                                          widget.ps1 (WPF)
                                                                          │
                                                     ┌────────────────────┴────────────────────┐
                                                     │  full card  ·  mini bar  ·  edit panel  │
                                                     └─────────────────────────────────────────┘
```

- The widget **only reads** the progress file; the hooks (or you) are the single writer
- Writes never happen in place: temp file + `File.Replace`, guarded by a shared write mutex
- The widget **never rewrites** the file except from the edit panel, which re-reads first and preserves unknown fields
- Single instance via `Local\VibeProgressWidget`; launching a second time brings the existing window to the front

## Limitations

- **Windows only.** WPF, no cross-platform plan.
- **No backdrop blur.** WPF's layered windows can do overall transparency, not real frosted glass.
- **The runtime is PowerShell + WPF.** Startup is ~1–2 s; it is not a native app.
- **One progress file per window.** Multi-task means multiple `tasks` in one file, not multiple windows.
- **Hook latency.** Each hook spawns a PowerShell process (~200 ms); hooks are fire-and-forget and failures never block Claude Code.

## Troubleshooting

See [docs/troubleshooting.md](docs/troubleshooting.md). The common ones:

| Symptom | Fix |
|---|---|
| Card doesn't appear | `Get-Content "$env:USERPROFILE\.vibe-progress\widget.pid"`, kill that PID, run again |
| "已有实例在运行" but nothing on screen | Launch it again — the second run brings the window to the front |
| Card shows "等待数据" | The JSON file doesn't exist yet or is invalid; the first hook writes it |
| Nothing happens on Stop | Check the Claude Code hook log / run `hook-writer.ps1` manually |
| Window is off-screen | It clamps on startup; if it somehow escaped, delete `widget_state.json` next to the data file |

## FAQ

**Why not just a terminal bell / desktop notification?**
Agent CLIs already print when they finish — in a terminal you're not looking at. The card lives outside the terminal, shows *how far* (not just "done"), and survives the tab switch. The toast/flash are only the last step; the resting state is the progress.

**Why not a Claude Code plugin only?**
Hooks are the integration, not the product. Any tool that can write a JSON file can drive it — the protocol is documented and validated with `-Validate`.

**Does it work with Cursor / Cline / Aider?**
The widget side is agent-agnostic. The bundled installer only wires Claude Code hooks; for other agents, write the JSON from their hook/status mechanism (or a wrapper script) using `docs/protocol.md`.

**Why Windows-only?**
WPF. A cross-platform version would be a different renderer (Electron/Tauri) and defeats the zero-dependency goal. If someone wants to port the protocol side, the file contract is stable.

**Does it send anything over the network?**
No. One JSON file read every 1.5 seconds; no telemetry, no account.

**Is `percent: null` really better than an estimate?**
The agent usually doesn't know the total. A made-up 37% trains you to distrust the number; "in progress" plus the current step is honest. If you *do* know the total, send a number.

**The card disappeared — did it crash?**
It's single-instance and remembers its position. Launch it again: the second launch brings the existing window (or mini bar) back to the front. See [troubleshooting](docs/troubleshooting.md).

## Roadmap

- [x] Toast notification on completion (in addition to taskbar flash)
- [x] `-Validate` frame checker
- [x] Per-write mutex between hook writer and in-window editor
- [x] Cold-start frame cache
- [x] Stale / abandoned detection
- [ ] Configurable theme (light mode)
- [ ] `vibe-progress` as a Claude Code plugin marketplace entry
- [ ] Cursor / Cline hook recipes (currently protocol-only)

## Credits

The interaction model, protocol and failure handling were argued over ten rounds by GLM-5.4 and Kimi-K3 before being implemented; the full transcript (in Chinese) is in the companion project under `docs/`.

## License

[MIT](LICENSE)
