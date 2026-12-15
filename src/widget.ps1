# 桌面进度浮窗 · 可编辑 / 可停靠
#
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File widget.ps1 -Data <progress.json>
#
# 交互：
#   拖动移动 · 拖右下角缩放 · 右键菜单 · 双击收起
#   右键「编辑任务」→ 窗口内增删改步骤，保存即写回 json
#   拖到屏幕边缘 30px 内松手 → 收成小进度条；再拖离边缘 → 展开

param(
    [string]$Data,
    [string]$State,
    [switch]$EditOnStart,
    [switch]$NoMutex,
    [switch]$Validate
)

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

# 先声明 DPI 感知，否则 125%/150% 缩放下整窗发虚、吸边阈值也失真
try {
    Add-Type -TypeDefinition 'using System.Runtime.InteropServices; public class DpiHelper { [DllImport("shcore.dll")] public static extern int SetProcessDpiAwareness(int v); }' -ErrorAction SilentlyContinue
    [DpiHelper]::SetProcessDpiAwareness(2) | Out-Null
} catch {}

# ---------- -Validate：只校验一帧数据，不开窗口 ----------
if ($Validate) {
    if (-not $Data) { Write-Host '用法: widget.ps1 -Validate <progress.json>'; exit 2 }
    if (-not (Test-Path $Data)) { Write-Host "文件不存在: $Data"; exit 2 }
    $raw = [IO.File]::ReadAllText((Resolve-Path $Data).Path, [Text.Encoding]::UTF8)
    $d = $null
    try { $d = $raw | ConvertFrom-Json } catch {
        Write-Host "INVALID 不是合法 JSON: $($_.Exception.Message)"; exit 1
    }
    $names = @($d.PSObject.Properties.Name)
    $problems = @()
    if (-not $d.title) { $problems += '缺少 title' }
    if ($names -contains 'percent' -and $null -ne $d.percent) {
        $pv = 0.0
        if (-not [double]::TryParse([string]$d.percent, [ref]$pv)) { $problems += "percent 不是数字: $($d.percent)" }
        elseif ($pv -lt 0 -or $pv -gt 100) { $problems += "percent 超出 0-100: $pv" }
    }
    if ($names -contains 'status' -and $d.status -and @('running', 'done', 'failed') -notcontains ([string]$d.status).ToLowerInvariant()) {
        $problems += "status 非法: $($d.status)（应为 running / done / failed）"
    }
    if ($names -contains 'updatedAt' -and $d.updatedAt) {
        try { [void][DateTimeOffset]::Parse([string]$d.updatedAt) } catch { $problems += "updatedAt 不是 ISO8601: $($d.updatedAt)" }
    }
    $taskCount = 0
    if ($names -contains 'tasks' -and $d.tasks) { $taskCount = @($d.tasks | Where-Object { $null -ne $_ }).Count }
    $stageCount = 0
    if ($names -contains 'stages' -and $d.stages) { $stageCount = @($d.stages | Where-Object { $null -ne $_ }).Count }
    $mode = if ($taskCount -gt 0) { 'tasks' } elseif ($stageCount -gt 0) { 'stages' } elseif (($names -contains 'percent') -or ($names -contains 'step')) { 'v1' } else { 'unknown' }

    if ($problems.Count -gt 0) {
        Write-Host "INVALID ($mode)"
        $problems | ForEach-Object { Write-Host "  - $_" }
        exit 1
    }
    Write-Host ("OK  mode={0}  title={1}  status={2}  percent={3}" -f $mode, $d.title, $(if ($d.status) { $d.status } else { 'running' }), $(if ($null -eq $d.percent) { 'null' } else { $d.percent }))
    exit 0
}

if (-not $Data) {
    $candidate = Join-Path $PSScriptRoot 'progress.json'
    $Data = if (Test-Path $candidate) { $candidate } else { Join-Path (Split-Path -Parent $PSScriptRoot) 'progress.json' }
}
if (-not $State) { $State = Join-Path (Split-Path -Parent $Data) 'widget_state.json' }
$pidFile = Join-Path (Split-Path -Parent $Data) 'widget.pid'

# 单实例：进程一死内核就回收互斥锁；抢不到说明旧实例还活着（可能已经吸边或跑到屏幕外）
if (-not $NoMutex) {
    $script:mutex = New-Object System.Threading.Mutex($false, 'Local\VibeProgressWidget')
    $got = $false
    try { $got = $script:mutex.WaitOne(0) }
    catch [System.Threading.AbandonedMutexException] { $got = $true }   # 上一个实例异常退出，锁已归我方
    if (-not $got) {
        $other = ''
        try { $other = (Get-Content $pidFile -Raw).Trim() } catch {}
        # 第二次启动 = 把已有窗口叫到前台（它可能收成了迷你条或躲到屏幕外）
        try {
            $ev = [System.Threading.EventWaitHandle]::OpenExisting('Local\VibeProgressWidget_Show')
            $ev.Set() | Out-Null
            $ev.Dispose()
            Write-Host "已通知正在运行的实例（PID $other）把窗口拉到前台。"
            exit 0
        } catch {}
        Write-Host "已有实例在运行（PID $other）。它可能已经收成迷你条或跑到屏幕外，先找找它；确实找不到再用 -NoMutex。"
        exit 0
    }
    # 首个实例：注册"唤起"事件，供之后启动的实例通知
    try {
        $script:showEvent = New-Object System.Threading.EventWaitHandle(
            $false, [System.Threading.EventResetMode]::AutoReset, 'Local\VibeProgressWidget_Show')
    } catch {}
}
try { [IO.File]::WriteAllText($pidFile, "$PID", (New-Object Text.UTF8Encoding($false))) } catch {}

function Read-Text([string]$path) {
    try { return [IO.File]::ReadAllText($path, [Text.Encoding]::UTF8) } catch { return $null }
}function Write-Text([string]$path, [string]$text) {
    $dir = Split-Path -Parent $path
    if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    [IO.File]::WriteAllText($path, $text, (New-Object Text.UTF8Encoding($false)))
}
function Read-Progress {
    $t = Read-Text $Data
    if (-not $t) { return $null }
    try { return $t | ConvertFrom-Json } catch { return $null }
}
function Read-State {
    try { Get-Content $State -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $null }
}
function Stage-State($s) {
    if ($s.PSObject.Properties.Name -contains 'state' -and $s.state) { return [string]$s.state }
    if ($s.done) { return 'done' }
    return 'pending'
}

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        Topmost="True" ShowInTaskbar="False" ResizeMode="NoResize"
        Width="400" Height="560" MinWidth="240" MinHeight="320"
        FontFamily="Microsoft YaHei UI">
  <Window.Resources>
    <Style x:Key="ghost" TargetType="Button">
      <Setter Property="Foreground" Value="#EDF0EA"/>
      <Setter Property="Background" Value="#1AFFFFFF"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Padding" Value="12,6"/>
      <Setter Property="Margin" Value="0,0,8,0"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" CornerRadius="8" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="b" Property="Background" Value="#30FFFFFF"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="field" TargetType="TextBox">
      <Setter Property="Background" Value="#14FFFFFF"/>
      <Setter Property="Foreground" Value="#F4F6F2"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Padding" Value="8,5"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="CaretBrush" Value="#F4F6F2"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="TextBox">
            <Border Background="{TemplateBinding Background}" CornerRadius="6">
              <ScrollViewer x:Name="PART_ContentHost" Margin="{TemplateBinding Padding}"/>
            </Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>

  <Grid>
    <Viewbox x:Name="scaleBox" Stretch="Uniform" Margin="12">
      <Border x:Name="card" Width="380" Height="520" CornerRadius="22" Background="#FF1A1D21"
              BorderBrush="#26FFFFFF" BorderThickness="1">
        <Border.Effect>
          <DropShadowEffect BlurRadius="28" ShadowDepth="0" Opacity="0.5" Color="#000000"/>
        </Border.Effect>

        <Grid>
          <!-- ================= 完整视图 ================= -->
          <Grid x:Name="fullView" Margin="26,22,26,18">
            <Grid.RowDefinitions>
              <RowDefinition Height="Auto"/>
              <RowDefinition Height="Auto"/>
              <RowDefinition Height="Auto"/>
              <RowDefinition Height="Auto"/>
              <RowDefinition Height="Auto"/>
              <RowDefinition Height="Auto"/>
              <RowDefinition Height="*"/>
              <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>

            <TextBlock x:Name="txtTitle" Grid.Row="0" Foreground="#F4F6F2" FontSize="18" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
            <TextBlock x:Name="txtGoal"  Grid.Row="1" Foreground="#98A096" FontSize="11.5" Margin="0,5,0,0" TextTrimming="CharacterEllipsis"/>
            <StackPanel x:Name="segments" Grid.Row="2" Orientation="Horizontal" Margin="0,18,0,0"/>

            <Grid Grid.Row="3" Margin="0,14,0,0">
              <Grid.ColumnDefinitions>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition Width="*"/>
              </Grid.ColumnDefinitions>
              <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Bottom">
                <TextBlock x:Name="txtPct" Foreground="#F4F6F2" FontSize="40" FontWeight="Bold" Margin="0,0,3,0"/>
                <TextBlock x:Name="txtPctSuffix" Text="%" Foreground="#8A9188" FontSize="15" VerticalAlignment="Bottom" Margin="0,0,0,10"/>
              </StackPanel>
              <TextBlock x:Name="txtStep" Grid.Column="1" Foreground="#6E746C" FontSize="10.5"
                         HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,0,12"/>
            </Grid>

            <StackPanel Grid.Row="4" Margin="0,4,0,0">
              <TextBlock Text="当前进行" Foreground="#6E746C" FontSize="10"/>
              <TextBlock x:Name="txtCur" Foreground="#E9D08E" FontSize="13.5" FontWeight="SemiBold"
                         Margin="0,3,0,0" TextTrimming="CharacterEllipsis"/>
            </StackPanel>

            <Border Grid.Row="5" Height="1" Background="#22FFFFFF" Margin="0,16,0,0"/>
            <ScrollViewer Grid.Row="6" Margin="0,10,0,0" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="list"/></ScrollViewer>
            <TextBlock x:Name="txtFoot" Grid.Row="7" Text="拖动移动 · 拖右下角缩放 · 右键编辑"
                       Foreground="#5E6460" FontSize="10" Margin="0,8,0,0" TextTrimming="CharacterEllipsis"/>
          </Grid>

          <!-- ================= 多任务仪表盘 ================= -->
          <Grid x:Name="multiView" Visibility="Collapsed" Margin="26,22,26,14">
            <Grid.RowDefinitions>
              <RowDefinition Height="Auto"/>
              <RowDefinition Height="Auto"/>
              <RowDefinition Height="*"/>
              <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>
            <TextBlock x:Name="multiTitle" Grid.Row="0" Foreground="#F4F6F2" FontSize="17" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
            <TextBlock x:Name="multiSub" Grid.Row="1" Foreground="#98A096" FontSize="11" Margin="0,5,0,0" TextTrimming="CharacterEllipsis"/>
            <ScrollViewer Grid.Row="2" Margin="0,16,0,0" VerticalScrollBarVisibility="Auto">
              <StackPanel x:Name="taskList"/>
            </ScrollViewer>
            <TextBlock x:Name="multiFoot" Grid.Row="3" Foreground="#5E6460" FontSize="10" Margin="0,8,0,0" TextTrimming="CharacterEllipsis"/>
          </Grid>

          <!-- ================= 迷你条（停靠时） ================= -->
          <Grid x:Name="miniView" Visibility="Collapsed" Margin="18,10,18,10">
            <Grid.RowDefinitions>
              <RowDefinition Height="*"/>
              <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>
            <Grid Grid.Row="0">
              <TextBlock x:Name="miniTitle" Foreground="#DDE1D8" FontSize="12" TextTrimming="CharacterEllipsis" Margin="0,0,48,0"/>
              <TextBlock x:Name="miniPct" Foreground="#F4F6F2" FontSize="12" FontWeight="SemiBold" HorizontalAlignment="Right"/>
            </Grid>
            <Border Grid.Row="1" Height="6" CornerRadius="3" Background="#2C3034" Margin="0,0,0,0">
              <Border x:Name="miniFill" HorizontalAlignment="Left" Width="0" CornerRadius="3" Background="#7FBF8C"/>
            </Border>
          </Grid>

          <!-- ================= 编辑视图 ================= -->
          <Grid x:Name="editView" Visibility="Collapsed" Background="#FF1A1D21" Margin="24,18,24,16">
            <Grid.RowDefinitions>
              <RowDefinition Height="Auto"/>
              <RowDefinition Height="Auto"/>
              <RowDefinition Height="*"/>
              <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>

            <TextBlock Grid.Row="0" Text="编辑任务" Foreground="#F4F6F2" FontSize="15" FontWeight="SemiBold"/>

            <TextBox x:Name="editTitle" Grid.Row="1" Style="{StaticResource field}" Margin="0,10,0,0" FontSize="13"/>

            <ScrollViewer Grid.Row="2" Margin="0,10,0,0" VerticalScrollBarVisibility="Auto">
              <StackPanel x:Name="editRows"/>
            </ScrollViewer>

            <StackPanel Grid.Row="3" Orientation="Horizontal" Margin="0,10,0,0">
              <Button x:Name="btnAdd" Content="+ 添加" Style="{StaticResource ghost}"/>
              <Button x:Name="btnSave" Content="保存" Style="{StaticResource ghost}" Background="#33E4C87F" Foreground="#1A1D21"/>
              <Button x:Name="btnCancel" Content="取消" Style="{StaticResource ghost}"/>
            </StackPanel>
          </Grid>
        </Grid>
      </Border>
    </Viewbox>

    <Border x:Name="miniCard" Visibility="Collapsed" CornerRadius="18" Background="#FF1A1D21"
            BorderBrush="#26FFFFFF" BorderThickness="1">
      <Grid>
        <TextBlock x:Name="miniTitle2" Margin="18,16,64,0" VerticalAlignment="Top"
                   Foreground="#E4E7DF" FontSize="12.5" TextTrimming="CharacterEllipsis"/>
        <TextBlock x:Name="miniPct2" Margin="0,16,18,0" VerticalAlignment="Top" HorizontalAlignment="Right"
                   Foreground="#F4F6F2" FontSize="12.5" FontWeight="SemiBold"/>
        <Border Height="6" Margin="18,0,18,18" VerticalAlignment="Bottom" CornerRadius="3" Background="#2C3034">
          <Border x:Name="miniFill2" HorizontalAlignment="Left" Width="0" CornerRadius="3" Background="#E4C87F"/>
        </Border>
      </Grid>
    </Border>

    <Thumb x:Name="grip" Width="24" Height="24" HorizontalAlignment="Right" VerticalAlignment="Bottom"
           Margin="0,0,1,1" Cursor="SizeNWSE" Opacity="0.55" ToolTip="拖动缩放">
      <Thumb.Template>
        <ControlTemplate TargetType="Thumb">
          <Grid Background="Transparent">
            <Path Data="M2,20 L20,2 M8,22 L22,8 M14,22 L22,14" Stroke="#9AA096" StrokeThickness="1.5"/>
          </Grid>
        </ControlTemplate>
      </Thumb.Template>
    </Thumb>
  </Grid>
</Window>
'@

$win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$card = $win.FindName('card'); $grip = $win.FindName('grip')
$fullView = $win.FindName('fullView'); $multiView = $win.FindName('multiView'); $miniView = $win.FindName('miniView'); $editView = $win.FindName('editView')
$txtTitle = $win.FindName('txtTitle'); $txtGoal = $win.FindName('txtGoal')
$txtPct = $win.FindName('txtPct'); $txtPctSuffix = $win.FindName('txtPctSuffix'); $txtCur = $win.FindName('txtCur'); $txtStep = $win.FindName('txtStep')
$txtFoot = $win.FindName('txtFoot'); $segments = $win.FindName('segments'); $list = $win.FindName('list')
$scaleBox = $win.FindName('scaleBox')
$miniTitle = $win.FindName('miniTitle'); $miniPct = $win.FindName('miniPct'); $miniFill = $win.FindName('miniFill')
$miniCard = $win.FindName('miniCard'); $miniTitle2 = $win.FindName('miniTitle2')
$miniPct2 = $win.FindName('miniPct2'); $miniFill2 = $win.FindName('miniFill2')
$multiTitle = $win.FindName('multiTitle'); $multiSub = $win.FindName('multiSub')
$taskList = $win.FindName('taskList'); $multiFoot = $win.FindName('multiFoot')
$editTitle = $win.FindName('editTitle'); $editRows = $win.FindName('editRows')
$btnAdd = $win.FindName('btnAdd'); $btnSave = $win.FindName('btnSave'); $btnCancel = $win.FindName('btnCancel')

# ---------- 停靠用的独立迷你窗口 ----------
[xml]$miniXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        Topmost="True" ShowInTaskbar="False" ResizeMode="NoResize"
        Width="332" Height="94" FontFamily="Microsoft YaHei UI">
  <Border x:Name="miniCardBg" Margin="10" CornerRadius="16" Background="#FF1A1D21"
          BorderBrush="#26FFFFFF" BorderThickness="1">
    <Grid Margin="16,0">
      <Grid.RowDefinitions>
        <RowDefinition Height="*"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="16"/>
      </Grid.RowDefinitions>
      <Grid Grid.Row="0" VerticalAlignment="Bottom">
        <TextBlock x:Name="miniTitle3" Foreground="#E4E7DF" FontSize="12.5"
                   TextTrimming="CharacterEllipsis" Margin="0,0,54,0"/>
        <TextBlock x:Name="miniPct3" Foreground="#F4F6F2" FontSize="12.5" FontWeight="SemiBold"
                   HorizontalAlignment="Right"/>
      </Grid>
      <Border Grid.Row="1" Height="6" CornerRadius="3" Background="#2C3034" Margin="0,6,0,0">
        <Border x:Name="miniFill3" HorizontalAlignment="Left" Width="0" CornerRadius="3" Background="#E4C87F"/>
      </Border>
    </Grid>
  </Border>
</Window>
'@
$miniWin = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $miniXaml))
$miniCardBg = $miniWin.FindName('miniCardBg')
$miniTitle3 = $miniWin.FindName('miniTitle3')
$miniPct3 = $miniWin.FindName('miniPct3')
$miniFill3 = $miniWin.FindName('miniFill3')

# ---------- 完成通知（右下角小气泡，6 秒后消失） ----------
[xml]$toastXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        Topmost="True" ShowInTaskbar="False" ResizeMode="NoResize"
        Width="340" Height="104" FontFamily="Microsoft YaHei UI">
  <Border x:Name="toastCard" Margin="10" CornerRadius="14" Background="#FF1A1D21"
          BorderBrush="#33FFFFFF" BorderThickness="1">
    <Border.Effect>
      <DropShadowEffect BlurRadius="22" ShadowDepth="0" Opacity="0.5" Color="#000000"/>
    </Border.Effect>
    <Grid Margin="16,12">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="Auto"/>
        <ColumnDefinition Width="*"/>
      </Grid.ColumnDefinitions>
      <Border x:Name="toastDot" Grid.Column="0" Width="8" Height="8" CornerRadius="4"
              Background="#7FBF8C" VerticalAlignment="Top" Margin="0,6,10,0"/>
      <StackPanel Grid.Column="1">
        <TextBlock x:Name="toastTitle" Foreground="#F4F6F2" FontSize="12.5" FontWeight="SemiBold"
                   TextTrimming="CharacterEllipsis"/>
        <TextBlock x:Name="toastText" Foreground="#9AA096" FontSize="11" Margin="0,4,0,0"
                   TextTrimming="CharacterEllipsis"/>
      </StackPanel>
    </Grid>
  </Border>
</Window>
'@
$toastWin = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $toastXaml))
$toastCard = $toastWin.FindName('toastCard')
$toastTitle = $toastWin.FindName('toastTitle')
$toastText = $toastWin.FindName('toastText')
$toastDot = $toastWin.FindName('toastDot')
$script:toastTimer = $null

function Show-Toast([string]$title, [string]$text, [string]$kind = 'done') {
    try {
        $toastTitle.Text = if ($title) { $title } else { '任务' }
        $toastText.Text = $text
        $toastDot.Background = Brush $(if ($kind -eq 'failed') { '#D08A84' } else { '#7FBF8C' })
        $wa = [System.Windows.SystemParameters]::WorkArea
        $toastWin.Left = $wa.Right - $toastWin.Width - 16
        $toastWin.Top = $wa.Bottom - $toastWin.Height - 16
        $toastWin.Show()
        if ($script:toastTimer) { $script:toastTimer.Stop() }
        $script:toastTimer = New-Object System.Windows.Threading.DispatcherTimer
        $script:toastTimer.Interval = [TimeSpan]::FromSeconds(6)
        $script:toastTimer.Add_Tick({ try { $script:toastTimer.Stop(); $toastWin.Hide() } catch {} })
        $script:toastTimer.Start()
    } catch {}
}

function Brush([string]$hex) { [Windows.Media.BrushConverter]::new().ConvertFromString($hex) }
$C = @{ done='#7FBF8C'; current='#E4C87F'; todo='#2C3034'; text='#F4F6F2'; muted='#9AA096'; dim='#6E746C'
        ok='#4E8F63'; bad='#B4534B' }

$script:opacity = 0.96
$script:lastGood = $null
$script:closedForDone = $false
$script:notifiedFailed = $false
$script:docked = $false
$script:dockEdge = 'right'
$script:fullW = 400; $script:fullH = 560
$script:editing = $false
$script:editRefs = @()

function Save-State {
    try {
        $json = [pscustomobject]@{
            x = [int]$win.Left; y = [int]$win.Top
            w = [int]$script:fullW; h = [int]$script:fullH
            opacity = [double]$script:opacity
            docked = [bool]$script:docked
            edge = [string]$script:dockEdge
        } | ConvertTo-Json -Compress
        Write-Text $State $json
    } catch {}
}

function Set-Opacity([double]$v) {
    $script:opacity = [Math]::Max(0.35, [Math]::Min(1.0, $v))
    $card.Opacity = $script:opacity
    $miniCardBg.Opacity = $script:opacity
    Save-State
}

function Clamp-ToScreen {
    try {
        $vs = [System.Windows.SystemParameters]::VirtualScreenLeft
        $vt = [System.Windows.SystemParameters]::VirtualScreenTop
        $vw = [System.Windows.SystemParameters]::VirtualScreenWidth
        $vh = [System.Windows.SystemParameters]::VirtualScreenHeight
        if ($win.Left -lt $vs) { $win.Left = $vs }
        if ($win.Top -lt $vt) { $win.Top = $vt }
        if ($win.Left + $win.Width -gt $vs + $vw) { $win.Left = $vs + $vw - $win.Width }
        if ($win.Top + $win.Height -gt $vt + $vh) { $win.Top = $vt + $vh - $win.Height }
    } catch {}
}

function Flash-Taskbar {
    try {
        if (-not ('FlashWindow' -as [type])) {
            Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public class FlashWindow {
  [StructLayout(LayoutKind.Sequential)]
  public struct FLASHWINFO { public uint cbSize; public IntPtr hwnd; public uint dwFlags; public uint uCount; public uint dwTimeout; }
  [DllImport("user32.dll")] public static extern bool FlashWindowEx(ref FLASHWINFO pwfi);
}
'@
        }
        if ($win.IsActive) { return }     # 人就在窗口前，不用闪
        $hwnd = (New-Object System.Windows.Interop.WindowInteropHelper($win)).Handle
        $fi = New-Object FlashWindow+FLASHWINFO
        $fi.cbSize = [Runtime.InteropServices.Marshal]::SizeOf($fi)
        $fi.hwnd = $hwnd
        $fi.dwFlags = 0x0000000C          # FLASHW_ALL | FLASHW_TIMERNOFG
        $fi.uCount = 3
        $fi.dwTimeout = 0
        [FlashWindow]::FlashWindowEx([ref]$fi) | Out-Null
    } catch {}
}

function Render {
    param([switch]$Force)
    $raw = Read-Text $Data
    if (-not $Force -and $null -ne $raw -and $raw -eq $script:lastRaw) { return }   # 数据没变就别重建，避免闪烁和焦点丢失
    $script:lastRaw = $raw
    $d = Read-Progress
    if ($null -eq $d) {
        if ($script:lastGood) { return }
        # 首帧就坏：尝试上一次成功解析的缓存，至少让用户看到上次的任务
        $cache = Join-Path (Split-Path -Parent $Data) ((Split-Path -Leaf $Data) + '.last.json')
        $cText = Read-Text $cache
        if ($cText) { try { $d = $cText | ConvertFrom-Json; $script:fromCache = $true } catch { $d = $null } }
        if ($null -eq $d) { $d = [pscustomobject]@{ title='等待数据'; subtitle=''; stages=@() } }
    } else {
        $script:lastGood = $d
        $script:fromCache = $false
        # 成功帧写一份缓存，供下次冷启动兜底
        if ($raw) { try { Write-Text (Join-Path (Split-Path -Parent $Data) ((Split-Path -Leaf $Data) + '.last.json')) $raw } catch {} }
    }

    # ---------- 多任务仪表盘 ----------
    # 注意：@($null).Count 在 PowerShell 里是 1，不能用 @($d.tasks) 判空量
    $tasks = @()
    if (($d.PSObject.Properties.Name -contains 'tasks') -and $d.tasks) {
        $tasks = @($d.tasks | Where-Object { $null -ne $_ })
    }
    if ($tasks.Count -gt 0) {
        $sum = 0.0; $anyFail = $false; $allDone = $true
        $rows = @()
        foreach ($t in $tasks) {
            $ts = @($t.stages)
            if ($null -ne $t.percent) {
                $tp = [double]$t.percent
            } elseif ($ts.Count -gt 0) {
                $td = @($ts | Where-Object { (Stage-State $_) -in @('done', 'skipped') }).Count
                $tp = 100.0 * $td / $ts.Count
            } else { $tp = 0.0 }
            $sum += $tp
            if ($t.status -eq 'failed') { $anyFail = $true }
            if ($tp -lt 100) { $allDone = $false }
            $rows += [pscustomobject]@{ title = $t.title; pct = [int][Math]::Round($tp); detail = $t.detail; status = $t.status }
        }
        $avg = [int][Math]::Round($sum / $tasks.Count)

        $miniTitle.Text = if ($d.title) { $d.title } else { "$($tasks.Count) 个任务" }
        $miniPct.Text = "$avg%"
        $miniFill.Width = [Math]::Max(0, 284.0 * $avg / 100.0)
        $miniTitle3.Text = $miniTitle.Text
        $miniPct3.Text = "$avg%"
        $miniFill3.Width = [Math]::Max(0, 284.0 * $avg / 100.0)
        $mc = Brush $(if ($allDone) { $C.done } else { $C.current })
        $miniFill.Background = $mc; $miniFill3.Background = $mc

        if (-not $script:docked -and -not $script:editing) {
            $multiTitle.Text = if ($d.title) { $d.title } else { '任务看板' }
            $multiSub.Text = if ($d.subtitle) { $d.subtitle } else { "$($tasks.Count) 个任务 · 平均 $avg%" }
            $multiFoot.Text = "拖动移动 · 拖到边缘收起 · 右键编辑"

            $taskList.Children.Clear()
            foreach ($r in $rows) {
                $block = New-Object Windows.Controls.StackPanel
                $block.Margin = '0,0,0,14'

                $head = New-Object Windows.Controls.Grid
                $t = New-Object Windows.Controls.TextBlock
                $t.Text = $r.title; $t.FontSize = 12.5; $t.Foreground = Brush '#E6E9E2'
                $t.TextTrimming = 'CharacterEllipsis'; $t.Margin = '0,0,52,0'
                $p = New-Object Windows.Controls.TextBlock
                $p.Text = "$($r.pct)%"; $p.FontSize = 12.5; $p.FontWeight = 'SemiBold'
                $p.HorizontalAlignment = 'Right'
                $p.Foreground = Brush $(if ($r.pct -ge 100) { $C.done } elseif ($r.status -eq 'failed') { '#D08A84' } else { $C.text })
                $head.Children.Add($t) | Out-Null
                $head.Children.Add($p) | Out-Null

                $track = New-Object Windows.Controls.Border
                $track.Height = 5; $track.CornerRadius = '2.5'
                $track.Background = Brush '#2C3034'
                $track.Margin = '0,7,0,0'
                $fill = New-Object Windows.Controls.Border
                $fill.CornerRadius = '2.5'
                $fill.HorizontalAlignment = 'Left'
                $fill.Width = [Math]::Max(0, 328.0 * $r.pct / 100.0)
                $fill.Background = Brush $(if ($r.pct -ge 100) { $C.done } elseif ($r.status -eq 'failed') { $C.bad } else { $C.current })
                $track.Child = $fill

                $block.Children.Add($head) | Out-Null
                $block.Children.Add($track) | Out-Null
                if ($r.detail) {
                    $dt = New-Object Windows.Controls.TextBlock
                    $dt.Text = $r.detail; $dt.FontSize = 10; $dt.Margin = '0,5,0,0'
                    $dt.Foreground = Brush '#7B8177'; $dt.TextTrimming = 'CharacterEllipsis'
                    $block.Children.Add($dt) | Out-Null
                }
                $taskList.Children.Add($block) | Out-Null
            }

            $fullView.Visibility = 'Collapsed'
            $multiView.Visibility = 'Visible'

            if ($anyFail) {
                $card.BorderBrush = Brush $C.bad; $card.BorderThickness = '1.5'
            } elseif ($allDone) {
                $card.BorderBrush = Brush $C.ok; $card.BorderThickness = '1.5'
                $multiFoot.Text = '全部完成'
            } else {
                $card.BorderBrush = Brush '#26FFFFFF'; $card.BorderThickness = '1'
            }
        }
        return
    }

    $multiView.Visibility = 'Collapsed'
    $fullView.Visibility = 'Visible'

    # v1 协议兼容：{step, percent(nullable), status} 映射到现有视图，不另建界面
    $v1HasPct = $d.PSObject.Properties.Name -contains 'percent'
    $v1HasStep = $d.PSObject.Properties.Name -contains 'step'
    if (($v1HasPct -or $v1HasStep) -and -not ($d.PSObject.Properties.Name -contains 'stages') -and -not ($d.PSObject.Properties.Name -contains 'tasks')) {
        $v1Step = if ($d.step) { [string]$d.step } else { '处理中' }
        $v1Detail = if ($d.detail) { [string]$d.detail } else { '' }
        $d = [pscustomobject]@{
            title    = $d.title
            subtitle = $v1Detail           # 顶部副标题放 detail（文件路径 / 12/20 通过）
            detail   = $v1Step             # 「当前进行」放 step
            status   = $d.status
            percent  = $(if ($v1HasPct) { $d.percent } else { $null })
            stages   = @([pscustomobject]@{ name = $v1Step; state = 'active' })
        }
    }

    $stages = @($d.stages)
    $states = @($stages | ForEach-Object { Stage-State $_ })
    $done = @($states | Where-Object { $_ -eq 'done' -or $_ -eq 'skipped' }).Count
    $total = [Math]::Max($stages.Count, 1)
    $pct = [Math]::Min(100, [Math]::Max(0, [int][Math]::Round(100 * $done / $total)))
    $pctKnown = $true
    if (($d.PSObject.Properties.Name -contains 'percent')) {
        if ($null -eq $d.percent) { $pctKnown = $false }
        else { $pct = [Math]::Min(100, [Math]::Max(0, [int][double]$d.percent)) }
    }

    $curIdx = -1
    for ($i = 0; $i -lt $states.Count; $i++) { if ($states[$i] -eq 'active') { $curIdx = $i; break } }
    if ($curIdx -lt 0) { for ($i = 0; $i -lt $states.Count; $i++) { if ($states[$i] -eq 'pending') { $curIdx = $i; break } } }
    $curName = if ($curIdx -ge 0) { $stages[$curIdx].name } else { '全部完成' }

    # 迷你条（旧的内嵌元素 + 独立 mini 窗口）
    $pctColor = Brush $(if ($pct -ge 100) { $C.done } else { $C.current })
    $miniTitle.Text = $d.title
    $miniPct.Text = if ($pctKnown) { "$pct%" } else { '进行中' }
    $miniFill.Width = if ($pctKnown) { [Math]::Max(0, 268.0 * $pct / 100.0) } else { 0 }
    $miniFill.Background = $pctColor

    $miniTitle3.Text = $d.title
    $miniPct3.Text = if ($pctKnown) { "$pct%" } else { '进行中' }
    $miniFill3.Width = if ($pctKnown) { [Math]::Max(0, 284.0 * $pct / 100.0) } else { 0 }
    $miniFill3.Background = $pctColor
    if ($script:docked -or $script:editing) { return }

    $txtTitle.Text = $d.title
    $txtGoal.Text = if ($d.subtitle) { $d.subtitle } elseif ($d.detail) { $d.detail } else { '' }
    if ($pctKnown) { $txtPct.Text = "$pct"; $txtPct.FontSize = 40; $txtPctSuffix.Visibility = 'Visible' } else { $txtPct.Text = '进行中'; $txtPct.FontSize = 18; $txtPctSuffix.Visibility = 'Collapsed' }
    $txtCur.Text = if ($d.detail -and $curIdx -ge 0 -and $d.detail -ne $curName) { "$curName · $($d.detail)" } else { $curName }
    $txtStep.Text = if ($stages.Count -gt 0) { "第 $([Math]::Min($done + 1, $stages.Count)) / $($stages.Count) 步" } else { '' }

    $segments.Children.Clear()
    $w = 330.0; $gap = 6.0
    $segW = [Math]::Max(8, ($w - $gap * ($total - 1)) / $total)
    for ($i = 0; $i -lt $stages.Count; $i++) {
        $b = New-Object Windows.Controls.Border
        $b.Width = $segW; $b.Height = 7; $b.CornerRadius = '3.5'
        $b.Margin = if ($i -eq 0) { '0' } else { "${gap},0,0,0" }
        $st = $states[$i]
        $col = if ($st -eq 'done') { $C.done } elseif ($st -eq 'skipped') { '#4A4F4A' } elseif ($i -eq $curIdx) { $C.current } else { $C.todo }
        $b.Background = Brush $col
        $segments.Children.Add($b) | Out-Null
    }

    $list.Children.Clear()
    for ($i = 0; $i -lt [Math]::Min(8, $stages.Count); $i++) {
        $s = $stages[$i]; $st = $states[$i]; $isCur = ($i -eq $curIdx)
        $rowBorder = New-Object Windows.Controls.Border
        $rowBorder.CornerRadius = '7'; $rowBorder.Padding = '8,2,8,2'
        if ($isCur) { $rowBorder.Background = Brush '#14FFFFFF' }
        $row = New-Object Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'
        $dot = New-Object Windows.Shapes.Ellipse
        $dot.Width = 7; $dot.Height = 7; $dot.Margin = '2,0,12,0'; $dot.VerticalAlignment = 'Center'
        $dot.Fill = Brush $(if ($st -eq 'done') { $C.done } elseif ($st -eq 'skipped') { '#4A4F4A' } elseif ($isCur) { $C.current } else { '#454A4F' })
        $t = New-Object Windows.Controls.TextBlock
        $t.Text = $s.name; $t.FontSize = 12; $t.TextTrimming = 'CharacterEllipsis'
        $t.Foreground = Brush $(if ($isCur) { $C.text } elseif ($st -eq 'skipped') { '#5A5F58' } else { $C.muted })
        if ($isCur) { $t.FontWeight = 'SemiBold' }
        if ($st -eq 'done' -or $st -eq 'skipped') { $t.TextDecorations = 'Strikethrough' }
        $row.Children.Add($dot) | Out-Null; $row.Children.Add($t) | Out-Null
        $rowBorder.Child = $row; $list.Children.Add($rowBorder) | Out-Null
    }

    $status = if ($d.status) { [string]$d.status } else { 'running' }
    $footExtra = if ($script:fromCache) { ' · 缓存帧（源文件读不到）' } else { '' }
    try {
        $mins = [int][Math]::Floor(((Get-Date) - (Get-Item $Data).LastWriteTime).TotalMinutes)
        # 超过 5 分钟没有任何更新：大概率是 Stop hook 没触发（会话被 kill / 崩溃），不能一直显示"进行中"
        if ($mins -ge 5 -and $status -eq 'running') { $footExtra = " · 已中断？$mins 分钟未更新" }
        elseif ($mins -ge 1 -and $status -eq 'running') { $footExtra = " · $mins 分钟未更新" }
    } catch {}

    if ($status -eq 'failed') {
        $card.BorderBrush = Brush $C.bad; $card.BorderThickness = '1.5'
        $txtFoot.Text = "失败：" + $(if ($d.error) { $d.error } else { '未提供原因' })
        $txtFoot.Foreground = Brush '#D08A84'
        if (-not $script:notifiedFailed -and $script:sawRunning) {
            $script:notifiedFailed = $true
            Flash-Taskbar
            Show-Toast $d.title ("失败：" + $(if ($d.error) { $d.error } else { '未提供原因' })) 'failed'
        }
    } elseif ($status -eq 'done') {
        $card.BorderBrush = Brush $C.ok; $card.BorderThickness = '1.5'
        $txtFoot.Text = "已完成"
        $txtFoot.Foreground = Brush '#8FC79B'
        # 从「进行中」变成「完成」的那一刻提醒一次；不自动关窗，避免完成信号被吞掉
        if (-not $script:closedForDone -and -not $script:editing -and $script:sawRunning) {
            $script:closedForDone = $true
            $txtFoot.Text = "已完成 · 任务栏闪 3 次 + 右下角通知"
            Flash-Taskbar
            Show-Toast $d.title '已完成' 'done'
        }
    } else {
        $script:sawRunning = $true
        $card.BorderBrush = Brush '#26FFFFFF'; $card.BorderThickness = '1'
        $txtFoot.Text = "拖动移动 · 拖到边缘收起 · 右键编辑$footExtra"
        $txtFoot.Foreground = Brush '#5E6460'
    }
}

# ---------- 停靠 ----------
function Enter-Dock([string]$edge) {
    $script:docked = $true
    $script:dockEdge = $edge

    $vs = [System.Windows.SystemParameters]::VirtualScreenLeft
    $vt = [System.Windows.SystemParameters]::VirtualScreenTop
    $vw = [System.Windows.SystemParameters]::VirtualScreenWidth
    $vh = [System.Windows.SystemParameters]::VirtualScreenHeight

    switch ($edge) {
        'left'   { $miniWin.Left = $vs }
        'right'  { $miniWin.Left = $vs + $vw - $miniWin.Width }
        'top'    { $miniWin.Top = $vt }
        'bottom' { $miniWin.Top = $vt + $vh - $miniWin.Height }
    }
    if ($edge -eq 'left' -or $edge -eq 'right') {
        $miniWin.Top = [Math]::Min([Math]::Max($win.Top, $vt), $vt + $vh - $miniWin.Height)
    } else {
        $miniWin.Left = [Math]::Min([Math]::Max($win.Left, $vs), $vs + $vw - $miniWin.Width)
    }

    $win.Hide()
    $miniWin.Show()
    $miniWin.Topmost = $true
    Save-State
}

function Exit-Dock {
    $script:docked = $false
    $miniWin.Hide()
    $win.Show()
    $win.Topmost = $true
    # 停靠期间 Render 会提前返回（主视图没更新），展开时强制重绘一次，否则主窗口是空的
    try { Render -Force } catch {}
    if ($script:dockEdge -eq 'left' -or $script:dockEdge -eq 'right') {
        $win.Left = $miniWin.Left
        $win.Top = $miniWin.Top
    } else {
        $win.Left = $miniWin.Left
        $win.Top = $miniWin.Top
    }
    Clamp-ToScreen
    Save-State
}

function Get-NearestEdge($l, $t, $w, $h) {
    $vs = [System.Windows.SystemParameters]::VirtualScreenLeft
    $vt = [System.Windows.SystemParameters]::VirtualScreenTop
    $vw = [System.Windows.SystemParameters]::VirtualScreenWidth
    $vh = [System.Windows.SystemParameters]::VirtualScreenHeight
    $left = $l - $vs
    $top = $t - $vt
    $right = ($vs + $vw) - ($l + $w)
    $bottom = ($vt + $vh) - ($t + $h)
    $min = [Math]::Min([Math]::Min($left, $right), [Math]::Min($top, $bottom))
    $edge = if ($min -eq $left) { 'left' } elseif ($min -eq $right) { 'right' } elseif ($min -eq $top) { 'top' } else { 'bottom' }
    return @{ edge = $edge; distance = $min }
}

function Update-Dock {
    if ($script:editing) { return }
    if ($script:docked) { return }
    $n = Get-NearestEdge $win.Left $win.Top $win.Width $win.Height
    if ($n.distance -le 26) { Enter-Dock $n.edge }
}

function Update-MiniDock {
    $n = Get-NearestEdge $miniWin.Left $miniWin.Top $miniWin.Width $miniWin.Height
    if ($n.distance -gt 60) { Exit-Dock }
}

# ---------- 编辑 ----------
function New-EditRow([string]$name, [bool]$done) {
    $row = New-Object Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'; $row.Margin = '0,0,0,5'

    $cb = New-Object Windows.Controls.CheckBox
    $cb.IsChecked = $done; $cb.VerticalAlignment = 'Center'; $cb.Margin = '0,0,8,0'
    $cb.Foreground = Brush '#9AA096'

    $tb = New-Object Windows.Controls.TextBox
    $tb.Text = $name; $tb.Width = 236
    $tb.Style = $win.FindResource('field')

    $del = New-Object Windows.Controls.Button
    $del.Content = '×'; $del.Width = 26; $del.Margin = '6,0,0,0'
    $del.Style = $win.FindResource('ghost')
    $del.Padding = '0'
    $del.Add_Click({ param($s, $e) $script:editRefs = @($script:editRefs | Where-Object { $_.Row -ne $s.Parent }); $editRows.Children.Remove($s.Parent) })

    $row.Children.Add($cb) | Out-Null
    $row.Children.Add($tb) | Out-Null
    $row.Children.Add($del) | Out-Null
    $editRows.Children.Add($row) | Out-Null
    $script:editRefs += [pscustomobject]@{ Row = $row; Check = $cb; Text = $tb }
}

function Open-Edit {
    $d = Read-Progress
    if ($null -eq $d) { return }
    # 多任务模式下不提供窗口内编辑：保存会覆盖掉 tasks 结构
    $dt = @(); if ($d.PSObject.Properties.Name -contains 'tasks' -and $d.tasks) { $dt = @($d.tasks | Where-Object { $null -ne $_ }) }
    if ($dt.Count -gt 0) { return }
    $script:editing = $true
    $editTitle.Text = $d.title
    $editRows.Children.Clear()
    $script:editRefs = @()
    foreach ($s in @($d.stages)) { New-EditRow $s.name ((Stage-State $s) -eq 'done') }
    $fullView.Visibility = 'Collapsed'
    $miniView.Visibility = 'Collapsed'
    $editView.Visibility = 'Visible'
}

function Close-Edit {
    $script:editing = $false
    $editView.Visibility = 'Collapsed'
    $fullView.Visibility = 'Visible'
    Render
}

function Save-Edit {
    # 保存前重新读一次，避免覆盖外部（agent / 别的进程）刚写进去的进度
    $d = Read-Progress
    if ($null -eq $d) { $d = [pscustomobject]@{} }
    $stages = @()
    foreach ($r in $script:editRefs) {
        $name = $r.Text.Text.Trim()
        if (-not $name) { continue }
        $stages += [pscustomobject]@{ name = $name; state = $(if ($r.Check.IsChecked) { 'done' } else { 'pending' }) }
    }

    # 保留原文档里的所有未知字段，只覆盖我们编辑过的
    $out = [ordered]@{}
    foreach ($p in $d.PSObject.Properties) { $out[$p.Name] = $p.Value }
    $out['title'] = if ($editTitle.Text.Trim()) { $editTitle.Text.Trim() } else { '进度' }
    $out['stages'] = $stages

    try {
        $json = $out | ConvertTo-Json -Depth 8
        # 与 hook 写入器共用写锁，避免两边"读-改-写"互相覆盖
        $wm = $null
        try { $wm = New-Object System.Threading.Mutex($false, 'Local\VibeProgressWidget_Write'); [void]$wm.WaitOne(3000) } catch {}
        try {
            $tmp = "$Data.$PID.tmp"
            Write-Text $tmp $json
            if (Test-Path $Data) { [IO.File]::Replace($tmp, $Data, $null) } else { Move-Item -Force $tmp $Data }
        } finally {
            if ($wm) { try { $wm.ReleaseMutex() } catch {}; try { $wm.Dispose() } catch {} }
        }
    } catch {
        # 替换失败时退回直接覆盖，别让用户白编辑
        try { Write-Text $Data ($out | ConvertTo-Json -Depth 8) } catch {}
    }
    $script:lastRaw = $null
    Close-Edit
    Render -Force
}

$btnAdd.Add_Click({ New-EditRow '' $false })
$btnSave.Add_Click({ Save-Edit })
$btnCancel.Add_Click({ Close-Edit })

# ---------- 恢复状态 ----------
$st = Read-State
if ($st) {
    if ($st.w -and $st.h) { $script:fullW = [int]$st.w; $script:fullH = [int]$st.h }
    if ($null -ne $st.x -and $null -ne $st.y) { $win.Left = [double]$st.x; $win.Top = [double]$st.y }
    if ($st.opacity) { $script:opacity = [double]$st.opacity }
} else { $win.Left = 60; $win.Top = 90 }
$card.Opacity = $script:opacity
$miniCardBg.Opacity = $script:opacity
$win.Width = $script:fullW; $win.Height = $script:fullH
# 停靠功能暂时停用
if ($st -and $st.docked) { $script:dockEdge = $st.edge; Enter-Dock $st.edge }
Clamp-ToScreen

# ---------- 迷你窗口交互 ----------
$miniCardBg.Add_MouseLeftButtonDown({ try { $miniWin.DragMove() } catch {}; Update-MiniDock })
$toastCard.Add_MouseLeftButtonDown({ try { $toastWin.Hide(); if ($script:docked) { Exit-Dock }; $win.Show(); $win.Activate() } catch {} })
$miniWin.Add_MouseDoubleClick({ Exit-Dock })
$miniBgMenu = New-Object Windows.Controls.ContextMenu
$miMiniExit = New-Object Windows.Controls.MenuItem; $miMiniExit.Header = '退出'; $miMiniExit.Add_Click({ $miniWin.Close(); $win.Close() })
$miMiniExpand = New-Object Windows.Controls.MenuItem; $miMiniExpand.Header = '展开'; $miMiniExpand.Add_Click({ Exit-Dock })
$miniBgMenu.Items.Add($miMiniExpand) | Out-Null
$miniBgMenu.Items.Add((New-Object Windows.Controls.Separator)) | Out-Null
$miniBgMenu.Items.Add($miMiniExit) | Out-Null
$miniCardBg.ContextMenu = $miniBgMenu
$miniWin.Add_Closed({ if ($script:docked) { try { $script:app.Shutdown() } catch {} } })

# ---------- 交互 ----------
$card.Add_MouseLeftButtonDown({ try { $win.DragMove() } catch {}; Update-Dock })
$win.Add_MouseDoubleClick({ if ($script:docked) { Exit-Dock } else { $win.Close() } })
$win.Add_LocationChanged({ if (-not $script:docked) { Save-State } })

$grip.Add_DragDelta({
    if ($script:docked) { return }
    $win.Width = [Math]::Max($win.MinWidth, $win.Width + $_.HorizontalChange)
    $win.Height = [Math]::Max($win.MinHeight, $win.Height + $_.VerticalChange)
})
$grip.Add_DragCompleted({ if (-not $script:docked) { $script:fullW = [int]$win.Width; $script:fullH = [int]$win.Height; Save-State } })

$menu = New-Object Windows.Controls.ContextMenu
$miEdit = New-Object Windows.Controls.MenuItem; $miEdit.Header = '编辑任务'; $miEdit.Add_Click({ Open-Edit })
$miRefresh = New-Object Windows.Controls.MenuItem; $miRefresh.Header = '刷新'; $miRefresh.Add_Click({ Render -Force })

$miOpacity = New-Object Windows.Controls.MenuItem; $miOpacity.Header = '透明度'
foreach ($v in @(1.0, 0.95, 0.85, 0.75, 0.6)) {
    $mi = New-Object Windows.Controls.MenuItem
    $mi.Header = "$([int]($v * 100))%"
    if ([Math]::Abs($v - $script:opacity) -lt 0.02) { $mi.IsChecked = $true }
    $mi.Tag = $v
    $mi.Add_Click({ param($s, $e) Set-Opacity ([double]$s.Tag) })
    $miOpacity.Items.Add($mi) | Out-Null
}

$miReset = New-Object Windows.Controls.MenuItem; $miReset.Header = '重置大小'
$miReset.Add_Click({ if ($script:docked) { Exit-Dock }; $script:fullW = 400; $script:fullH = 560; $win.Width = 400; $win.Height = 560; Save-State })

$miQuit = New-Object Windows.Controls.MenuItem; $miQuit.Header = '退出'; $miQuit.Add_Click({ $win.Close() })

$menu.Items.Add($miEdit) | Out-Null
$menu.Items.Add($miRefresh) | Out-Null
$menu.Items.Add($miReset) | Out-Null
$menu.Items.Add($miOpacity) | Out-Null
$menu.Items.Add((New-Object Windows.Controls.Separator)) | Out-Null
$menu.Items.Add($miQuit) | Out-Null
$card.ContextMenu = $menu

$win.Add_Closing({ Save-State; try { $script:app.Shutdown() } catch {} })

Render
$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(1500)
$timer.Add_Tick({ Render })
$timer.Start()

$top = New-Object System.Windows.Threading.DispatcherTimer
$top.Interval = [TimeSpan]::FromSeconds(5)
$top.Add_Tick({ try { $win.Topmost = $false; $win.Topmost = $true } catch {} })
$top.Start()

if ($EditOnStart) { Open-Edit }

$script:app = New-Object Windows.Application
$script:app.ShutdownMode = 'OnExplicitShutdown'
if ($script:docked) { $miniWin.Show() } else { $win.Show() }

# 运行中拔显示器 / 改分辨率：把窗口拉回可视区域
try {
    Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
    $script:displayHandler = [System.EventHandler]{
        param($s, $e)
        try { $win.Dispatcher.Invoke([Action]{ Clamp-ToScreen }) } catch {}
    }
    [Microsoft.Win32.SystemEvents]::add_DisplaySettingsChanged($script:displayHandler)
} catch {}

# 第二次启动时被叫醒：把窗口拉回前台（在 UI 线程执行）
if ($script:showEvent) {
    try {
        [System.Threading.ThreadPool]::RegisterWaitForSingleObject(
            $script:showEvent,
            [System.Threading.WaitOrTimerCallback]{
                param($state, $timedOut)
                try {
                    $win.Dispatcher.Invoke([Action]{
                        if ($script:docked) { Exit-Dock }
                        $win.Show(); $win.Activate(); $win.Topmost = $true
                    }) | Out-Null
                } catch {}
            },
            $null, [System.Threading.Timeout]::Infinite, $true) | Out-Null
    } catch {}
}

$script:app.Run() | Out-Null
