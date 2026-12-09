[CmdletBinding(SupportsShouldProcess)]
param([Parameter(Mandatory)][string]$InstallRoot)
$ErrorActionPreference = 'Stop'
$legacy = Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'SCMixer Alpha'
if (!(Test-Path -LiteralPath $legacy)) { return }
if ([IO.Path]::GetFullPath($InstallRoot).TrimEnd('\') -eq $legacy) { throw "Choisir le dossier SCMixer pour remplacer la stable." }
foreach ($name in '.', 'components.xml', 'Desinstaller-SCMixer.exe') {
    $file = Get-Item -LiteralPath (Join-Path $legacy $name)
    if ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Lien inattendu dans l'ancienne installation : $file" }
}
$manifest = [xml](Get-Content -LiteralPath (Join-Path $legacy 'components.xml') -Raw)
if ($manifest.Packages.ApplicationName -ne 'SCMixer Alpha' -or
    @($manifest.Packages.Package.Name | Sort-Object) -join ',' -ne 'fr.scmixer.desktop,fr.scmixer.engine,fr.scmixer.supercollider') {
    throw "Le dossier $legacy ne correspond pas à l'ancienne édition Alpha."
}
if (!$PSCmdlet.ShouldProcess($legacy, "Désinstaller l'ancienne édition Alpha")) { return }
if (Get-Process -Name scmixer -ErrorAction SilentlyContinue) { throw 'Fermer SCMixer puis reprendre la mise à jour.' }
$cache = Join-Path ([IO.Path]::GetTempPath()) ('SCMixer-legacy-' + [guid]::NewGuid().ToString('N'))
try {
    $tool = Join-Path $legacy 'Desinstaller-SCMixer.exe'
    & $tool --cache-path $cache --default-answer --confirm-command purge | Out-Host
    if ($LASTEXITCODE -ne 0 -or (Test-Path -LiteralPath (Join-Path $legacy 'desktop/scmixer.exe'))) {
        throw "La désinstallation de l'ancienne édition Alpha a échoué."
    }
} finally {
    if ((Test-Path -LiteralPath $cache) -and [IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($cache)) -eq [IO.Path]::GetTempPath().TrimEnd('\') -and [IO.Path]::GetFileName($cache) -match '^SCMixer-legacy-[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $cache -Recurse -Force
    }
}
