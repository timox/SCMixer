$ErrorActionPreference = 'Stop'
try {
    $directory = $env:INSTALL_ROOT
    $manifest = [xml](Get-Content -LiteralPath (Join-Path $directory 'components.xml') -Raw)
    $targetVersion = '@VERSION@'
    $expected = @{ 'fr.scmixer.desktop' = $targetVersion; 'fr.scmixer.engine' = $targetVersion; 'fr.scmixer.supercollider' = '3.14.1' }
    foreach ($name in $expected.Keys) {
        $package = @($manifest.Packages.Package | Where-Object Name -eq $name)
        if ($package.Count -ne 1 -or $package[0].Version -ne $expected[$name]) { exit 1 }
    }
    exit 0
} catch { exit 1 }
