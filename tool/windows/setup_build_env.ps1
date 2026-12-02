# One-time setup of a Windows 10/11 machine for building ELM327 OBD.
# Run in PowerShell *as Administrator*:
#   powershell -ExecutionPolicy Bypass -File \\VBoxSvr\elm327obd\tool\windows\setup_build_env.ps1
#
# Installs (about 10 GB, mostly Visual Studio Build Tools):
#   - Git
#   - Visual Studio 2022 Build Tools with the C++ desktop workload
#   - Inno Setup 6 (to make the installer; optional)
#   - Flutter 3.50.1 in C:\flutter, added to your PATH
# and turns on Windows Developer Mode (Flutter needs it for symbolic links).

$ErrorActionPreference = 'Stop'
$FlutterVersion = '3.50.1'
$FlutterDir = 'C:\flutter'

function Step($t) { Write-Host "`n=== $t" -ForegroundColor Cyan }

$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
  [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) { throw 'Run this script in a PowerShell window opened as Administrator.' }

if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
  throw 'winget is missing. Install "App Installer" from the Microsoft Store, then run this again.'
}

function WingetInstall($id, $extra = @()) {
  Write-Host "Installing $id ..."
  winget install --id $id --exact --silent --accept-package-agreements --accept-source-agreements @extra
  if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne -1978335189) {  # -1978335189: already installed
    Write-Warning "winget returned $LASTEXITCODE for $id"
  }
}

Step 'Git'
WingetInstall 'Git.Git'

Step 'Visual Studio 2022 Build Tools (C++ desktop workload; this takes a while)'
WingetInstall 'Microsoft.VisualStudio.2022.BuildTools' @('--override',
  '--wait --quiet --norestart --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended')

Step 'Inno Setup (installer builder, optional)'
WingetInstall 'JRSoftware.InnoSetup'

# New tools are on PATH only for new shells; refresh this one.
$env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')

Step "Flutter $FlutterVersion"
if (-not (Test-Path "$FlutterDir\bin\flutter.bat")) {
  git clone --depth 1 --branch $FlutterVersion https://github.com/flutter/flutter.git $FlutterDir
} else {
  Write-Host "Already present in $FlutterDir"
}
$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
if ($userPath -notlike "*$FlutterDir\bin*") {
  [Environment]::SetEnvironmentVariable('Path', "$userPath;$FlutterDir\bin", 'User')
}
$env:Path += ";$FlutterDir\bin"

Step 'Developer Mode (needed for Flutter plugin symlinks)'
New-Item -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock' -Force | Out-Null
Set-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock' `
  -Name 'AllowDevelopmentWithoutDevLicense' -Value 1 -Type DWord

Step 'Check'
flutter config --no-analytics | Out-Null
flutter doctor -v

Write-Host "`nDone. Open a NEW PowerShell window (normal, not Administrator) and run build_windows.ps1." -ForegroundColor Green
