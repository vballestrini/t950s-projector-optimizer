# Undoes what otimizar-t950s.ps1 changed, using the snapshot it saved in .\backup
#
# Usage:
#   .\restaurar-t950s.ps1                  # settings, DNS and disabled packages back to the original
#   .\restaurar-t950s.ps1 -ResetCompile    # also discard the native compilation (slow)
param(
  [string]$Serial,
  [string]$Ip,
  [switch]$ResetCompile
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'lib\Projector.psm1') -Force

$backupFolder = Join-Path $PSScriptRoot 'backup'
$disabledLog = Join-Path $backupFolder 'disabled-by-optimizer.txt'
$vendorHome = 'com.htc.htclauncherhighenglishd08/com.htc.activity.HomeActivity'
$touchedSettings = 'window_animation_scale', 'transition_animation_scale', 'animator_duration_scale',
                   'private_dns_mode', 'private_dns_specifier', 'ntp_server'

try {
  if (-not (Test-Path (Join-Path $backupFolder 'settings-global.txt'))) {
    throw "No backup found in ${backupFolder}: nothing to restore."
  }
  Connect-Projector $Serial $Ip

  foreach ($name in $touchedSettings) { Set-GlobalSetting $name (Get-BackupSetting $backupFolder $name) }
  Write-Host 'Animations and DNS restored to their original values'

  if (Test-Path $disabledLog) {
    foreach ($package in (Get-Content $disabledLog | Where-Object { $_ } | Select-Object -Unique)) {
      Write-Host "Re-enabling ${package}: $(Invoke-ProjectorShell "pm enable $package")"
    }
    Remove-Item $disabledLog -Confirm:$false
  }
  # The vendor launcher may have been disabled in favor of Projectivy: make it the home screen again.
  Invoke-ProjectorShell "cmd package set-home-activity $vendorHome" | Out-Null
  Write-Host 'Original home screen (HTC launcher) restored'

  if ($ResetCompile) {
    Write-Host 'Discarding native compilation (this takes a while)...'
    Invoke-ProjectorShell 'cmd package compile --reset -a' | Out-Null
  }
  Write-Host 'Done. Restart the projector.' -ForegroundColor Green
} catch {
  Write-Host $_.Exception.Message -ForegroundColor Red
  exit 1
}
