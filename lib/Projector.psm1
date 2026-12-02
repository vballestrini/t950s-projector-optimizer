# Shared helpers for the T950S projector scripts: locate ADB, connect, and confirm the device.
Set-StrictMode -Version Latest

# The build fingerprint on this firmware is spoofed (it claims to be a Pixel 5), so the
# device is identified by hardware properties instead.
$script:ExpectedIdentity = [ordered]@{
  'ro.hardware'       = 'amlogic'
  'ro.board.platform' = 'txhd2'
  'ro.product.model'  = 't950s_be311'
}
$script:Target = $null

function Initialize-Adb {
  # An adb.exe copied next to the scripts wins; otherwise PATH, then the winget install folder.
  $env:Path = "$(Split-Path $PSScriptRoot);$env:Path"
  if (Get-Command adb -ErrorAction SilentlyContinue) { return }

  $wingetAdb = Get-ChildItem "$env:LOCALAPPDATA\Microsoft\WinGet\Packages" -Filter 'Google.PlatformTools*' -Directory -ErrorAction SilentlyContinue |
    ForEach-Object { Join-Path $_.FullName 'platform-tools' } |
    Where-Object { Test-Path (Join-Path $_ 'adb.exe') } |
    Select-Object -First 1
  if ($wingetAdb) { $env:Path = "$wingetAdb;$env:Path"; return }

  throw 'ADB not found. Install it with: winget install Google.PlatformTools'
}

function Get-AttachedDevices {
  # Returns serial -> state ("device", "unauthorized", "offline") for every attached device.
  $devices = @{}
  foreach ($line in (& adb devices) | Select-Object -Skip 1) {
    if ($line -match '^(\S+)\s+(\S+)$') { $devices[$Matches[1]] = $Matches[2] }
  }
  return $devices
}

function Resolve-Target([string]$Serial, [string]$Ip) {
  if ($Ip) {
    $address = "${Ip}:5555"
    & adb connect $address | Out-Null
    return $address
  }
  if ($Serial) { return $Serial }

  $attached = @((Get-AttachedDevices).Keys)
  if ($attached.Count -eq 1) { return $attached[0] }
  if ($attached.Count -eq 0) { throw 'No device found. Plug in the USB cable or pass -Ip.' }
  throw "More than one device attached ($($attached -join ', ')). Pass -Serial or -Ip."
}

function Invoke-ProjectorShell([string]$Command) {
  $output = & adb -s $script:Target shell $Command
  return (($output | Out-String).Trim())
}

function Assert-ProjectorIdentity {
  foreach ($property in $script:ExpectedIdentity.Keys) {
    $actual = Invoke-ProjectorShell "getprop $property"
    if ($actual -ne $script:ExpectedIdentity[$property]) {
      throw "ABORTED: $script:Target is not the T950S projector ($property='$actual', expected '$($script:ExpectedIdentity[$property])')."
    }
  }
}

function Connect-Projector([string]$Serial, [string]$Ip) {
  Initialize-Adb
  $script:Target = Resolve-Target $Serial $Ip

  $state = (Get-AttachedDevices)[$script:Target]
  if ($state -eq 'unauthorized') {
    throw 'The projector is asking for permission: tick "Always allow" on its screen, confirm, and run again.'
  }
  if ($state -ne 'device') { throw "Could not reach $script:Target (state: '$state')." }

  Assert-ProjectorIdentity
  Write-Host "Projector confirmed: $(Invoke-ProjectorShell 'getprop ro.product.model') at $script:Target"
}

function Get-BackupSetting([string]$BackupFolder, [string]$Name) {
  # Value a global setting had before the first optimization, or $null if it was unset.
  $line = Get-Content (Join-Path $BackupFolder 'settings-global.txt') | Where-Object { $_ -like "$Name=*" } | Select-Object -First 1
  if (-not $line) { return $null }
  return $line.Substring($Name.Length + 1)
}

function Set-GlobalSetting([string]$Name, $Value) {
  if ($null -eq $Value -or $Value -eq 'null') { Invoke-ProjectorShell "settings delete global $Name" | Out-Null }
  else { Invoke-ProjectorShell "settings put global $Name $Value" | Out-Null }
}

Export-ModuleMember -Function Connect-Projector, Invoke-ProjectorShell, Get-BackupSetting, Set-GlobalSetting
