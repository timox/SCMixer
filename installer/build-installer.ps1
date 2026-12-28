<#
.SYNOPSIS
  Construit l'installateur (Qt Installer Framework) : installer\dist\SCMixer-<Version>-Windows-Setup.exe.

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
    [Parameter(Mandatory = $true)][ValidatePattern('^\d+\.\d+\.\d+(\.\d+)?$')][string]$Version,
    [switch]$Alpha,
    # Réutilise scmixer.exe déjà compilé dans -BuildDir (CI : Qt MSYS2, sans le preset C:\Qt).
    [switch]$SkipBuild,
    # Qt hors C:\Qt (CI MSYS2) : embarque les DLL de ce dossier dont dépendent scmixer.exe, Qt et ses plug-ins.
    [string]$DependencyDir,
    [string]$BuildDir,
    [string]$DistDir = (Join-Path $PSScriptRoot 'dist'),
    [string]$ScDir = 'C:\Program Files\SuperCollider-3.14.1',
    [string]$QtDir = 'C:\Qt\6.12.0\mingw_64',
    [string]$QtTools = 'C:\Qt\Tools',
    [string]$ExclusiveScsynthDir,
    [string]$VstExtension = $env:SCMIXER_VST_EXTENSION
)
$ErrorActionPreference = 'Stop'

$here = $PSScriptRoot
$root = Split-Path $here -Parent
$stage = Join-Path ([IO.Path]::GetTempPath()) ("SCMixer-installer-$Version-" + [guid]::NewGuid().ToString('N'))
$dist = [IO.Path]::GetFullPath($DistDir)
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
Need (Join-Path $ScDir 'sclang.exe') 'sclang'
Need (Join-Path $ScDir 'scsynth.exe') 'scsynth'
Need (Join-Path $QtDir 'bin\windeployqt.exe') 'windeployqt'
$null = Get-Command node, npm

$env:PATH = "$QtDir\bin;$QtTools\mingw1310_64\bin;$QtTools\CMake_64\bin;$QtTools\Ninja;$env:PATH"

$edition = if ($Alpha) { '-alpha' } else { '' }
$setup = Join-Path $dist "SCMixer-$Version$edition-Windows-Setup.exe"
if (Test-Path $setup) { throw "Installateur déjà présent : $setup" }
$probe = [IO.File]::ReadAllText((Join-Path $here 'installed-version.ps1'))
$nodeScript = [IO.File]::ReadAllText((Join-Path $here 'install-node.ps1'))
$encodedNode = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($nodeScript))
$encodedProbe = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($probe))
try {
    Step 'Préparation du paquet temporaire'
    New-Item -ItemType Directory -Force $stage, $packages, $dist | Out-Null
    Copy-Item (Join-Path $here 'packages\*') $packages -Recurse
    Copy-Item (Join-Path $here 'config') (Join-Path $stage 'config') -Recurse
    if ($Alpha) {
        $configFile = Join-Path $stage 'config/config.xml'
        $config = [xml][IO.File]::ReadAllText($configFile)
        $config.Installer.Title = "SCMixer Alpha $Version"
        $config.Save($configFile)
    }
    $controller = Join-Path $stage 'config/controlscript.qs'
    $timox = [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $stage 'config/timox.cjs')))
    [IO.File]::WriteAllText($controller, [IO.File]::ReadAllText($controller).Replace('@TIMOX@', $timox).Replace('@VERSION_PROBE@', $encodedProbe).Replace('@NODE_INSTALL@', $encodedNode))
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
    if (!$BuildDir) { $BuildDir = Join-Path $desktop 'build/release' }
    $BuildDir = [IO.Path]::GetFullPath($BuildDir)
    if (-not $SkipBuild) {
        Run 'cmake' @('--preset', 'release', '-B', $BuildDir) $desktop
        Run 'cmake' @('--build', $BuildDir, '--config', 'Release', '--target', 'scmixer') $desktop
    }
    Need (Join-Path $BuildDir 'scmixer.exe') 'scmixer.exe'
    $appDir = Join-Path $desktopData 'desktop'
    New-Item -ItemType Directory -Force $appDir | Out-Null
    Copy-Item (Join-Path $BuildDir 'scmixer.exe') $appDir
    Copy-Item (Join-Path $BuildDir 'scmixer-asio.exe') $appDir
    Copy-Item (Join-Path $BuildDir 'PortAudio-LICENSE.txt') $appDir
    Run 'windeployqt' @('--release', '--qmldir', (Join-Path $desktop 'qml'), '--no-translations', '--compiler-runtime',
                        (Join-Path $appDir 'scmixer.exe'))
    # Chemins Qt relatifs à scmixer.exe. Sans ce fichier, un Qt de MSYS2 cherche ses modules QML dans
    # <préfixe>\share\qt6\qml et ne trouve pas les greffons déployés dans qml\ (« module QtQuick.Controls plugin
    # qtquickcontrols2plugin not found » au lancement de la 0.2.0). Valable aussi pour le Qt officiel.
    [IO.File]::WriteAllText((Join-Path $appDir 'qt.conf'), "[Paths]`r`nPrefix = .`r`nPlugins = .`r`nQmlImports = qml`r`n")
    foreach ($file in 'qt.conf', 'Qt6Widgets.dll', 'platforms\qwindows.dll', 'qml\QtQuick\qmldir', 'qml\QtQuick\Controls\qtquickcontrols2plugin.dll',
                      'qml\QtQuick\Controls\Basic\qmldir', 'qml\QtQuick\Shapes\qmldir', 'qml\QtQuick\Layouts\qmldir') {
        Need (Join-Path $appDir $file) "Déploiement Qt : $file"
    }
    # Essai réel : l'interface déployée charge sa QML (sans moteur). Le runtime MinGW du paquet est encore en
    # .payload à ce stade, d'où le répertoire des outils ajouté au PATH le temps de l'essai.
    $savedPath = $env:PATH
    try {
        $env:PATH = "$(Join-Path $QtTools 'mingw1310_64\bin');$env:PATH"
        $env:SCMIXER_ENGINE_URL = 'http://127.0.0.1:9'
        $check = & (Join-Path $appDir 'scmixer.exe') --check-qml 2>&1 | Out-String
        if ($LASTEXITCODE -ne 0) { throw "L'interface déployée ne charge pas sa QML :`n$check" }
        Write-Host $check.Trim()
    } finally {
        $env:PATH = $savedPath
        Remove-Item Env:SCMIXER_ENGINE_URL -ErrorAction SilentlyContinue
    }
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
    if ($DependencyDir) {
        $objdump = Join-Path $DependencyDir 'objdump.exe'
        Need $objdump 'objdump'
        $queue = [Collections.Generic.Queue[string]]::new()
        Get-ChildItem $appDir -Recurse -Include *.exe, *.dll | ForEach-Object { $queue.Enqueue($_.FullName) }
        while ($queue.Count -gt 0) {
            $imports = & $objdump -p $queue.Dequeue() | Select-String 'DLL Name: (\S+)' | ForEach-Object { $_.Matches[0].Groups[1].Value }
            foreach ($name in $imports) {
                $source = Join-Path $DependencyDir $name
                $target = Join-Path $appDir $name
                if ((Test-Path $source) -and -not (Test-Path $target) -and -not (Test-Path "$target.payload")) {
                    Copy-Item $source $target
                    $queue.Enqueue($target)
                }
            }
        }
    }
    Step 'Service moteur : sources et dépendances de production'
    $engine = Join-Path $root 'engine'
    New-Item -ItemType Directory -Force $engineData | Out-Null
    foreach ($item in 'src', 'sc', 'faust', 'tools', 'package.json', 'package-lock.json', 'engine.cmd', 'openapi.yaml', 'README.md') {
        Copy-Item (Join-Path $engine $item) $engineData -Recurse
    }
    [IO.File]::WriteAllText((Join-Path $engineData 'release.txt'), $Version)
    if (!$VstExtension) {
        $VstExtension = & (Join-Path $here 'fetch-vst-extension.ps1') -Destination (Join-Path $stage 'VSTPlugin')
    }
    if ($VstExtension) {
        foreach ($file in 'classes/VSTPlugin.sc', 'classes/VSTPluginController.sc', 'plugins/VSTPlugin.scx', 'plugins/host.exe', 'LICENSE.txt') {
            Need (Join-Path $VstExtension $file) 'Extension VSTPlugin'
        }
        New-Item -ItemType Directory -Force (Join-Path $engineData 'vendor') | Out-Null
        Copy-Item -LiteralPath $VstExtension -Destination (Join-Path $engineData 'vendor/VSTPlugin') -Recurse
        foreach ($file in Get-ChildItem -LiteralPath $VstExtension -Recurse -File) {
            $relative = $file.FullName.Substring((Resolve-Path -LiteralPath $VstExtension).Path.TrimEnd('\','/').Length + 1)
            $copy = Join-Path (Join-Path $engineData 'vendor/VSTPlugin') $relative
            if ((Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash -ne
                (Get-FileHash -LiteralPath $copy -Algorithm SHA256).Hash) { throw "Copie VSTPlugin différente : $relative" }
        }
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
    if ($ExclusiveScsynthDir) {
        Need (Join-Path $ExclusiveScsynthDir 'scsynth.exe') 'scsynth WASAPI exclusif'
        Copy-Item $ExclusiveScsynthDir (Join-Path $scData 'wasapi-exclusive') -Recurse
    }
    Step 'Installateur autonome'
    Run $binarycreator.FullName @('--offline-only', '-c', (Join-Path $stage 'config/config.xml'), '-p', $packages, $setup)
    Write-Host "Installateur autonome : $setup"
} finally {
    if (Test-Path $stage) {
        $resolvedStage = (Resolve-Path -LiteralPath $stage).Path
        if ([IO.Path]::GetDirectoryName($resolvedStage) -ne [IO.Path]::GetTempPath().TrimEnd('\','/') -or
            [IO.Path]::GetFileName($resolvedStage) -notmatch '^SCMixer-installer-[\d.]+-[a-f0-9]{32}$') { throw "Staging inattendu : $resolvedStage" }
        Remove-Item -LiteralPath $resolvedStage -Recurse -Force
    }
}
