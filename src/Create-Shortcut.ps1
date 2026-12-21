<#
.SYNOPSIS
    ایجاد شرتکات دسکتاپ + آیکون چندسایز سفارشی برای Keep-Awake.
.EXAMPLE
    .\Create-Shortcut.ps1
    .\Create-Shortcut.ps1 -RebuildIcon   # آیکون را هم دوباره بساز
#>
[CmdletBinding()]
param(
    [string]$ShortcutName = 'No Sleep',
    [switch]$RebuildIcon
)

$ErrorActionPreference = 'Stop'
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$AssetsDir = Join-Path $ProjectRoot 'assets'
$Script = Join-Path $PSScriptRoot 'Keep-Awake.ps1'
$IconFile = Join-Path $AssetsDir 'no-sleep.ico'
$Desktop = [Environment]::GetFolderPath('Desktop')
$ShortcutPath = Join-Path $Desktop "$ShortcutName.lnk"

if (-not (Test-Path $Script)) { throw "اسکریپت پیدا نشد: $Script" }

# ---- ساخت آیکون چندسایز (16/32/48/64/256) اگر نبود یا -RebuildIcon ----
function New-AwakeIcon([string]$path) {
    Add-Type -AssemblyName System.Drawing
    function Draw([int]$size) {
        $bmp = New-Object System.Drawing.Bitmap $size, $size
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.Clear([System.Drawing.Color]::Transparent)
        $pad = [int]([Math]::Max(1, $size*0.04))
        $brush = New-Object System.Drawing.Drawing2D.LinearGradientBrush (
            (New-Object System.Drawing.Rectangle 0,0,$size,$size),
            [System.Drawing.Color]::FromArgb(255,30,27,75),
            [System.Drawing.Color]::FromArgb(255,59,47,115),
            [System.Drawing.Drawing2D.LinearGradientMode]::ForwardDiagonal)
        $g.FillEllipse($brush,$pad,$pad,($size-2*$pad),($size-2*$pad)); $brush.Dispose()
        $mb = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255,255,209,102))
        $cx=[int]($size*0.42); $cy=[int]($size*0.5); $r=[int]($size*0.26)
        $g.FillEllipse($mb,($cx-$r),($cy-$r),(2*$r),(2*$r)); $mb.Dispose()
        $cut = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255,40,38,92))
        $ox=[int]($size*0.1); $oy=-[int]($size*0.06)
        $g.FillEllipse($cut,($cx-$r+$ox),($cy-$r+$oy),(2*$r),(2*$r)); $cut.Dispose()
        $sb = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255,255,255,255))
        $st=[int]([Math]::Max(2,$size*0.05))
        $g.FillEllipse($sb,[int]($size*0.66),[int]($size*0.26),$st,$st)
        $g.FillEllipse($sb,[int]($size*0.74),[int]($size*0.40),[int]($st*0.7),[int]($st*0.7))
        $sb.Dispose()
        if ($size -ge 32) {
            $fs=[float]($size*0.34)
            $font=New-Object System.Drawing.Font('Segoe UI',$fs,[System.Drawing.FontStyle]::Bold,[System.Drawing.GraphicsUnit]::Pixel)
            $zb=New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255,255,255,255))
            $sf=New-Object System.Drawing.StringFormat; $sf.Alignment='Center'; $sf.LineAlignment='Center'
            $rbox=New-Object System.Drawing.RectangleF ([float]($size*0.55),[float]($size*0.5),[float]($size*0.45),[float]($size*0.45))
            $g.DrawString('Z',$font,$zb,$rbox,$sf); $font.Dispose();$zb.Dispose();$sf.Dispose()
        }
        $g.Dispose(); return $bmp
    }
    $sizes = 16,32,48,64,256
    $pngs = @()
    foreach ($s in $sizes) {
        $bmp = Draw $s
        $ms = New-Object System.IO.MemoryStream
        $bmp.Save($ms,[System.Drawing.Imaging.ImageFormat]::Png)
        $pngs += ,@($s,$ms.ToArray()); $ms.Dispose(); $bmp.Dispose()
    }
    $out = New-Object System.IO.MemoryStream
    $w = New-Object System.IO.BinaryWriter($out)
    $w.Write([UInt16]0); $w.Write([UInt16]1); $w.Write([UInt16]$pngs.Count)
    $offset = 6 + 16*$pngs.Count
    foreach ($e in $pngs) {
        $s=$e[0]; $d=$e[1]
        $wb = if ($s -ge 256) {0} else {$s}; $hb = if ($s -ge 256) {0} else {$s}
        $w.Write([byte]$wb); $w.Write([byte]$hb); $w.Write([byte]0); $w.Write([byte]0)
        $w.Write([UInt16]1); $w.Write([UInt16]32); $w.Write([Int32]$d.Length); $w.Write([Int32]$offset)
        $offset += $d.Length
    }
    foreach ($e in $pngs) { $w.Write($e[1]) }
    $w.Flush(); [System.IO.File]::WriteAllBytes($path,$out.ToArray()); $w.Dispose(); $out.Dispose()
}

if ($RebuildIcon -or -not (Test-Path $IconFile)) {
    New-AwakeIcon $IconFile
    Write-Host "OK آیکون چندسایز ساخته شد: $IconFile" -ForegroundColor Green
}

# ---- ساخت شرتکات ----
$WScriptShell = New-Object -ComObject WScript.Shell
$shortcut = $WScriptShell.CreateShortcut($ShortcutPath)
$shortcut.TargetPath = 'powershell.exe'
# -WindowStyle Hidden => پنجره‌ی کنسول سیاه نمایش داده نمی‌شود؛ فقط UI گرافیکی
$shortcut.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$Script`" -Action Gui"
$shortcut.WorkingDirectory = $PSScriptRoot
$shortcut.IconLocation = "$IconFile,0"
$shortcut.Description = 'روشن/خاموش حالت عدم خواب ویندوز (رابط گرافیکی)'
$shortcut.Save()

# ---- تازه‌سازی کش آیکون تا آیکون جدید فوراً دیده شود ----
try {
    Add-Type -TypeDefinition 'using System;using System.Runtime.InteropServices;public static class ICache{[DllImport("shell32.dll")]public static extern void SHChangeNotify(int e,long f,IntPtr a,IntPtr b);public static void Refresh(){SHChangeNotify(0x08000000,0,IntPtr.Zero,IntPtr.Zero);}}'
    [ICache]::Refresh()
} catch { }

Write-Host "OK شرتکات دسکتاپ ساخته شد: $ShortcutPath" -ForegroundColor Green
Write-Host '  هر بار کلیک: پنجره‌ی گرافیکی نگهبان بیداری باز میشود' -ForegroundColor Gray
