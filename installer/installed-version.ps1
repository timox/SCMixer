$ErrorActionPreference = 'Stop'
try {
    $manifest = [xml](Get-Content -LiteralPath (Join-Path $env:INSTALL_ROOT 'components.xml') -Raw)
    $versions = foreach ($name in 'fr.scmixer.desktop', 'fr.scmixer.engine', 'fr.scmixer.supercollider') {
        $package = @($manifest.Packages.Package | Where-Object Name -eq $name)
        if ($package.Count -ne 1) { exit 1 }
        [string]$package[0].Version
    }
    [Console]::Write($versions -join ' ')
    exit 0
} catch { exit 1 }
