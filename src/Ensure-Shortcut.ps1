<#
.SYNOPSIS
    بررسی و بازسازی شرتکات دسکتاپ «No Sleep» در صورت نبود.

.DESCRIPTION
    این اسکریپت هیچ تسک زمان‌بندی‌شده یا سرویسی نمی‌سازد. فقط وقتی خودت اجرایش
    کنی، چک میکند شرتکات روی دسکتاپ وجود دارد یا نه؛ اگر نبود، با استفاده از
    Create-Shortcut.ps1 دوباره میسازدش.

.EXAMPLE
    .\Ensure-Shortcut.ps1            # اگر نبود بساز، اگر بود پیام بده
    .\Ensure-Shortcut.ps1 -Force     # همیشه دوباره بساز (تازه‌سازی)
#>
[CmdletBinding()]
param(
    [string]$ShortcutName = 'No Sleep',
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$Desktop = [Environment]::GetFolderPath('Desktop')
$ShortcutPath = Join-Path $Desktop "$ShortcutName.lnk"
$Maker = Join-Path $PSScriptRoot 'Create-Shortcut.ps1'

if (-not (Test-Path $Maker)) {
    throw "اسکریپت سازنده پیدا نشد: $Maker"
}

if ((Test-Path $ShortcutPath) -and -not $Force) {
    Write-Host "=) شرتکات از قبل وجود دارد: $ShortcutPath" -ForegroundColor Green
    Write-Host '   برای ساخت دوباره: .\Ensure-Shortcut.ps1 -Force' -ForegroundColor Gray
    return
}

if ($Force -and (Test-Path $ShortcutPath)) {
    Write-Host 'شرتکات موجود است؛ با -Force دوباره ساخته میشود...' -ForegroundColor Yellow
} else {
    Write-Host 'شرتکات روی دسکتاپ پیدا نشد؛ در حال ساخت...' -ForegroundColor Cyan
}

& $Maker -ShortcutName $ShortcutName
Write-Host "✓ اطمینان حاصل شد. شرتکات در مسیر: $ShortcutPath" -ForegroundColor Green
