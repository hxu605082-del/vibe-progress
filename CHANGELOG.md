# Changelog

## [0.3.0] — 2026-12-14

### Added
- **Completion toast** — a 6-second card in the bottom-right corner next to the taskbar flash; click it to bring the main card forward. Shown once per transition into `done` or `failed`
- **`-Validate <file>`** — validate a frame without opening a window; prints `OK mode=… title=… status=… percent=…` or exits non-zero with the exact problems
- **BOM guard** — `tests/smoke.ps1` now fails if any `.ps1` loses its UTF-8 BOM, and checks `-Validate` on a good and a bad frame

### Fixed
- The desktop copy of the widget stopped launching after an edit that stripped the BOM: PowerShell 5.1 read the file as ANSI, a Chinese comment broke the parse, and the hidden console swallowed the error. All scripts are BOM-checked now
- `failed` now flashes the taskbar and shows a toast once, matching `done`

## [0.2.0] — 2026-12-14

### Added
- **v1 protocol with nullable `percent`** — when the total is unknown the card shows "进行中" rather than a made-up number
- **Claude Code hooks** (`install-hooks.ps1` + `hook-writer.ps1`): `SessionStart` / `PostToolUse` / `Stop` write progress automatically
- **Taskbar flash** on completion when the window is not active (3 flashes, `FLASHW_TIMERNOFG`)
- **Second-instance activation** — launching again brings the existing window to the front (handles the "it's docked / off-screen" case)
- **Stale detection** — a `running` task whose file hasn't changed for 5 minutes shows "已中断？N 分钟未更新"
- **Cold-start frame cache** — a corrupt/missing file falls back to `progress.json.last.json`, marked "缓存帧"
- **Display-change recovery** — `DisplaySettingsChanged` re-clamps the window into the visible area
- **Multi-task dashboard** — `tasks[]` renders one row per task with its own bar
- **Mini mode** — dock to any screen edge (≤26px) for a 332×94 bar; drag away (>60px) or double-click to expand
- **In-window editor** — right-click → 编辑任务 to change title and stages; re-reads before saving and preserves unknown fields
- **Shared write mutex** between the hook writer and the in-window editor
- Guides: [protocol](docs/protocol.md), [troubleshooting](docs/troubleshooting.md)

### Fixed
- `@($null).Count` is `1` in PowerShell — a document without `tasks` was misread as "one empty task" and rendered a blank dashboard
- PowerShell 5.1 reads BOM-less UTF-8 as ANSI: Chinese comments broke script parsing; all `.ps1` files now carry a UTF-8 BOM
- `[IO.File]::Replace` fails on relative paths — paths are resolved with `GetFullPath`, with a direct-write fallback
- `ConvertFrom-Json -AsHashtable` is unavailable on PowerShell 5.1 — the hook installer silently reset existing settings; now converts objects recursively and aborts rather than overwrite
- `ShowDialog()` re-showed the main window while docked — switched to `Application.Run()` with explicit show/hide
- `done` auto-close could close while editing and could make the widget un-openable when the file stayed `done` — replaced by taskbar flash + stay open
- Every poll rebuilt the visual tree (focus loss, flicker, scroll reset) — now only rebuilds when the file content changed
- Stale `AbandonedMutexException` crashed the second launch — caught and treated as ownership
- DPI-unaware rendering produced blurry text at 125–200% scaling — `SetProcessDpiAwareness(2)`

## [0.1.0] — 2026-12-14

Initial working version: WPF card, JSON polling, stages list, drag/scale/opacity, edge dock, in-window edit.
