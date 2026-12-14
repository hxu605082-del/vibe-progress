# vibe-progress installer
#
#   .\install.ps1              install hooks + start the card (defaults)
#   .\install.ps1 -NoHooks     only start the card
#   .\install.ps1 -Uninstall   remove the hooks
#
# Safe to run twice. Backs up ~/.claude/settings.json before touching it.

param(
    [string]$Data = (Join-Path $env:USERPROFILE '.vibe-progress\progress.json'),
    [switch]$NoHooks,
    [switch]$NoStart,
    [switch]$Uninstall
)

$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$src = Join-Path $here 'src'
$widget = Join-Path $src 'widget.ps1'
$hookInstaller = Join-Path $src 'install-hooks.ps1'

if (-not (Test-Path $widget)) {
    throw "找不到 src\widget.ps1 —— 请在仓库根目录运行 install.ps1"
}

$dir = Split-Path -Parent $Data
if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }

if (-not $Uninstall -and -not (Test-Path $Data)) {
    $welcome = '{"v":1,"id":"welcome","title":"vibe-progress","status":"running","step":"等待第一个任务","detail":"启动一个 Claude Code 会话","percent":null}'
    [IO.File]::WriteAllText($Data, $welcome, [Text.UTF8Encoding]::new($false))
}

if (-not $NoHooks) {
    $args = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $hookInstaller, '-Data', $Data)
    if ($Uninstall) { $args += '-Uninstall' }
    & powershell @args
}

if (-not $NoStart -and -not $Uninstall) {
    Start-Process powershell -ArgumentList @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden',
        '-File', $widget, '-Data', $Data
    ) -WindowStyle Hidden | Out-Null
    Write-Host "窗口已启动。改 $Data 就能更新它。"
}

Write-Host ""
Write-Host "完成。右键卡片可以调节透明度 / 编辑任务 / 退出。"
