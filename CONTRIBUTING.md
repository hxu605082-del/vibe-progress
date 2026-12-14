# Contributing

Thanks for wanting to help. This is a small, single-purpose tool — the best contributions keep it small.

## Before you open a PR

1. **Run the tests**
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\smoke.ps1
   ```
   They must print `all checks passed`.

2. **Keep the BOM.** Every `.ps1` file must start with a UTF-8 **BOM**. PowerShell 5.1 reads BOM-less files as ANSI; Chinese comments then break parsing and the widget silently fails to start. The smoke test enforces this; if your editor stripped it, re-save with BOM.

3. **Edit `src/`, not a copy.** The repository has a single source of truth. Do not add generated copies.

4. **Test on a real desktop.** WPF and `AllowsTransparency` behave differently across Windows versions. If you touch layout, docking, DPI or the toast, include a screenshot in the PR.

## What is welcome

- Bug fixes with a reproduction
- Protocol compatibility fixes (older `stages[]` / `tasks[]` documents must keep working)
- Documentation, troubleshooting entries, screenshots
- Claude Code hook improvements (e.g. handling more tools, better step names)

## What needs a discussion first

- New dependencies. The rule so far is **zero**: PowerShell 5.1 + WPF only.
- Cross-platform support. The renderer is WPF; a port would be a different project.
- Changing the v1 protocol in a breaking way. Add fields instead.
- Features that make the widget take focus or block input. It exists to be ignored until it matters.

## Style

- Keep functions small and names literal (`Save-State`, `Flash-Taskbar`)
- Comments explain *why*, especially workarounds (PowerShell 5.1 quirks, WPF limits)
- Chinese UI strings are fine — the users are Chinese-speaking developers; keep docs bilingual where practical
- No hard-coded user paths

## Reporting bugs

Use the issue template. The most useful details:

- what the card showed (screenshot)
- the exact `progress.json` content
- Windows version + display scaling
- output of running the widget manually (`powershell -File src\widget.ps1 -Data <file>`)
