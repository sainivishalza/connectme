<#
.SYNOPSIS
  Keeps development secrets out of the project folder and out of .env.

.DESCRIPTION
  Each secret is stored encrypted with Windows DPAPI under
  %LOCALAPPDATA%\connectme\secrets. Only this Windows user, on this PC, can
  decrypt it; copying the file elsewhere (a backup, a sync folder, a zip) gives
  nothing. The values are put into the environment only for the one process you
  start with -Action run, and never written back to disk in clear.

  .env then holds names and non-secret defaults only (see .env.example).

.EXAMPLE
  .\ops\dev\secrets.ps1 -Action set  -Name LIVEKIT_API_SECRET      # asks for the value, hidden
  .\ops\dev\secrets.ps1 -Action list                                # names only
  .\ops\dev\secrets.ps1 -Action run  -Command "..\..\connectme-api.exe"
  .\ops\dev\secrets.ps1 -Action remove -Name LIVEKIT_API_SECRET

  The Firebase service-account key is a file, not a value: keep it in the same
  folder (%LOCALAPPDATA%\connectme\secrets\firebase-key.json) and point
  FIREBASE_CREDENTIALS at that path.
#>
param(
  [ValidateSet('set', 'list', 'run', 'remove')][string]$Action = 'list',
  [string]$Name,
  [string]$Command,
  [string]$Store = (Join-Path $env:LOCALAPPDATA 'connectme\secrets')
)

$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force -Path $Store | Out-Null

function Test-Name([string]$n) {
  if ($n -notmatch '^[A-Z][A-Z0-9_]{2,63}$') { throw "Name must look like LIVEKIT_API_SECRET (upper case letters, digits, underscores)." }
}

switch ($Action) {
  'set' {
    Test-Name $Name
    # CONNECTME_SECRET_VALUE exists for scripted set-up and for the self-test; normally you are asked.
    if ($env:CONNECTME_SECRET_VALUE) { $secure = ConvertTo-SecureString $env:CONNECTME_SECRET_VALUE -AsPlainText -Force }
    else { $secure = Read-Host -AsSecureString "Value for $Name" }
    $secure | ConvertFrom-SecureString | Set-Content -Path (Join-Path $Store "$Name.dpapi") -Encoding ascii
    Write-Host "Stored $Name (encrypted for this Windows user)."
  }
  'remove' {
    Test-Name $Name
    Remove-Item -Path (Join-Path $Store "$Name.dpapi") -ErrorAction SilentlyContinue
    Write-Host "Removed $Name."
  }
  'list' {
    Get-ChildItem -Path $Store -Filter '*.dpapi' -ErrorAction SilentlyContinue | ForEach-Object { $_.BaseName }
  }
  'run' {
    if (-not $Command) { throw "-Command is required for -Action run." }
    $set = @()
    try {
      Get-ChildItem -Path $Store -Filter '*.dpapi' -ErrorAction SilentlyContinue | ForEach-Object {
        $secure = (Get-Content -Path $_.FullName -Raw).Trim() | ConvertTo-SecureString
        $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
        try { Set-Item -Path ("Env:" + $_.BaseName) -Value ([Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)) }
        finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
        $set += $_.BaseName
      }
      Invoke-Expression $Command
    }
    finally {
      # This script runs inside your session, so take the values back out of it.
      foreach ($n in $set) { Remove-Item -Path ("Env:" + $n) -ErrorAction SilentlyContinue }
    }
  }
}
