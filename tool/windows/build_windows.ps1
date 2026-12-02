# Builds ELM327 OBD for Windows and writes the packages into the project's
# dist\ folder (on the shared folder, so they appear on the host too):
#   dist\elm327obd-<version>-windows-x64.zip        portable: unzip, run elm327obd.exe
#   dist\elm327obd-<version>-windows-x64-setup.exe  installer (if Inno Setup is installed)
#
# Run in a normal PowerShell window (after setup_build_env.ps1):
#   powershell -ExecutionPolicy Bypass -File \\VBoxSvr\elm327obd\tool\windows\build_windows.ps1
#
# The project is copied to a local disk first: building directly on a
# VirtualBox shared folder is slow and symlinks don't work there.

param(
  [string]$Source = (Resolve-Path "$PSScriptRoot\..\..").Path,
  [string]$Work = 'C:\build\elm327obd'
)
$ErrorActionPreference = 'Stop'

function Step($t) { Write-Host "`n=== $t" -ForegroundColor Cyan }
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
  throw 'flutter not found. Run setup_build_env.ps1 first, then open a new PowerShell window.'
}

Step "Copy $Source -> $Work"
New-Item -ItemType Directory -Force $Work | Out-Null
robocopy $Source $Work /MIR /XD build .dart_tool dist .git .idea .gradle ephemeral /XF pubspec.lock.bak /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -ge 8) { throw "robocopy failed ($LASTEXITCODE)" }

Set-Location $Work
$version = (Select-String -Path pubspec.yaml -Pattern '^version: ([^+\s]+)').Matches[0].Groups[1].Value
Write-Host "Version $version"

Step 'Dependencies'
flutter pub get
if ($LASTEXITCODE -ne 0) { throw 'flutter pub get failed' }

Step 'Build (release)'
flutter build windows --release
if ($LASTEXITCODE -ne 0) { throw 'flutter build windows failed' }
$release = Join-Path $Work 'build\windows\x64\runner\Release'
Copy-Item (Join-Path $Work 'LICENSE') (Join-Path $release 'LICENSE.txt')

$dist = Join-Path $Source 'dist'
New-Item -ItemType Directory -Force $dist | Out-Null

Step 'Portable zip'
$zip = Join-Path $dist "elm327obd-$version-windows-x64.zip"
Compress-Archive -Force -Path "$release\*" -DestinationPath $zip
Write-Host $zip

Step 'Installer'
$iscc = (Get-Command iscc -ErrorAction SilentlyContinue).Source
if (-not $iscc) {
  foreach ($p in @("${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe", "$env:ProgramFiles\Inno Setup 6\ISCC.exe",
                   "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe")) {
    if (Test-Path $p) { $iscc = $p; break }
  }
}
if ($iscc) {
  & $iscc /Qp "/DAppVersion=$version" "/DSourceDir=$release" "/DOutputDir=$dist" `
    "/DIconFile=$Work\windows\runner\resources\app_icon.ico" windows\packaging\elm327obd.iss
  if ($LASTEXITCODE -ne 0) { throw 'Inno Setup failed' }
  Write-Host (Join-Path $dist "elm327obd-$version-windows-x64-setup.exe")
} else {
  Write-Host 'Inno Setup not found: skipped the installer (the zip is complete on its own).'
}

Write-Host "`nDone." -ForegroundColor Green
