# 把 Claude Code 的 hook 接到进度浮窗上（幂等，可反复运行）
#
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File install-hooks.ps1 `
#       -Data "C:\path\to\progress.json" [-Settings "$env:USERPROFILE\.claude\settings.json"]
#
# 往 settings.json 的 hooks 里追加 SessionStart / PostToolUse / Stop 三条，
# 每条调用同目录的 hook-writer.ps1。已有的其它 hook 原样保留，只替换本工具装的。
# 解析失败时直接中止，绝不覆盖用户原文件。

param(
    [Parameter(Mandatory = $true)][string]$Data,
    [string]$Settings,
    [switch]$Uninstall
)

$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$writer = Join-Path $here 'hook-writer.ps1'
$widget = Join-Path $here 'widget.ps1'
$marker = 'desktop-progress'

if (-not $Settings) { $Settings = Join-Path $env:USERPROFILE '.claude\settings.json' }
$dir = Split-Path -Parent $Settings
if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }

function ConvertTo-Hashtable($obj) {
    if ($null -eq $obj) { return $null }
    if ($obj -is [System.Collections.IDictionary]) {
        $h = [ordered]@{}
        foreach ($k in $obj.Keys) { $h[$k] = ConvertTo-Hashtable $obj[$k] }
        return $h
    }
    if ($obj -is [System.Management.Automation.PSCustomObject]) {
        $h = [ordered]@{}
        foreach ($p in $obj.PSObject.Properties) { $h[$p.Name] = ConvertTo-Hashtable $p.Value }
        return $h
    }
    if (($obj -is [System.Collections.IEnumerable]) -and ($obj -isnot [string])) {
        return @($obj | ForEach-Object { ConvertTo-Hashtable $_ })
    }
    return $obj
}

# --- 读 ---
$cfg = [ordered]@{}
$existed = Test-Path $Settings
if ($existed) {
    try {
        $raw = [IO.File]::ReadAllText($Settings, [Text.Encoding]::UTF8)
        if ($raw.Trim()) {
            $obj = $raw | ConvertFrom-Json
            $cfg = ConvertTo-Hashtable $obj
        }
    } catch {
        Write-Error "settings.json 解析失败，已中止，未做任何修改：$($_.Exception.Message)"
        exit 1
    }
}
if (-not $cfg) { $cfg = [ordered]@{} }
if (-not $cfg.Contains('hooks') -or $null -eq $cfg['hooks']) { $cfg['hooks'] = [ordered]@{} }

function Test-Ours($entry) {
    try { return (($entry | ConvertTo-Json -Depth 8 -Compress) -match $marker) } catch { return $false }
}

function New-Entry([string]$event) {
    $cmd = "powershell -NoProfile -ExecutionPolicy Bypass -File `"$writer`" -Event $event -Data `"$Data`" -Widget `"$widget`"   # $marker"
    $e = [ordered]@{ matcher = '*'; hooks = @([ordered]@{ type = 'command'; command = $cmd }) }
    if ($event -eq 'SessionStart' -or $event -eq 'Stop') { $e.Remove('matcher') }
    return $e
}

foreach ($ev in @('SessionStart', 'PostToolUse', 'Stop')) {
    $existing = @()
    if ($cfg['hooks'].Contains($ev)) { $existing = @($cfg['hooks'][$ev]) }
    $kept = @($existing | Where-Object { -not (Test-Ours $_) })
    if (-not $Uninstall) { $kept += (New-Entry $ev) }
    if ($kept.Count -gt 0) { $cfg['hooks'][$ev] = $kept }
    elseif ($cfg['hooks'].Contains($ev)) { $cfg['hooks'].Remove($ev) }
}

if ($existed) {
    Copy-Item $Settings "$Settings.bak-$(Get-Date -Format 'yyyyMMddHHmmss')" -Force
}

$json = $cfg | ConvertTo-Json -Depth 12
[IO.File]::WriteAllText($Settings, $json, [Text.UTF8Encoding]::new($false))

if ($Uninstall) { Write-Host "已移除 hooks：$Settings" } else { Write-Host "已安装 hooks -> $Settings" }
Write-Host "数据文件：$Data"
