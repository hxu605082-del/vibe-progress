# Troubleshooting

## The card doesn't appear

1. **Is something already running?** The widget is single-instance.
   ```powershell
   Get-Content "$env:USERPROFILE\.vibe-progress\widget.pid"
   ```
   Kill that PID, then start again. If the lock is orphaned, launch with `-NoMutex`.

2. **Launch it again.** A second launch signals the running instance to bring its window to the front — this also recovers a card that is docked as a mini bar or sitting on another monitor.

3. **Start it by hand and watch for errors:**
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\src\widget.ps1 -Data .\examples\v1-simple.progress.json
   ```

4. **`AbandonedMutexException`?** Expected after a crash; the widget catches it and continues. If you see a parse error instead, make sure the files still have a UTF-8 BOM:
   ```powershell
   Get-Content .\src\widget.ps1 -Encoding Byte -TotalCount 3   # should be 239 187 191
   ```

## The card shows "等待数据"

The data file doesn't exist, or it isn't valid JSON.

```powershell
# is it valid?
Get-Content "$env:USERPROFILE\.vibe-progress\progress.json" -Raw | ConvertFrom-Json
```

Remember: `%USERPROFILE%\.vibe-progress\progress.json` is only the **default**. If you installed hooks with `-Data <other path>`, the widget must be started with the same `-Data`.

## Hooks installed but nothing updates

Claude Code runs hooks with the JSON payload on stdin. Test the writer directly:

```powershell
'{"hook_event_name":"PostToolUse","tool_name":"Bash","tool_input":{"command":"echo hi"},"cwd":"C:\\work\\demo"}' |
  powershell -NoProfile -ExecutionPolicy Bypass -File .\src\hook-writer.ps1 -Event PostToolUse -Data "$env:USERPROFILE\.vibe-progress\progress.json"
```

- Check `~/.claude/settings.json` → `hooks` → `SessionStart` / `PostToolUse` / `Stop` exist and reference `hook-writer.ps1`
- Look for `hook_error.log` next to the data file
- Restart Claude Code after installing hooks

## The card is invisible but the process runs

Usually it is docked as a mini bar at a screen edge, or saved to a monitor that is no longer attached.

- Launch again (second instance brings it forward)
- Or delete `widget_state.json` next to the data file to reset position/size/opacity
- If it keeps happening, the window clamps on every startup and on `DisplaySettingsChanged`

## Mini mode is stuck / can't expand

Drag it more than ~60 px away from the edge, or double-click it. Right-click → 展开 also works.

## The editor overwrote my progress

The editor re-reads the file before saving and only replaces `title` and `stages`; all other fields are preserved. If a hook wrote between the read and the write the two updates merge by field, but a same-field conflict resolves in favour of the editor. Both writers hold the same mutex, so writes don't interleave.

## Text is blurry

The widget calls `SetProcessDpiAwareness(2)` at startup. If you run it through a wrapper that already fixed the process DPI awareness, the call is a no-op — restart without the wrapper.

## Exit

- Right-click the card or the mini bar → 退出
- Or kill the PID in `widget.pid`
- Uninstall hooks: `.\install.ps1 -Uninstall`
