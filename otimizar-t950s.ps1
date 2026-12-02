# Speeds up the T950S projector (Amlogic T950S, Android 13, model t950s_be311) over ADB.
# Every change is reversible with .\restaurar-t950s.ps1
#
# Usage:
#   .\otimizar-t950s.ps1                      # USB, only device attached
#   .\otimizar-t950s.ps1 -Ip 192.168.0.15     # over the network
#   .\otimizar-t950s.ps1 -BlockAds            # also block ad and tracking domains with Private DNS
#
# Options:
#   -BlockAds              system-wide Private DNS that drops ad/tracking domains (no app installed).
#                          It does not remove ads inside YouTube. DNS queries go through the provider.
#   -AdBlockLevel <level>  strong (default, Control D + HaGeZi Pro++), maximum (HaGeZi Ultimate,
#                          may break a site), standard (AdGuard DNS, most conservative).
#                          Falls back to AdGuard DNS when the chosen level does not validate.
#   -Disable pkg1,pkg2     disable more packages
#   -SkipCompile           skip the native compilation (the slow step, 10 to 20 minutes)
param(
  [string]$Serial,
  [string]$Ip,
  [switch]$BlockAds,
  [ValidateSet('standard', 'strong', 'maximum')][string]$AdBlockLevel = 'strong',
  [string[]]$Disable = @(),
  [switch]$SkipCompile
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'lib\Projector.psm1') -Force

$backupFolder = Join-Path $PSScriptRoot 'backup'
$disabledLog = Join-Path $backupFolder 'disabled-by-optimizer.txt'

# Useless on a projector. Kept on purpose: droidlogic.tvinput/LiveTv (HDMI inputs), toofifi
# (screen mirroring), tcorrection (keystone), katniss (voice search), the remote's keyboard.
$packagesToDisable = @(
  'com.android.printspooler',                  # Android print stack
  'com.droidlogic.exoplayer2.demo',            # vendor demo player
  'com.google.android.syncadapters.calendar',  # calendar sync, starts on every boot
  'com.google.android.syncadapters.contacts',  # contacts sync, starts on every boot
  'com.koushikdutta.superuser'                 # root manager left by the vendor
) + @($Disable | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })

$adBlockServers = @{
  standard = 'dns.adguard-dns.com'
  strong   = 'x-hagezi-proplus.freedns.controld.com'
  maximum  = 'x-hagezi-ultimate.freedns.controld.com'
}
# Private DNS needs a correct clock to validate certificates; an NTP server given by IP
# (time1.google.com) keeps working when DNS does not.
$ntpServerIp = '216.239.35.0'

# Large apps already compiled from usage profiles: "speed" would cost a lot of storage for little gain.
$profileCompiled = 'com.google.android.gms', 'com.android.vending', 'com.android.webview',
                   'com.google.android.youtube.tv', 'com.google.android.katniss',
                   'com.amazon.amazonvideo.livingroom', 'com.disney.disneyplus', 'com.wbd.stream'
$minimumFreeMbToCompile = 500

function Save-OriginalState {
  if (Test-Path $backupFolder) { return }  # keep the first, original snapshot
  New-Item -ItemType Directory -Path $backupFolder | Out-Null
  foreach ($namespace in 'global', 'secure', 'system') {
    Invoke-ProjectorShell "settings list $namespace" | Out-File -Encoding utf8 (Join-Path $backupFolder "settings-$namespace.txt")
  }
  Invoke-ProjectorShell 'pm list packages -d' | Out-File -Encoding utf8 (Join-Path $backupFolder 'packages-disabled-original.txt')
  Invoke-ProjectorShell 'pm list packages -e' | Out-File -Encoding utf8 (Join-Path $backupFolder 'packages-enabled-original.txt')
  Invoke-ProjectorShell 'dumpsys package dexopt' | Out-File -Encoding utf8 (Join-Path $backupFolder 'dexopt-original.txt')
  Write-Host "Original state saved in $backupFolder"
}

function Set-FasterAnimations {
  foreach ($name in 'window_animation_scale', 'transition_animation_scale', 'animator_duration_scale') {
    Set-GlobalSetting $name '0.5'
  }
  Write-Host 'Animations set to 0.5x'
}

function Disable-UnneededPackages {
  $installed = (Invoke-ProjectorShell 'pm list packages') -split "`n" | ForEach-Object { $_.Trim() -replace '^package:', '' }
  $alreadyDisabled = (Invoke-ProjectorShell 'pm list packages -d') -split "`n" | ForEach-Object { $_.Trim() -replace '^package:', '' }

  foreach ($package in ($packagesToDisable | Select-Object -Unique)) {
    if ($installed -notcontains $package) { Write-Host "Not installed, skipped: $package"; continue }
    if ($alreadyDisabled -contains $package) { continue }

    $result = Invoke-ProjectorShell "pm disable-user --user 0 $package"
    if ($result -match 'disabled-user') {
      Invoke-ProjectorShell "am force-stop $package" | Out-Null
      Add-Content -Encoding utf8 -Path $disabledLog -Value $package
      Write-Host "Disabled: $package"
    } else {
      Write-Host "Could not disable ${package}: $result" -ForegroundColor Yellow
    }
  }
}

function Test-PrivateDnsValidated {
  (Invoke-ProjectorShell 'dumpsys connectivity') -match 'ValidatedPrivateDnsAddresses: \[[^\]]+\]'
}

function Enable-AdBlockingDns {
  $preferred = $adBlockServers[$AdBlockLevel]
  $candidates = @($preferred, $adBlockServers['standard']) | Select-Object -Unique

  $alreadyActive = (Invoke-ProjectorShell 'settings get global private_dns_mode') -eq 'hostname' -and
                   (Invoke-ProjectorShell 'settings get global private_dns_specifier') -eq $preferred -and
                   (Test-PrivateDnsValidated)
  if ($alreadyActive) { Write-Host "Ad blocking already active ($preferred)"; return }

  Set-GlobalSetting 'ntp_server' $ntpServerIp
  foreach ($server in $candidates) {
    # Off, then server, then on: writing the config while a validation runs cancels it.
    Set-GlobalSetting 'private_dns_mode' 'off'
    Start-Sleep -Seconds 3
    Set-GlobalSetting 'private_dns_specifier' $server
    Start-Sleep -Seconds 2
    Set-GlobalSetting 'private_dns_mode' 'hostname'

    foreach ($attempt in 1..10) {
      Start-Sleep -Seconds 2
      if (Test-PrivateDnsValidated) {
        Write-Host "Ad blocking active ($server). Test: $(Invoke-ProjectorShell 'ping -c1 -W2 doubleclick.net 2>&1 | head -1')"
        return
      }
    }
    Write-Host "$server did not validate on this network." -ForegroundColor Yellow
  }

  # Without a working Private DNS the projector has no internet: go back to the network's DNS.
  foreach ($name in 'private_dns_mode', 'private_dns_specifier', 'ntp_server') {
    Set-GlobalSetting $name (Get-BackupSetting $backupFolder $name)
  }
  Write-Host 'Private DNS did not validate (port 853 blocked?). Ad blocking NOT applied; DNS restored.' -ForegroundColor Yellow
}

function Get-FreeDataMb {
  $kilobytes = Invoke-ProjectorShell "df -k /data | tail -1 | awk '{print `$4}'"
  return [int]([long]$kilobytes / 1024)
}

function Invoke-NativeCompilation {
  $freeMb = Get-FreeDataMb
  if ($freeMb -lt $minimumFreeMbToCompile) {
    Write-Host "Only $freeMb MB free; compilation skipped (needs $minimumFreeMbToCompile MB)." -ForegroundColor Yellow
    return
  }

  $enabled = (Invoke-ProjectorShell 'pm list packages -e') -split "`n" |
    ForEach-Object { $_.Trim() -replace '^package:', '' } | Where-Object { $_ } | Sort-Object
  $count = 0
  foreach ($package in $enabled) {
    $count++
    $mode = if ($profileCompiled -contains $package) { 'speed-profile' } else { 'speed' }
    Write-Host ('[{0}/{1}] {2} ({3}): {4}' -f $count, $enabled.Count, $package, $mode, (Invoke-ProjectorShell "cmd package compile -m $mode $package"))
  }
  Write-Host "Free storage: $freeMb MB before, $(Get-FreeDataMb) MB after"
}

try {
  Connect-Projector $Serial $Ip
  Save-OriginalState
  Set-FasterAnimations
  Disable-UnneededPackages
  if ($BlockAds) { Enable-AdBlockingDns }
  if (-not $SkipCompile) { Invoke-NativeCompilation }
  Write-Host 'Done. Restart the projector, then turn OFF USB debugging (ADB runs as root on this firmware).' -ForegroundColor Green
} catch {
  Write-Host $_.Exception.Message -ForegroundColor Red
  exit 1
}
