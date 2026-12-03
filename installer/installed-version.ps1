# The GUI supplies the target on stdin, the silent installer uses INSTALL_ROOT.
$ErrorActionPreference = 'Stop'
try {
    [Console]::InputEncoding = [Text.UTF8Encoding]::new($false)
    $directory = [Console]::In.ReadLine()
    if (-not $directory) { $directory = $env:INSTALL_ROOT }
    $manifest = [xml](Get-Content -LiteralPath (Join-Path $directory 'components.xml') -Raw)
    foreach ($name in 'fr.scmixer.desktop', 'fr.scmixer.engine') {
        $package = @($manifest.Packages.Package | Where-Object Name -eq $name)
        if ($package.Count -ne 1 -or $package[0].Version -ne '@VERSION@') { exit 1 }
    }
    exit 0
} catch { exit 1 }
