# Claude Code hook -> 进度 JSON 写入器
#
# Claude Code 在 SessionStart / PostToolUse / Stop 时会把事件 JSON 从 stdin 喂进来。
# 这个脚本把它翻译成浮窗能读的 v1 协议帧，原子写入。
#
# 用法（由 install-hooks.ps1 生成到 settings.json 里）：
#   powershell -NoProfile -ExecutionPolicy Bypass -File hook-writer.ps1 -Event SessionStart -Data <progress.json> -Widget <widget.ps1>
#
# 约束：
#   - 绝不能拖慢 Claude Code：只做一次小文件写
#   - 永远以 0 退出，失败写 hook_error.log 但不上抛
#   - File.Replace 要求绝对路径，所以入口先 GetFullPath

param(
    [Parameter(Mandatory = $true)][string]$Data,
    [Parameter(Mandatory = $true)][string]$Event,
    [string]$Widget,
    [string]$Title = ''
)

$ErrorActionPreference = 'SilentlyContinue'
try { $Data = [IO.Path]::GetFullPath($Data) } catch {}
$logFile = Join-Path (Split-Path -Parent $Data) 'hook_error.log'

function Now-Iso { (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ') }

function Read-HookPayload {
    try {
        if ([Console]::IsInputRedirected) {
            $raw = [Console]::In.ReadToEnd()
            if ($raw) { return $raw | ConvertFrom-Json }
        }
    } catch {}
    return $null
}

function Write-Frame($frame) {
    $wm = $null
    try {
        $dir = Split-Path -Parent $Data
        if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
        $json = $frame | ConvertTo-Json -Depth 8 -Compress
        # 与窗口内编辑共用一把写锁，避免"读-改-写"互相覆盖
        try {
            $wm = New-Object System.Threading.Mutex($false, 'Local\VibeProgressWidget_Write')
            [void]$wm.WaitOne(3000)
        } catch {}
        $tmp = "$Data.$PID.tmp"
        [IO.File]::WriteAllText($tmp, $json, [Text.UTF8Encoding]::new($false))
        if (Test-Path $Data) {
            try { [IO.File]::Replace($tmp, $Data, $null) }
            catch { [IO.File]::WriteAllText($Data, $json, [Text.UTF8Encoding]::new($false)); Remove-Item $tmp -Force }
        } else {
            Move-Item -Force $tmp $Data
        }
    } catch {
        try { "$(Now-Iso) write failed: $($_.Exception.Message)" | Out-File -Append -Encoding UTF8 $logFile } catch {}
    } finally {
        if ($wm) { try { $wm.ReleaseMutex() } catch {}; try { $wm.Dispose() } catch {} }
    }
}

function Start-WidgetIfNeeded {
    if (-not $Widget -or -not (Test-Path $Widget)) { return }
    try {
        Start-Process powershell -ArgumentList @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden',
            '-File', $Widget, '-Data', $Data
        ) -WindowStyle Hidden | Out-Null
    } catch {}
}

$payload = Read-HookPayload
$title = if ($Title) { $Title } else { 'Claude Code' }
if ($payload -and $payload.cwd) {
    $leaf = Split-Path -Leaf ([string]$payload.cwd)
    if ($leaf) { $title = $leaf }
}
$id = "session-$((Get-Date).ToString('yyyyMMdd'))"

switch ($Event) {
    'SessionStart' {
        Write-Frame ([ordered]@{
            v = 1; id = $id; title = $title; status = 'running'
            step = '会话开始'; detail = ''; percent = $null; updatedAt = (Now-Iso)
        })
        Start-WidgetIfNeeded
    }
    'PostToolUse' {
        $tool = '工具'
        if ($payload -and $payload.tool_name) { $tool = [string]$payload.tool_name }
        $detail = ''
        if ($payload -and $payload.tool_input) {
            $ti = $payload.tool_input
            foreach ($k in @('file_path', 'path', 'command', 'pattern', 'description')) {
                if ($ti.PSObject.Properties.Name -contains $k -and $ti.$k) {
                    $detail = [string]$ti.$k
                    break
                }
            }
        }
        if ($detail.Length -gt 80) { $detail = $detail.Substring(0, 77) + '...' }
        Write-Frame ([ordered]@{
            v = 1; id = $id; title = $title; status = 'running'
            step = $tool; detail = $detail; percent = $null; updatedAt = (Now-Iso)
        })
    }
    'Stop' {
        Write-Frame ([ordered]@{
            v = 1; id = $id; title = $title; status = 'done'
            step = '完成'; detail = ''; percent = 100; updatedAt = (Now-Iso)
        })
    }
    default {
        Write-Frame ([ordered]@{
            v = 1; id = $id; title = $title; status = 'running'
            step = [string]$Event; detail = ''; percent = $null; updatedAt = (Now-Iso)
        })
    }
}

exit 0
