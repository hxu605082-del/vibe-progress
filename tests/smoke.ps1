# vibe-progress smoke test
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\smoke.ps1
#
# No GUI required: validates the protocol examples, the hook writer's output,
# and the hook installer's merge/idempotency behaviour.
# Exits non-zero on the first failure.

$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $PSScriptRoot
$failures = 0

function Check([string]$name, [bool]$ok, [string]$detail = '') {
    if ($ok) { Write-Host "[ok]   $name" }
    else { Write-Host "[FAIL] $name $detail" -ForegroundColor Red; $script:failures++ }
}

$tmp = Join-Path $env:TEMP ("vibe-progress-test-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force -Path $tmp | Out-Null

try {
    # --- 0. every script must start with a UTF-8 BOM ---
    # PowerShell 5.1 reads BOM-less files as ANSI; Chinese comments then break parsing
    # and the widget fails to start with a confusing error.
    foreach ($f in Get-ChildItem (Join-Path $here 'src') -Filter '*.ps1') {
        $bytes = [IO.File]::ReadAllBytes($f.FullName)
        $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 239 -and $bytes[1] -eq 187 -and $bytes[2] -eq 191)
        Check "UTF-8 BOM: $($f.Name)" $hasBom "missing BOM — PowerShell 5.1 will misparse non-ASCII text"
    }

    # --- 0b. -Validate accepts good frames and rejects bad ones ---
    $widget = Join-Path $here 'src\widget.ps1'
    $goodOut = & powershell -NoProfile -ExecutionPolicy Bypass -File $widget -Validate (Join-Path $here 'examples\v1-simple.progress.json') 2>&1
    Check 'validate: good frame accepted' ($LASTEXITCODE -eq 0 -and ($goodOut -join ' ') -match '^OK') ($goodOut -join ' ')
    $badFrame = Join-Path $tmp 'bad.json'
    '{"title":"","percent":150}' | Set-Content $badFrame -Encoding UTF8
    $badOut = & powershell -NoProfile -ExecutionPolicy Bypass -File $widget -Validate $badFrame 2>&1
    Check 'validate: invalid frame rejected' ($LASTEXITCODE -ne 0 -and ($badOut -join ' ') -match 'INVALID') ($badOut -join ' ')

    # --- 1. example frames are valid JSON with a title ---
    foreach ($f in Get-ChildItem (Join-Path $here 'examples') -Filter '*.json') {
        $ok = $false
        try {
            $d = Get-Content $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
            $ok = [bool]$d.title
        } catch {}
        Check "example parses: $($f.Name)" $ok
    }

    # --- 2. hook writer end-to-end ---
    $writer = Join-Path $here 'src\hook-writer.ps1'
    $data = Join-Path $tmp 'progress.json'
    $events = @(
        @{ e = 'SessionStart'; p = '{"hook_event_name":"SessionStart","cwd":"C:\\work\\demo"}' },
        @{ e = 'PostToolUse';  p = '{"hook_event_name":"PostToolUse","tool_name":"Bash","tool_input":{"command":"dotnet test"},"cwd":"C:\\work\\demo"}' },
        @{ e = 'Stop';         p = '{"hook_event_name":"Stop","cwd":"C:\\work\\demo"}' }
    )
    foreach ($ev in $events) {
        $ev.p | powershell -NoProfile -ExecutionPolicy Bypass -File $writer -Event $ev.e -Data $data | Out-Null
    }
    $frame = $null
    try { $frame = Get-Content $data -Raw -Encoding UTF8 | ConvertFrom-Json } catch {}
    Check 'hook: final frame is valid JSON' ($null -ne $frame)
    Check 'hook: status becomes done' ($frame.status -eq 'done') "got '$($frame.status)'"
    Check 'hook: percent is 100 on stop' ($frame.percent -eq 100) "got '$($frame.percent)'"
    Check 'hook: step recorded from tool_name' ($frame.step -eq '完成' -or $frame.step -eq 'Bash') "got '$($frame.step)'"
    Check 'hook: updatedAt is ISO-8601 Z' ($frame.updatedAt -match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$') "got '$($frame.updatedAt)'"
    Check 'hook: title derived from cwd' ($frame.title -eq 'demo') "got '$($frame.title)'"

    # --- 3. intermediate frame is running with a step ---
    $data2 = Join-Path $tmp 'progress2.json'
    '{"hook_event_name":"PostToolUse","tool_name":"Edit","tool_input":{"file_path":"C:\\work\\a.py"},"cwd":"C:\\work\\demo"}' |
        powershell -NoProfile -ExecutionPolicy Bypass -File $writer -Event PostToolUse -Data $data2 | Out-Null
    $f2 = Get-Content $data2 -Raw -Encoding UTF8 | ConvertFrom-Json
    Check 'hook: PostToolUse sets step=Edit' ($f2.step -eq 'Edit') "got '$($f2.step)'"
    Check 'hook: detail is the file path' ($f2.detail -eq 'C:\work\a.py') "got '$($f2.detail)'"
    Check 'hook: running frame has null percent' ($null -eq $f2.percent)

    # --- 4. installer merges, preserves, and is idempotent ---
    $settings = Join-Path $tmp 'settings.json'
    '{"model":"sonnet","hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"echo hi"}]}]}}' |
        Set-Content $settings -Encoding UTF8
    $inst = Join-Path $here 'src\install-hooks.ps1'
    foreach ($i in 1..2) {
        powershell -NoProfile -ExecutionPolicy Bypass -File $inst -Data (Join-Path $tmp 'x.json') -Settings $settings | Out-Null
    }
    $h = (Get-Content $settings -Raw -Encoding UTF8 | ConvertFrom-Json).hooks
    Check 'installer: existing hook preserved' (@($h.PreToolUse).Count -eq 1)
    Check 'installer: three hooks installed' (@($h.SessionStart).Count -eq 1 -and @($h.PostToolUse).Count -eq 1 -and @($h.Stop).Count -eq 1)
    Check 'installer: idempotent' (@($h.PostToolUse).Count -eq 1)

    # --- 5. uninstall removes only ours ---
    powershell -NoProfile -ExecutionPolicy Bypass -File $inst -Data (Join-Path $tmp 'x.json') -Settings $settings -Uninstall | Out-Null
    $h2 = (Get-Content $settings -Raw -Encoding UTF8 | ConvertFrom-Json).hooks
    Check 'uninstall: ours removed' (-not $h2.SessionStart -and -not $h2.PostToolUse -and -not $h2.Stop)
    Check 'uninstall: user hook still there' (@($h2.PreToolUse).Count -eq 1)
}
finally {
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ""
if ($failures -gt 0) { Write-Host "$failures check(s) failed" -ForegroundColor Red; exit 1 }
Write-Host "all checks passed" -ForegroundColor Green
exit 0
