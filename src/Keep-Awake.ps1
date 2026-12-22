<#
.SYNOPSIS
    جلوگیری از به خواب رفتن / خاموش شدن صفحه ویندوز با رابط گرافیکی چندزبانه.

.DESCRIPTION
    یک پلن موقت از برق فعلی میسازد و تایم اوت‌ها را روی 0 (هرگز) میگذارد؛ با Restore برمیگرداند.
    رابط: پنجره‌ی WPF. چندزبانه (lang/*.json). فارسی=راست‌چین، انگلیسی=چپ‌چین.

.EXAMPLE
    .\Keep-Awake.ps1                 # پنجره‌ی گرافیکی (پیشفرض)
    .\Keep-Awake.ps1 -Action Start   # شروع بدون رابط
    .\Keep-Awake.ps1 -Action Restore # بازگشت بدون رابط
#>
[CmdletBinding()]
param(
    [ValidateSet('Gui', 'Start', 'Restore', 'Status', 'Toggle')]
    [string]$Action = 'Gui',
    [ValidateSet('Full', 'SystemOnly')]
    [string]$Mode,
    [int]$MonitorMinutes = -1
)

$ErrorActionPreference = 'Stop'

# ---- مسیرها (اسکریپت در src، منابع در پوشه‌های خواهر) ----
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$DataDir   = Join-Path $ProjectRoot 'data'
$AssetsDir = Join-Path $ProjectRoot 'assets'
$LangDir   = Join-Path $ProjectRoot 'lang'
foreach ($d in @($DataDir, $AssetsDir, $LangDir)) {
    if (-not (Test-Path $d)) { New-Item -ItemType Directory -Force -Path $d | Out-Null }
}
$StateFile  = Join-Path $DataDir 'power-state.json'
$LockFile   = Join-Path $DataDir 'power-state.lock'
$ConfigFile = Join-Path $DataDir 'config.json'
$IconFile   = Join-Path $AssetsDir 'no-sleep.ico'
$TempPlanName = 'No Sleep (Temp)'
$AppVersion = '1.2.7'
$script:ModeSpecified = $PSBoundParameters.ContainsKey('Mode')

# ============================ موتور زبان (i18n) ============================
$script:LangState = [pscustomobject]@{ Strings = $null; En = $null; Code = 'en'; Flow = 'LeftToRight' }

function Read-LangJson([string]$code) {
    $p = Join-Path $LangDir "$code.json"
    if (-not (Test-Path $p)) { return $null }
    try { return (Get-Content $p -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { return $null }
}

function Get-LangCodes {
    $list = @()
    if (Test-Path $LangDir) {
        foreach ($f in (Get-ChildItem $LangDir -Filter '*.json' | Sort-Object Name)) {
            $list += $f.BaseName
        }
    }
    if ($list.Count -eq 0) { $list = @('en') }
    return $list
}

function Set-Language([string]$code) {
    if (-not $script:LangState.En) { $script:LangState.En = (Read-LangJson 'en') }
    $lang = Read-LangJson $code
    if (-not $lang) { $lang = $script:LangState.En; $code = 'en' }
    $script:LangState.Strings = $lang
    $script:LangState.Code = $code
    $flow = 'LeftToRight'
    if ($lang._meta -and $lang._meta.flow) { $flow = [string]$lang._meta.flow }
    $script:LangState.Flow = $flow
}

function Get-Flow { return $script:LangState.Flow }
function Get-LangCode { return $script:LangState.Code }

function T([string]$key) {
    $cur = $script:LangState.Strings
    if ($cur) { $v = $cur.$key; if ($null -ne $v -and "$v" -ne '') { return "$v" } }
    $en = $script:LangState.En
    if ($en) { $v2 = $en.$key; if ($null -ne $v2 -and "$v2" -ne '') { return "$v2" } }
    return $key
}

function TF([string]$key, $values) {
    $s = T $key
    if ($null -ne $values) {
        $arr = @($values)
        try { return ($s -f $arr) } catch { return $s }
    }
    return $s
}

function Detect-Lang {
    try {
        $c = [System.Globalization.CultureInfo]::CurrentUICulture.Name
        if ($c -like 'fa*') { return 'fa' }
    } catch { }
    return 'en'
}

# ---- تنظیمات ----
function Get-Config {
    $default = [pscustomobject]@{ Mode = 'Full'; MonitorMinutes = 0; Language = '' }
    if (-not (Test-Path $ConfigFile)) { return $default }
    try {
        $c = Get-Content $ConfigFile -Raw -Encoding UTF8 | ConvertFrom-Json
        $mode = if ($c.Mode -in @('Full', 'SystemOnly')) { $c.Mode } else { 'Full' }
        $minutes = 0
        if ("$($c.MonitorMinutes)" -match '^\d+$') { $minutes = [int]$c.MonitorMinutes }
        $lang = if ($c.Language) { [string]$c.Language } else { '' }
        return [pscustomobject]@{ Mode = $mode; MonitorMinutes = $minutes; Language = $lang }
    } catch {
        return $default
    }
}

function Save-Config([string]$Mode, [int]$MonitorMinutes, [string]$Language) {
    $cur = Get-Config
    if (-not $Language) { $Language = $cur.Language }
    $tmp = "$ConfigFile.tmp"
    [pscustomobject]@{
        Mode           = $Mode
        MonitorMinutes = $MonitorMinutes
        Language       = $Language
    } | ConvertTo-Json | Set-Content $tmp -Encoding UTF8
    Move-Item $tmp $ConfigFile -Force
}

function Save-Language([string]$code) {
    $c = Get-Config
    Save-Config -Mode $c.Mode -MonitorMinutes $c.MonitorMinutes -Language $code
}

# ---- انتخاب زبان قبل از هر چیزی ----
$initialCfg = Get-Config
$initialLang = if ($initialCfg.Language) { $initialCfg.Language } else { Detect-Lang }
Set-Language $initialLang

# ============================ قفل سراسری ============================
$script:LockAcquired = $false
$script:LockStream = $null
function Acquire-Lock {
    for ($i = 0; $i -lt 8; $i++) {
        try {
            $script:LockStream = [System.IO.File]::Open($LockFile, [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
            $script:LockAcquired = $true
            return $true
        } catch { Start-Sleep -Milliseconds 300 }
    }
    return $false
}
function Release-Lock {
    if ($script:LockAcquired -and $script:LockStream) {
        $script:LockStream.Dispose(); $script:LockStream = $null; $script:LockAcquired = $false
    }
}

if (-not (Acquire-Lock)) {
    Add-Type -AssemblyName System.Windows.Forms
    [System.Windows.Forms.MessageBox]::Show((T 'lockBusy'), (T 'lockBusyTitle'),
        [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
    exit 0
}

# ============================ منطق powercfg ============================
function Test-IsAdmin {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-ActiveSchemeGuid {
    $output = powercfg /getactivescheme
    if ($output -match '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})') {
        return $Matches[1].ToLowerInvariant()
    }
    throw 'Failed to read the current power scheme GUID.'
}

function Get-SavedState {
    if (-not (Test-Path $StateFile)) { return $null }
    try {
        $saved = Get-Content $StateFile -Raw -Encoding UTF8 | ConvertFrom-Json
        if (
            $saved.OriginalGuid -notmatch '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' -or
            $saved.TempGuid -notmatch '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
        ) { throw 'Saved state GUID is invalid.' }
        if (-not $saved.Mode) { $saved | Add-Member -NotePropertyName Mode -NotePropertyValue 'Full' }
        if ($null -eq $saved.MonitorMinutes) { $saved | Add-Member -NotePropertyName MonitorMinutes -NotePropertyValue 0 }
        if ($saved.PSObject.Properties.Name -notcontains 'OrigMonitorAC') { $saved | Add-Member -NotePropertyName OrigMonitorAC -NotePropertyValue $null }
        if ($saved.PSObject.Properties.Name -notcontains 'OrigMonitorDC') { $saved | Add-Member -NotePropertyName OrigMonitorDC -NotePropertyValue $null }
        return $saved
    } catch {
        throw "State file is corrupt or invalid; operation aborted: $_"
    }
}

function Write-SavedState([string]$OriginalGuid, [string]$TempGuid, [string]$Mode = 'Full', [int]$MonitorMinutes = 0, $OrigMonitorAC = $null, $OrigMonitorDC = $null) {
    $tmp = "$StateFile.tmp"
    $obj = [ordered]@{
        OriginalGuid   = $OriginalGuid
        TempGuid       = $TempGuid
        Mode           = $Mode
        MonitorMinutes = $MonitorMinutes
        StartedAt      = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    }
    if ($null -ne $OrigMonitorAC) { $obj['OrigMonitorAC'] = $OrigMonitorAC }
    if ($null -ne $OrigMonitorDC) { $obj['OrigMonitorDC'] = $OrigMonitorDC }
    [pscustomobject]$obj | ConvertTo-Json | Set-Content $tmp -Encoding UTF8
    Move-Item $tmp $StateFile -Force
}

function Invoke-PowerCfg([string[]]$Arguments) {
    $output = & powercfg @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) { throw "powercfg error $($Arguments -join ' '):`n$output" }
    return $output
}

# خواندن تایم‌اوت خاموشی مانیتور یک پلن (به دقیقه). $line = 'AC' یا 'DC'
# توجه: خروجی /query به ثانیه است، اما /change به دقیقه؛ اینجا تبدیل می‌کنیم. 0 = Never
function Get-MonitorTimeout([string]$guid, [string]$line) {
    try {
        $q = powercfg /query $guid SUB_VIDEO VIDEOIDLE 2>&1 | Out-String
        $re = "Current $line Power Setting Index\s*:\s*0x([0-9a-fA-F]+)"
        if ($q -match $re) {
            $sec = [Convert]::ToInt32($Matches[1], 16)
            if ($sec -eq 0) { return 0 }
            return [int][Math]::Ceiling($sec / 60)
        }
    } catch { }
    return $null
}

function Resolve-Options {
    $config = Get-Config
    $resolvedMode = if ($script:ModeSpecified) { $Mode } else { $config.Mode }
    $resolvedMinutes = if ($MonitorMinutes -ge 0) { $MonitorMinutes } else { [int]$config.MonitorMinutes }
    return [pscustomobject]@{ Mode = $resolvedMode; MonitorMinutes = $resolvedMinutes }
}

function Start-NoSleep([string]$Mode = 'Full', [int]$MonitorMinutes = 0) {
    $saved = Get-SavedState
    if ($saved) {
        return [pscustomobject]@{ Ok = $true; Message = (TF 'msgAlreadyOn' @($saved.StartedAt)) }
    }
    $original = Get-ActiveSchemeGuid
    $origAC = Get-MonitorTimeout $original 'AC'
    $origDC = Get-MonitorTimeout $original 'DC'
    # در حالت System-only با زمان صفر، به هر دو مقدار اصلی (AC و DC) نیاز داریم؛
    # اگر حتی یکی قابل‌خواندن نبود، پیش از ساخت پلن موقت متوقف می‌شویم (هیچ حدسی اعمال نمی‌شود).
    if ($Mode -eq 'SystemOnly' -and $MonitorMinutes -eq 0 -and ($null -eq $origAC -or $null -eq $origDC)) {
        throw 'Could not read the original monitor timeout (AC/DC); nothing was changed.'
    }
    $dupOutput = Invoke-PowerCfg @('/duplicatescheme', $original)
    if ($dupOutput -notmatch '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})') {
        throw 'Failed to create the temporary plan.'
    }
    $temp = $Matches[1].ToLowerInvariant()
    Write-SavedState -OriginalGuid $original -TempGuid $temp -Mode $Mode -MonitorMinutes $MonitorMinutes -OrigMonitorAC $origAC -OrigMonitorDC $origDC
    try {
        $description = if ($Mode -eq 'Full') { 'Full: system + display always on' } else { "SystemOnly: system awake, display timeout $MonitorMinutes min (0 = original)" }
        Invoke-PowerCfg @('/changename', $temp, $TempPlanName, $description) | Out-Null
        Invoke-PowerCfg @('/s', $temp) | Out-Null
        Invoke-PowerCfg @('/change', 'standby-timeout-ac', '0') | Out-Null
        Invoke-PowerCfg @('/change', 'standby-timeout-dc', '0') | Out-Null
        Invoke-PowerCfg @('/change', 'hibernate-timeout-ac', '0') | Out-Null
        Invoke-PowerCfg @('/change', 'hibernate-timeout-dc', '0') | Out-Null
        if ($Mode -eq 'Full') {
            Invoke-PowerCfg @('/change', 'monitor-timeout-ac', '0') | Out-Null
            Invoke-PowerCfg @('/change', 'monitor-timeout-dc', '0') | Out-Null
            $msg = T 'msgStartedFull'
        } elseif ($MonitorMinutes -gt 0) {
            Invoke-PowerCfg @('/change', 'monitor-timeout-ac', "$MonitorMinutes") | Out-Null
            Invoke-PowerCfg @('/change', 'monitor-timeout-dc', "$MonitorMinutes") | Out-Null
            $msg = TF 'msgStartedSystemMin' @($MonitorMinutes)
        } else {
            # زمان صفر = همان زمان اصلی مانیتور؛ چون پلن موقت از پلن اصلی کپی شده،
            # تایم‌اوت مانیتور دست‌نخورده و برابر مقدار اصلی است. هیچ مقدار حدسی اعمال نمی‌شود.
            $orig = if ($null -ne $origAC) { $origAC } elseif ($null -ne $origDC) { $origDC } else { $null }
            $msg = if ($null -ne $orig) { TF 'msgStartedSystemOrig' @($orig) } else { T 'msgStartedSystem' }
        }
        Write-SavedState -OriginalGuid $original -TempGuid $temp -Mode $Mode -MonitorMinutes $MonitorMinutes -OrigMonitorAC $origAC -OrigMonitorDC $origDC
        return [pscustomobject]@{ Ok = $true; Message = $msg }
    } catch {
        $cleaned = $true
        try { Invoke-PowerCfg @('/s', $original) | Out-Null } catch { $cleaned = $false }
        try { Invoke-PowerCfg @('/delete', $temp) | Out-Null } catch { $cleaned = $false }
        # فقط وقتی پاکسازی کامل بود فایل وضعیت حذف شود؛ وگرنه برای تلاش مجدد بماند
        if ($cleaned) { Remove-Item $StateFile -Force -ErrorAction SilentlyContinue }
        throw
    }
}

function Restore-OriginalState {
    $saved = Get-SavedState
    if (-not $saved) { return [pscustomobject]@{ Ok = $true; Message = (T 'msgWasOff') } }
    try { Invoke-PowerCfg @('/s', $saved.OriginalGuid) | Out-Null }
    catch { throw "Failed to activate the original plan: $_" }
    try {
        $plans = Invoke-PowerCfg @('/list') | Out-String
        if ($plans -match [regex]::Escape($saved.TempGuid)) { Invoke-PowerCfg @('/delete', $saved.TempGuid) | Out-Null }
        Remove-Item $StateFile -Force
        return [pscustomobject]@{ Ok = $true; Message = (T 'msgRestored') }
    } catch {
        return [pscustomobject]@{ Ok = $false; Message = (T 'msgRestoreKeepTemp') }
    }
}

function Update-ActivePlan([string]$Mode, [int]$MonitorMinutes) {
    $saved = Get-SavedState
    if (-not $saved) { return }
    if ($Mode -eq 'Full') {
        Invoke-PowerCfg @('/change', 'monitor-timeout-ac', '0') | Out-Null
        Invoke-PowerCfg @('/change', 'monitor-timeout-dc', '0') | Out-Null
    } elseif ($MonitorMinutes -gt 0) {
        Invoke-PowerCfg @('/change', 'monitor-timeout-ac', "$MonitorMinutes") | Out-Null
        Invoke-PowerCfg @('/change', 'monitor-timeout-dc', "$MonitorMinutes") | Out-Null
    } else {
        # زمان صفر = بازگشت تایم‌اوت مانیتور به مقدار پلن اصلی.
        # هر دو مقدار AC و DC باید معتبر باشند؛ اگر حتی یکی نبود، هیچ تغییری اعمال نمی‌شود و خطا گزارش می‌گردد.
        if ($null -eq $saved.OrigMonitorAC -or $null -eq $saved.OrigMonitorDC) {
            throw 'Original monitor timeout (AC/DC) is incomplete; refusing to guess. Nothing was changed.'
        }
        # مقدار فعلی را برای بازگشت در صورت شکست نگه می‌داریم.
        $prevAC = Get-MonitorTimeout 'SCHEME_CURRENT' 'AC'
        $prevDC = Get-MonitorTimeout 'SCHEME_CURRENT' 'DC'
        $appliedAC = $false
        $appliedDC = $false
        try {
            Invoke-PowerCfg @('/change', 'monitor-timeout-ac', "$($saved.OrigMonitorAC)") | Out-Null
            $appliedAC = $true
            Invoke-PowerCfg @('/change', 'monitor-timeout-dc', "$($saved.OrigMonitorDC)") | Out-Null
            $appliedDC = $true
        } catch {
            $origErr = $_.Exception.Message
            $rollbackErrors = @()
            # بازگشت به ترتیب معکوس؛ هر مقدار اعمال‌شده به مقدار قبلی‌اش برمی‌گردد
            if ($appliedDC -and $null -ne $prevDC) {
                try { Invoke-PowerCfg @('/change', 'monitor-timeout-dc', "$prevDC") | Out-Null }
                catch { $rollbackErrors += "DC rollback failed: $($_.Exception.Message)" }
            }
            if ($appliedAC -and $null -ne $prevAC) {
                try { Invoke-PowerCfg @('/change', 'monitor-timeout-ac', "$prevAC") | Out-Null }
                catch { $rollbackErrors += "AC rollback failed: $($_.Exception.Message)" }
            }
            if ($rollbackErrors.Count -gt 0) {
                # خطای اصلی حفظ و به خطای بازگشت افزوده می‌شود؛ هیچ خطایی نادیده گرفته نمی‌شود
                throw ("Monitor timeout change failed AND rollback was incomplete; the power plan may NOT be fully restored. Original error: $origErr. $($rollbackErrors -join ' | ')")
            }
            throw $origErr
        }
    }
    Write-SavedState -OriginalGuid $saved.OriginalGuid -TempGuid $saved.TempGuid -Mode $Mode -MonitorMinutes $MonitorMinutes -OrigMonitorAC $saved.OrigMonitorAC -OrigMonitorDC $saved.OrigMonitorDC
}

function Get-StatusInfo {
    $saved = Get-SavedState
    $config = Get-Config
    [pscustomobject]@{ Active = (Get-ActiveSchemeGuid); Saved = $saved; Config = $config }
}

# ============================ رابط گرافیکی WPF ============================
function New-AwakeGui {
    Add-Type -AssemblyName PresentationFramework
    Add-Type -AssemblyName PresentationCore

    [xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Wake Guard" Width="460" Height="640"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        ResizeMode="NoResize" WindowStartupLocation="CenterScreen"
        FlowDirection="RightToLeft" UseLayoutRounding="True"
        TextOptions.TextFormattingMode="Display" FontFamily="Tahoma, Segoe UI">
  <Border CornerRadius="22" BorderThickness="1" BorderBrush="#33FFFFFF">
    <Border.Background>
      <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
        <GradientStop Color="#0F172A" Offset="0"/>
        <GradientStop Color="#1E1B4B" Offset="0.55"/>
        <GradientStop Color="#3B2F73" Offset="1"/>
      </LinearGradientBrush>
    </Border.Background>
    <Border.Effect>
      <DropShadowEffect BlurRadius="34" ShadowDepth="0" Opacity="0.65" Color="#000000"/>
    </Border.Effect>
    <Grid Margin="24,18,24,20">
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="*"/>
        <RowDefinition Height="Auto"/>
      </Grid.RowDefinitions>

      <!-- هدر -->
      <Grid Grid.Row="0" x:Name="HeaderBar">
        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
          <Border Width="40" Height="40" CornerRadius="12" Background="#22FFFFFF">
            <TextBlock Text="&#9789;" Foreground="#FFD166" FontSize="22"
                       HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border>
          <StackPanel Margin="12,0,0,0" VerticalAlignment="Center">
            <TextBlock x:Name="AppTitleText" Text="Wake Guard" Foreground="White" FontSize="20" FontWeight="Bold"/>
            <TextBlock x:Name="SubtitleText" Text="Keep Windows awake" Foreground="#9FB0D8" FontSize="11"/>
          </StackPanel>
        </StackPanel>
        <ComboBox x:Name="LangBox" Width="104" Height="28" HorizontalAlignment="Right" VerticalAlignment="Top"
                  Margin="0,2,44,0" Foreground="#0F172A" FontSize="12"/>
        <Button x:Name="CloseBtn" Content="&#10005;" Width="30" Height="30"
                HorizontalAlignment="Right" VerticalAlignment="Top" Margin="0,0,2,0" Cursor="Hand"
                Foreground="#9FB0D8" Background="Transparent" BorderThickness="0" FontSize="14"/>
      </Grid>

      <!-- کارت وضعیت -->
      <Border Grid.Row="1" Margin="0,18,0,0" CornerRadius="16" Background="#22000000" Padding="16,14">
        <Grid>
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="*"/>
          </Grid.ColumnDefinitions>
          <Ellipse x:Name="StatusDot" Grid.Column="0" Width="16" Height="16" VerticalAlignment="Center" Fill="#22C55E"/>
          <StackPanel Grid.Column="1" Margin="14,0,0,0" VerticalAlignment="Center">
            <TextBlock x:Name="StatusText" Text="Inactive" Foreground="White" FontSize="18" FontWeight="Bold"/>
            <TextBlock x:Name="DetailText" Text="" Foreground="#9FB0D8" FontSize="12" Margin="0,3,0,0"/>
          </StackPanel>
        </Grid>
      </Border>

      <!-- کلید روشن/خاموش -->
      <Border Grid.Row="2" Margin="0,20,0,0" CornerRadius="16" Background="#1AFFFFFF" Height="86"
              x:Name="ToggleArea" Cursor="Hand">
        <Grid>
          <TextBlock x:Name="ToggleLabelText" Text="Keep-awake mode" Foreground="White" FontSize="16" FontWeight="SemiBold"
                     VerticalAlignment="Center" Margin="0,0,20,0" HorizontalAlignment="Right"/>
          <Border x:Name="ToggleTrack" Width="118" Height="58" CornerRadius="29"
                  HorizontalAlignment="Left" VerticalAlignment="Center" Margin="20,0,0,0" Background="#3A4663">
            <Ellipse x:Name="ToggleThumb" Width="46" Height="46" Fill="White"
                     HorizontalAlignment="Left" VerticalAlignment="Center" Margin="6,0,0,0">
              <Ellipse.RenderTransform>
                <TranslateTransform x:Name="ThumbShift" X="0"/>
              </Ellipse.RenderTransform>
            </Ellipse>
          </Border>
        </Grid>
      </Border>

      <!-- انتخاب حالت -->
      <Border Grid.Row="3" Margin="0,18,0,0" CornerRadius="16" Background="#14FFFFFF" Padding="16,14">
        <StackPanel>
          <TextBlock x:Name="ModeSectionText" Text="Awake type" Foreground="#9FB0D8" FontSize="12" Margin="0,0,0,10"/>
          <RadioButton x:Name="ModeFull" GroupName="mode" Foreground="White" FontSize="14" IsChecked="True" Margin="0,0,0,8">
            <StackPanel Orientation="Horizontal">
              <TextBlock x:Name="ModeFullText" Text="Everything on" FontWeight="SemiBold"/>
              <TextBlock x:Name="ModeFullSubText" Text="  (system + monitor)" Foreground="#9FB0D8"/>
            </StackPanel>
          </RadioButton>
          <RadioButton x:Name="ModeSystem" GroupName="mode" Foreground="White" FontSize="14">
            <TextBlock x:Name="ModeSystemText" Text="System only" FontWeight="SemiBold"/>
          </RadioButton>
          <StackPanel x:Name="SystemRow" Orientation="Horizontal" Margin="24,2,0,0">
            <TextBlock x:Name="ModeSystemSubText" Text="Monitor off after" Foreground="#9FB0D8" VerticalAlignment="Center"/>
            <TextBox x:Name="MinBox" Width="58" Margin="8,0,0,0" Text="10" TextAlignment="Center"
                     VerticalContentAlignment="Center" Height="28" Background="#22000000" Foreground="White"
                     BorderBrush="#3A4663" CaretBrush="White"/>
            <TextBlock x:Name="UnitText" Text="min" Foreground="#9FB0D8" Margin="6,0,0,0" VerticalAlignment="Center"/>
          </StackPanel>
          <TextBlock x:Name="ZeroHintText" Text="" Foreground="#8FA0CC" FontSize="11" Margin="24,3,0,0"
                     TextWrapping="Wrap" Visibility="Collapsed"/>
          <Button x:Name="ApplyBtn" Content="Save" Margin="0,14,0,0" Height="40" Cursor="Hand"
                  Foreground="#0F172A" FontWeight="Bold" FontSize="14" BorderThickness="0">
            <Button.Template>
              <ControlTemplate TargetType="Button">
                <Border CornerRadius="12" Background="#E2E8F0">
                  <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                </Border>
              </ControlTemplate>
            </Button.Template>
          </Button>
        </StackPanel>
      </Border>

      <TextBlock Grid.Row="5" x:Name="MsgText" Text="" Foreground="#CBD5F5" FontSize="12"
                 TextWrapping="Wrap" Margin="0,14,0,0" HorizontalAlignment="Center" TextAlignment="Center"/>
    </Grid>
  </Border>
</Window>
'@

    $reader = [System.Xml.XmlNodeReader]$xaml
    $window = [Windows.Markup.XamlReader]::Load($reader)

    $appTitle = $window.FindName('AppTitleText')
    $subtitle = $window.FindName('SubtitleText')
    $statusDot = $window.FindName('StatusDot')
    $statusText = $window.FindName('StatusText')
    $detailText = $window.FindName('DetailText')
    $toggleLabel = $window.FindName('ToggleLabelText')
    $toggleArea = $window.FindName('ToggleArea')
    $toggleTrack = $window.FindName('ToggleTrack')
    $thumbShift = $window.FindName('ThumbShift')
    $modeSection = $window.FindName('ModeSectionText')
    $modeFull = $window.FindName('ModeFull')
    $modeFullText = $window.FindName('ModeFullText')
    $modeFullSubText = $window.FindName('ModeFullSubText')
    $modeSystem = $window.FindName('ModeSystem')
    $modeSystemText = $window.FindName('ModeSystemText')
    $modeSystemSubText = $window.FindName('ModeSystemSubText')
    $systemRow = $window.FindName('SystemRow')
    $unitText = $window.FindName('UnitText')
    $zeroHint = $window.FindName('ZeroHintText')
    $minBox = $window.FindName('MinBox')
    $applyBtn = $window.FindName('ApplyBtn')
    $closeBtn = $window.FindName('CloseBtn')
    $langBox = $window.FindName('LangBox')
    $msgText = $window.FindName('MsgText')
    $headerBar = $window.FindName('HeaderBar')

    # capture توابع سراسری برای استفاده در closureها
    $fnGetSaved = ${function:Get-SavedState}
    $fnGetConfig = ${function:Get-Config}
    $fnSaveCfg = ${function:Save-Config}
    $fnStart = ${function:Start-NoSleep}
    $fnRestore = ${function:Restore-OriginalState}
    $fnUpdate = ${function:Update-ActivePlan}
    $fnT = ${function:T}
    $fnTF = ${function:TF}
    $fnSetLang = ${function:Set-Language}
    $fnSaveLang = ${function:Save-Language}
    $fnGetCode = ${function:Get-LangCode}
    $fnGetFlow = ${function:Get-Flow}
    $fnCodes = ${function:Get-LangCodes}
    $ver = $AppVersion

    $st = [pscustomobject]@{ Ready = $false }

    $ApplyTexts = {
        $window.FlowDirection = [System.Windows.FlowDirection]$(& $fnGetFlow)
        $window.Title = & $fnT 'windowTitle'
        $appTitle.Text = & $fnT 'appTitle'
        $subtitle.Text = ((& $fnT 'subtitle') + '   •   v' + $ver)
        $toggleLabel.Text = & $fnT 'toggleLabel'
        $modeSection.Text = & $fnT 'modeSection'
        $modeFullText.Text = & $fnT 'modeFull'
        $modeFullSubText.Text = ('  ' + (& $fnT 'modeFullSub'))
        $modeSystemText.Text = & $fnT 'modeSystem'
        $modeSystemSubText.Text = & $fnT 'modeSystemSub'
        $unitText.Text = & $fnT 'unitMinutes'
        $zeroHint.Text = & $fnT 'zeroHint'
        $applyBtn.Content = & $fnT 'applyBtn'
        $msgText.Text = ''
    }.GetNewClosure()

    $Refresh = {
        $saved = & $fnGetSaved
        if ($saved) {
            $statusDot.Fill = [System.Windows.Media.SolidColorBrush]::new([System.Windows.Media.Color]::FromArgb(255, 34, 197, 94))
            $statusText.Text = & $fnT 'statusActive'
            $toggleTrack.Background = [System.Windows.Media.SolidColorBrush]::new([System.Windows.Media.Color]::FromArgb(255, 34, 197, 94))
            $thumbShift.X = 60
            $modeLabel = if ($saved.Mode -eq 'Full') { & $fnT 'modeLabelFull' } elseif ([int]$saved.MonitorMinutes -gt 0) { & $fnTF 'modeLabelSystemMin' @([int]$saved.MonitorMinutes) } else { & $fnT 'modeLabelSystem' }
            $detailText.Text = ((& $fnTF 'startedSince' @($saved.StartedAt)) + '   •   ' + $modeLabel)
        } else {
            $statusDot.Fill = [System.Windows.Media.SolidColorBrush]::new([System.Windows.Media.Color]::FromArgb(255, 100, 116, 139))
            $statusText.Text = & $fnT 'statusInactive'
            $toggleTrack.Background = [System.Windows.Media.SolidColorBrush]::new([System.Windows.Media.Color]::FromArgb(255, 58, 70, 99))
            $thumbShift.X = 0
            $detailText.Text = & $fnT 'hintIdle'
        }
    }.GetNewClosure()

    $CurrentMode = {
        $m = if ($modeSystem.IsChecked) { 'SystemOnly' } else { 'Full' }
        $mins = 0
        if ($m -eq 'SystemOnly') { if ("$($minBox.Text)" -match '^\d+$') { $mins = [int]$minBox.Text } else { $mins = 0 } }
        return [pscustomobject]@{ Mode = $m; MonitorMinutes = $mins }
    }.GetNewClosure()

    $RunSafe = {
        param($Block)
        try {
            $r = & $Block
            if ($r -and $r.Message) {
                $msgText.Text = $r.Message
                if ($r.PSObject.Properties.Name -contains 'Ok' -and -not $r.Ok) {
                    $msgText.Foreground = [System.Windows.Media.SolidColorBrush]::new([System.Windows.Media.Color]::FromArgb(255, 248, 113, 113))
                } else {
                    $msgText.Foreground = [System.Windows.Media.SolidColorBrush]::new([System.Windows.Media.Color]::FromArgb(255, 203, 213, 245))
                }
            }
            & $Refresh
        } catch {
            $msgText.Text = (& $fnTF 'msgError' @([string]$_))
            $msgText.Foreground = [System.Windows.Media.SolidColorBrush]::new([System.Windows.Media.Color]::FromArgb(255, 248, 113, 113))
        }
    }.GetNewClosure()

    $ApplyMode = {
        $c = & $CurrentMode
        $saved = & $fnGetSaved
        if ($saved) {
            & $fnUpdate -Mode $c.Mode -MonitorMinutes $c.MonitorMinutes
            & $fnSaveCfg -Mode $c.Mode -MonitorMinutes $c.MonitorMinutes -Language (& $fnGetCode)
            if ($c.Mode -eq 'Full') { [pscustomobject]@{ Ok = $true; Message = (& $fnT 'msgAppliedFull') } }
            elseif ($c.MonitorMinutes -gt 0) { [pscustomobject]@{ Ok = $true; Message = (& $fnTF 'msgAppliedSystemMin' @($c.MonitorMinutes)) } }
            else {
                $orig = if ($null -ne $saved.OrigMonitorAC) { $saved.OrigMonitorAC } elseif ($null -ne $saved.OrigMonitorDC) { $saved.OrigMonitorDC } else { $null }
                if ($null -ne $orig) { [pscustomobject]@{ Ok = $true; Message = (& $fnTF 'msgAppliedSystemOrig' @($orig)) } }
                else { [pscustomobject]@{ Ok = $true; Message = (& $fnT 'msgAppliedSystem') } }
            }
        } else {
            & $fnSaveCfg -Mode $c.Mode -MonitorMinutes $c.MonitorMinutes -Language (& $fnGetCode)
            if ($c.Mode -eq 'Full') { [pscustomobject]@{ Ok = $true; Message = (& $fnT 'msgSavedFull') } }
            elseif ($c.MonitorMinutes -gt 0) { [pscustomobject]@{ Ok = $true; Message = (& $fnTF 'msgSavedSystemMin' @($c.MonitorMinutes)) } }
            else { [pscustomobject]@{ Ok = $true; Message = (& $fnT 'msgSavedSystem') } }
        }
    }.GetNewClosure()

    $toggleArea.Add_MouseLeftButtonDown({
        & $RunSafe {
            if (& $fnGetSaved) { & $fnRestore }
            else { $c = & $CurrentMode; & $fnSaveCfg -Mode $c.Mode -MonitorMinutes $c.MonitorMinutes -Language (& $fnGetCode); & $fnStart -Mode $c.Mode -MonitorMinutes $c.MonitorMinutes }
        }
    }.GetNewClosure())

    $applyBtn.Add_Click({ & $RunSafe { & $ApplyMode } }.GetNewClosure())

    $modeFull.Add_Checked({
        $minBox.IsEnabled = $false
        $systemRow.Opacity = 0.45
        $zeroHint.Visibility = [System.Windows.Visibility]::Collapsed
        if ($st.Ready) { & $RunSafe { & $ApplyMode } }
    }.GetNewClosure())
    $modeSystem.Add_Checked({
        $minBox.IsEnabled = $true
        $systemRow.Opacity = 1.0
        $zeroHint.Visibility = [System.Windows.Visibility]::Visible
        if ($st.Ready) { & $RunSafe { & $ApplyMode } }
    }.GetNewClosure())

    $minBox.Add_LostFocus({ if ($st.Ready -and $modeSystem.IsChecked) { & $RunSafe { & $ApplyMode } } }.GetNewClosure())
    $minBox.Add_KeyDown({ param($s, $e) if ($st.Ready -and $e.Key -eq [System.Windows.Input.Key]::Enter -and $modeSystem.IsChecked) { & $RunSafe { & $ApplyMode }; $e.Handled = $true } }.GetNewClosure())

    # ---- پر کردن لیست زبان‌ها ----
    $codes = & $fnCodes
    $idxCur = 0; $i = 0
    foreach ($code in $codes) {
        $obj = Read-LangJson $code
        $disp = if ($obj -and $obj._meta -and $obj._meta.language) { [string]$obj._meta.language } else { $code }
        $item = New-Object System.Windows.Controls.ComboBoxItem
        $item.Content = $disp
        $item.Tag = $code
        $langBox.Items.Add($item) | Out-Null
        if ($code -eq (& $fnGetCode)) { $idxCur = $i }
        $i++
    }
    $langBox.SelectedIndex = $idxCur

    $langBox.Add_SelectionChanged({
        if (-not $st.Ready) { return }
        $sel = $langBox.SelectedItem
        if (-not $sel) { return }
        $code = [string]$sel.Tag
        if ($code -ne (& $fnGetCode)) {
            & $fnSetLang $code
            & $fnSaveLang $code
            & $ApplyTexts
            & $Refresh
        }
    }.GetNewClosure())

    $minBox.IsEnabled = $false

    $closeBtn.Add_Click({ $window.Close() }.GetNewClosure())
    $headerBar.Add_MouseLeftButtonDown({ param($s, $e) if ($e.ChangedButton -eq 'Left' -and $e.ButtonState -eq 'Pressed') { $window.DragMove() } }.GetNewClosure())

    # ---- همگام‌سازی اولیه‌ی کنترل‌ها با تنظیم ----
    $config0 = & $fnGetConfig
    if ($config0.Mode -eq 'SystemOnly') {
        $modeSystem.IsChecked = $true
        $minBox.IsEnabled = $true
        $systemRow.Opacity = 1.0
        $zeroHint.Visibility = [System.Windows.Visibility]::Visible
    } else {
        $modeFull.IsChecked = $true
        $systemRow.Opacity = 0.45
        $zeroHint.Visibility = [System.Windows.Visibility]::Collapsed
    }
    if ([int]$config0.MonitorMinutes -gt 0) { $minBox.Text = "$($config0.MonitorMinutes)" }

    & $ApplyTexts
    $st.Ready = $true
    & $Refresh
    $window.ShowDialog() | Out-Null
}

# ============================ مسیر اجرا ============================
try {
    if ($Action -in @('Gui', 'Start', 'Restore', 'Toggle') -and -not (Test-IsAdmin)) {
        Release-Lock
        $argLine = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`" -Action $Action"
        if ($script:ModeSpecified) { $argLine += " -Mode $Mode" }
        if ($MonitorMinutes -ge 0) { $argLine += " -MonitorMinutes $MonitorMinutes" }
        Start-Process -FilePath 'powershell.exe' -ArgumentList $argLine -Verb RunAs -WindowStyle Hidden | Out-Null
        return
    }

    switch ($Action) {
        'Gui' { New-AwakeGui }
        'Start' { $o = Resolve-Options; $r = Start-NoSleep -Mode $o.Mode -MonitorMinutes $o.MonitorMinutes; Write-Host $r.Message }
        'Restore' { $r = Restore-OriginalState; Write-Host $r.Message }
        'Toggle' {
            if (Get-SavedState) { $r = Restore-OriginalState } else { $o = Resolve-Options; $r = Start-NoSleep -Mode $o.Mode -MonitorMinutes $o.MonitorMinutes }
            Write-Host $r.Message
        }
        'Status' {
            $info = Get-StatusInfo
            Write-Host "Keep-Awake v$AppVersion"
            Write-Host ("Active scheme: $($info.Active)")
            if ($info.Saved) { Write-Host ("Keep-awake: ON since $($info.Saved.StartedAt) ($($info.Saved.Mode))") } else { Write-Host 'Keep-awake: OFF' }
        }
    }
} finally {
    Release-Lock
}
