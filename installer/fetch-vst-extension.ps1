[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Destination,
    [string]$ArchivePath
)
$ErrorActionPreference = 'Stop'
$version = '0.6.2'
$expected = '778767c62f6d1340826fdb9e79d1f623e15104dfa0ba1d6b9c3a5d9ad376a3ef'
$url = 'https://git.iem.at/api/v4/projects/485/uploads/c262d8a3f23a03d761c5d7575772480d/vstplugin_v0.6.2_win64.zip'
$target = [IO.Path]::GetFullPath($Destination)
$parent = Split-Path $target -Parent
New-Item -ItemType Directory -Force $parent | Out-Null
if (!$ArchivePath) {
    $ArchivePath = Join-Path $parent "vstplugin-$version-win64.zip"
    if (!(Test-Path -LiteralPath $ArchivePath)) {
        Invoke-WebRequest -Uri $url -OutFile $ArchivePath
    }
}
$archive = (Resolve-Path -LiteralPath $ArchivePath).Path
if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant() -ne $expected) {
    throw 'Archive VSTPlugin refusée : SHA-256 différent de la distribution qualifiée.'
}
$tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$stage = Join-Path $tempRoot ('SCMixer-VST-' + [guid]::NewGuid().ToString('N'))
try {
    Expand-Archive -LiteralPath $archive -DestinationPath $stage
    $source = Join-Path $stage 'sc/VSTPlugin'
    foreach ($file in 'classes/VSTPlugin.sc','classes/VSTPluginController.sc','plugins/VSTPlugin.scx','plugins/host.exe','LICENSE.txt') {
        if (!(Test-Path -LiteralPath (Join-Path $source $file) -PathType Leaf)) { throw "Distribution VSTPlugin incomplète : $file" }
    }
    if (!(Test-Path -LiteralPath $target)) {
        Copy-Item -LiteralPath $source -Destination $target -Recurse
    }
    $sourceFiles = @(Get-ChildItem -LiteralPath $source -Recurse -File -Force)
    $cachedFiles = @(Get-ChildItem -LiteralPath $target -Recurse -File -Force | Where-Object Name -ne 'scmixer-provenance.json')
    if ($sourceFiles.Count -ne $cachedFiles.Count) { throw 'Cache VSTPlugin différent de la distribution vérifiée : fichiers supplémentaires ou absents.' }
    foreach ($file in $sourceFiles) {
        $relative = $file.FullName.Substring([IO.Path]::GetFullPath($source).TrimEnd('\','/').Length + 1)
        $cached = Join-Path $target $relative
        if (!(Test-Path -LiteralPath $cached -PathType Leaf) -or
            (Get-FileHash -LiteralPath $cached -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash) {
            throw "Cache VSTPlugin différent de l'archive vérifiée : $relative"
        }
    }
    $provenance = @{ version=$version; archiveUrl=$url; archiveSha256=$expected }
    [IO.File]::WriteAllText((Join-Path $target 'scmixer-provenance.json'),($provenance | ConvertTo-Json))
    Write-Output $target
} finally {
    $resolvedStage = [IO.Path]::GetFullPath($stage)
    if (!$resolvedStage.StartsWith($tempRoot,[StringComparison]::OrdinalIgnoreCase) -or
        !(Split-Path $resolvedStage -Leaf).StartsWith('SCMixer-VST-')) { throw 'Chemin de nettoyage VSTPlugin refusé.' }
    if (Test-Path -LiteralPath $resolvedStage) { Remove-Item -LiteralPath $resolvedStage -Recurse -Force }
}
