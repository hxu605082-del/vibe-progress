---
name: vibe-progress
description: Show a live progress card on the user's Windows desktop while a long task runs. Use when the user asks for "a progress bar on my desktop", "show progress while you work", or when a task will take more than a couple of minutes and the user may tab away.
---

# vibe-progress

A small always-on-top card that answers: **is it done, how far, is it stuck.**

## When to use

- A task will take more than ~2 minutes and the user will likely switch windows
- The user explicitly asks for a desktop/always-on-top progress indicator
- You are running a multi-step job and want to make progress visible without chat spam

## How

1. Make sure the widget is running (the Claude Code hooks do this on `SessionStart`; otherwise):
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "<repo>\src\widget.ps1" -Data "<data>\progress.json"
   ```
2. Write the frame atomically before each phase:
   ```powershell
   $frame = '{"v":1,"title":"Refactor auth","status":"running","step":"extract validators","detail":"auth/validators.py","percent":40}'
   [IO.File]::WriteAllText("<data>\progress.json.tmp", $frame)
   Move-Item -Force "<data>\progress.json.tmp" "<data>\progress.json"
   ```
3. **Do not invent `percent`.** If you can't estimate it, use `null` — the card renders "进行中".
4. On completion write `"status":"done","percent":100`. On failure `"status":"failed"` plus `"error":"..."`.
5. Do not close the widget; it stays for the next task.

## Rules

- One writer at a time. If you add your own script, take the `Local\VibeProgressWidget_Write` mutex.
- Never leave a task `running` when you exit — the card would sit until the 5-minute stale marker.
- Full protocol: `docs/protocol.md` in this repo.
