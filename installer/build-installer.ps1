<#
.SYNOPSIS
  Construit l'installateur (Qt Installer Framework) : installer\dist\SCMixer-<Version>-Setup.exe.

.DESCRIPTION
  1. Interface : compilation Release (preset CMake « release »), puis windeployqt.
  2. Service moteur : copie de engine\ (sans les tests) et dépendances de production (npm ci --omit=dev).
  3. SuperCollider : copie de ce qu'il faut à sclang et scsynth (exécutables, DLL du dossier, plug-ins Qt
     chargés par sclang, SCClassLibrary, plug-ins de serveur, COPYING).
  4. binarycreator (hors ligne) avec installer\config et les paquets préparés dans un dossier temporaire.
  Le staging utilise un dossier temporaire unique. Les autres artefacts de build ne sont jamais supprimés
  et un setup déjà présent pour cette version n'est jamais écrasé.
#>
param(
    [Parameter(Mandatory = $true)][ValidatePattern('^\d+\.\d+\.\d+$')][string]$Version,
    [string]$ScDir = 'C:\Program Files\SuperCollider-3.14.1',
    [string]$QtDir = 'C:\Qt\6.12.0\mingw_64',
    [string]$QtTools = 'C:\Qt\Tools',
    [string]$VstExtension = $env:SCMIXER_VST_EXTENSION
)
$ErrorActionPreference = 'Stop'

$here = $PSScriptRoot
$root = Split-Path $here -Parent
$stage = Join-Path ([IO.Path]::GetTempPath()) ("SCMixer-installer-$Version-" + [guid]::NewGuid().ToString('N'))
$dist = Join-Path $here 'dist'
$packages = Join-Path $stage 'packages'

function Step($text) { Write-Host "== $text" }
function Need($path, $what) { if (-not (Test-Path $path)) { throw "$what introuvable : $path" } }
function Run($exe, [string[]]$arguments, $where = $null) {
    if ($where) { Push-Location $where }
    try {
        & $exe @arguments
        if ($LASTEXITCODE -ne 0) { throw "Échec ($LASTEXITCODE) : $exe $($arguments -join ' ')" }
    } finally { if ($where) { Pop-Location } }
}

$binarycreator = Get-ChildItem (Join-Path $QtTools 'QtInstallerFramework') -Recurse -Filter binarycreator.exe -ErrorAction SilentlyContinue |
    Sort-Object FullName -Descending | Select-Object -First 1
if (-not $binarycreator) { throw "Qt Installer Framework introuvable sous $QtTools\QtInstallerFramework (l'installer avec C:\Qt\MaintenanceTool.exe)." }
$repogen = Join-Path $binarycreator.DirectoryName 'repogen.exe'
$archivegen = Join-Path $binarycreator.DirectoryName 'archivegen.exe'
Need $repogen 'repogen'
Need $archivegen 'archivegen'
Need (Join-Path $ScDir 'sclang.exe') 'sclang'
Need (Join-Path $ScDir 'scsynth.exe') 'scsynth'
Need (Join-Path $QtDir 'bin\windeployqt.exe') 'windeployqt'
$null = Get-Command node, npm

$env:PATH = "$QtDir\bin;$QtTools\mingw1310_64\bin;$QtTools\CMake_64\bin;$QtTools\Ninja;$env:PATH"

$setup = Join-Path $dist "SCMixer-$Version-Setup.exe"
$silent = Join-Path $dist "SCMixer-$Version-Silent.cmd"
$updateArchive = Join-Path $dist "SCMixer-$Version-UpdateRepo.zip"
$updateRepo = Join-Path $stage "SCMixer-$Version-UpdateRepo"
if ((Test-Path $setup) -or (Test-Path $silent) -or (Test-Path $updateArchive)) { throw "Un artefact de cette version existe déjà ; aucun ne sera écrasé : $setup" }
$probe = [IO.File]::ReadAllText((Join-Path $here 'installed-version.ps1')).Replace('@VERSION@', $Version)
$encodedProbe = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($probe))
try {
    Step 'Préparation du paquet temporaire'
    New-Item -ItemType Directory -Force $stage, $packages, $dist | Out-Null
    Copy-Item (Join-Path $here 'packages\*') $packages -Recurse
    Copy-Item (Join-Path $here 'config') (Join-Path $stage 'config') -Recurse
    $controller = Join-Path $stage 'config/controlscript.qs'
    [IO.File]::WriteAllText($controller, [IO.File]::ReadAllText($controller).Replace('@VERSION_PROBE@', $encodedProbe))
    $xmlFiles = @(Join-Path $stage 'config\config.xml') + @(Get-ChildItem $packages -Recurse -Filter package.xml | ForEach-Object FullName)
    foreach ($file in $xmlFiles) {
        $text = [IO.File]::ReadAllText($file)
        if ($file -notlike '*fr.scmixer.supercollider*') { $text = $text -replace '<Version>[^<]*</Version>', "<Version>$Version</Version>" }
        $text = $text -replace '<ReleaseDate>[^<]*</ReleaseDate>', ('<ReleaseDate>' + (Get-Date -Format 'yyyy-MM-dd') + '</ReleaseDate>')
        [IO.File]::WriteAllText($file, $text, (New-Object Text.UTF8Encoding $false))
    }
    $desktopData = Join-Path $packages 'fr.scmixer.desktop\data'
    $engineData = Join-Path $packages 'fr.scmixer.engine\data\engine'
    $scData = Join-Path $packages 'fr.scmixer.supercollider\data\supercollider'
    Step 'Interface : compilation Release et windeployqt'
    $desktop = Join-Path $root 'desktop'
    Run 'cmake' @('--preset', 'release') $desktop
    Run 'cmake' @('--build', '--preset', 'release', '--target', 'scmixer') $desktop
    $appDir = Join-Path $desktopData 'desktop'
    New-Item -ItemType Directory -Force $appDir | Out-Null
    Copy-Item (Join-Path $desktop 'build\release\scmixer.exe') $appDir
    Run 'windeployqt' @('--release', '--qmldir', (Join-Path $desktop 'qml'), '--no-translations', '--compiler-runtime',
                        (Join-Path $appDir 'scmixer.exe'))
    $d3dDll = Join-Path $appDir 'D3Dcompiler_47.dll'
    Need $d3dDll 'Runtime Qt D3Dcompiler_47.dll'
    Move-Item $d3dDll "$d3dDll.payload" -Force
    # These imports can be omitted by windeployqt even with --compiler-runtime.
    foreach ($dll in 'libgcc_s_seh-1.dll', 'libstdc++-6.dll', 'libwinpthread-1.dll') {
        $runtimeDll = Join-Path (Join-Path $QtTools 'mingw1310_64\bin') $dll
        Need $runtimeDll "Runtime MinGW $dll"
        $stagedDll = Join-Path $appDir "$dll.payload"
        Copy-Item $runtimeDll $stagedDll -Force
        if ((Get-Item $stagedDll).Length -ne (Get-Item $runtimeDll).Length) {
            throw "Runtime MinGW $dll absent ou incomplet dans le paquet Desktop : $stagedDll"
        }
    }
    Step 'Service moteur : sources et dépendances de production'
    $engine = Join-Path $root 'engine'
    New-Item -ItemType Directory -Force $engineData | Out-Null
    foreach ($item in 'src', 'sc', 'tools', 'package.json', 'package-lock.json', 'engine.cmd', 'openapi.yaml', 'README.md') {
        Copy-Item (Join-Path $engine $item) $engineData -Recurse
    }
    if ($VstExtension) {
        foreach ($file in 'classes/VSTPlugin.sc', 'plugins/VSTPlugin.scx', 'plugins/host.exe', 'LICENSE.txt') {
            Need (Join-Path $VstExtension $file) 'Extension VSTPlugin'
        }
        New-Item -ItemType Directory -Force (Join-Path $engineData 'vendor') | Out-Null
        Copy-Item -LiteralPath $VstExtension -Destination (Join-Path $engineData 'vendor/VSTPlugin') -Recurse
    }
    $helpClasses = Join-Path $ScDir 'HelpSource\Classes'
    Need $helpClasses 'Aide locale SuperCollider'
    $engineHelp = New-Item -ItemType Directory -Force (Join-Path $engineData 'HelpSource')
    Copy-Item $helpClasses $engineHelp.FullName -Recurse
    Run 'npm' @('ci', '--omit=dev', '--no-audit', '--no-fund') $engineData
    Step "SuperCollider : copie depuis $ScDir"
    New-Item -ItemType Directory -Force $scData | Out-Null
    Copy-Item (Join-Path $ScDir 'sclang.exe'), (Join-Path $ScDir 'scsynth.exe'), (Join-Path $ScDir 'COPYING') $scData
    Get-ChildItem $ScDir -Filter *.dll | Copy-Item -Destination $scData
    foreach ($dir in 'SCClassLibrary', 'plugins', 'platforms', 'styles', 'imageformats', 'iconengines', 'tls', 'networkinformation') {
        Copy-Item (Join-Path $ScDir $dir) $scData -Recurse
    }
    Step 'binarycreator'
    Run $binarycreator.FullName @('--offline-only', '-c', (Join-Path $stage 'config\config.xml'), '-p', $packages, $setup)
    $size = (Get-Item $setup).Length / 1MB
    Write-Host ("Installateur : {0} ({1:N1} Mo)" -f $setup, $size)
    Step 'Dépôt local de mise à jour'
    Run $repogen @('--include', 'fr.scmixer.desktop,fr.scmixer.engine,fr.scmixer.supercollider', '-p', $packages, $updateRepo)
    Run $archivegen @('--format', 'zip', $updateArchive, $updateRepo)
    $repoSize = (Get-Item $updateArchive).Length / 1MB
    Write-Host ("Dépôt de mise à jour : {0} ({1:N1} Mo)" -f $updateArchive, $repoSize)
    $silentScript = @"
@echo off
setlocal EnableExtensions EnableDelayedExpansion
set "INSTALL_ROOT=%~1"
if not defined INSTALL_ROOT set "INSTALL_ROOT=%ProgramFiles%\SCMixer"
set "SETUP=%~dp0SCMixer-$Version-Setup.exe"
set "UPDATE_REPO=%~dp0SCMixer-$Version-UpdateRepo.zip"
if not exist "%SETUP%" (
  echo Setup introuvable : "%SETUP%" 1>&2
  exit /b 2
)
if exist "%INSTALL_ROOT%\Desinstaller-SCMixer.exe" (
  powershell.exe -NoProfile -NonInteractive -EncodedCommand $encodedProbe <nul
  if not errorlevel 1 (
    echo SCMixer $Version est deja a jour.
    exit /b 0
  )
)
tasklist /FI "IMAGENAME eq scmixer.exe" /NH | findstr /I /C:"scmixer.exe" >nul
if not errorlevel 1 (
  echo SCMixer est ouvert. Fermer scmixer.exe avant l'installation. 1>&2
  exit /b 3
)
node -e "process.exit(parseInt(process.versions.node, 10) >= 22 ? 0 : 1)" >nul 2>&1
if errorlevel 1 (
  echo Node.js 22 ou plus recent est requis. 1>&2
  exit /b 2
)
reg query "HKLM\SOFTWARE\ASIO\TimoxVasio" >nul 2>&1
if errorlevel 1 (
  echo Le pilote ASIO TimoxVasio est requis. 1>&2
  exit /b 2
)
set "INSTALL_LOG=%TEMP%\SCMixer-$Version-install.log"
set "UPDATE_LOG=%TEMP%\SCMixer-$Version-update.log"
if exist "%INSTALL_ROOT%\Desinstaller-SCMixer.exe" (
  if not exist "%UPDATE_REPO%" (
    echo Depot de mise a jour introuvable : "%UPDATE_REPO%" 1>&2
    exit /b 2
  )
  where tar.exe >nul 2>&1
  if errorlevel 1 (
    echo tar.exe est requis pour extraire le depot local. Aucune modification n'a ete effectuee. 1>&2
    exit /b 2
  )
  set "UPDATE_TEMP=%TEMP%\SCMixer-$Version-%RANDOM%-%RANDOM%"
  mkdir "!UPDATE_TEMP!\repo" >nul 2>&1
  if errorlevel 1 (
    echo Impossible de preparer le depot temporaire : "!UPDATE_TEMP!" 1>&2
    exit /b 2
  )
  tar.exe -xf "%UPDATE_REPO%" -C "!UPDATE_TEMP!\repo" >nul 2>&1
  if errorlevel 1 (
    echo Impossible d'extraire le depot de mise a jour. 1>&2
    rmdir /S /Q "!UPDATE_TEMP!" >nul 2>&1
    exit /b 2
  )
  set "REPO_PATH=!UPDATE_TEMP!\repo\SCMixer-$Version-UpdateRepo"
  if not exist "!REPO_PATH!\Updates.xml" (
    echo Le depot extrait est invalide. 1>&2
    rmdir /S /Q "!UPDATE_TEMP!" >nul 2>&1
    exit /b 2
  )
  set "REPO_URI=file:///!REPO_PATH:\=/!"
  "%INSTALL_ROOT%\Desinstaller-SCMixer.exe" --verbose --add-temp-repository "!REPO_URI!" --accept-licenses --default-answer --confirm-command update fr.scmixer.desktop fr.scmixer.engine >"%UPDATE_LOG%" 2>&1
  if errorlevel 1 (
    set "RESULT=!errorlevel!"
    echo La mise a jour de SCMixer a echoue. Code !RESULT!. Installation precedente conservee. Journal : "%UPDATE_LOG%" 1>&2
    rmdir /S /Q "!UPDATE_TEMP!" >nul 2>&1
    exit /b !RESULT!
  )
  rmdir /S /Q "!UPDATE_TEMP!" >nul 2>&1
  exit /b 0
)
"%SETUP%" --verbose --root "%INSTALL_ROOT%" --accept-licenses --default-answer --confirm-command install >"%INSTALL_LOG%" 2>&1
if errorlevel 1 (
  echo L'installation de SCMixer a echoue. Code !errorlevel!. Journal : "%INSTALL_LOG%" 1>&2
  exit /b !errorlevel!
)
exit /b 0
"@
    [IO.File]::WriteAllText($silent, $silentScript, (New-Object Text.UTF8Encoding $false))
    Write-Host "Commande sans interface : $silent"
    Write-Host "Dépôt local de mise à jour : $updateArchive"
} finally {
    if (Test-Path $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
}
