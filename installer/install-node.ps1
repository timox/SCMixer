# Embedded as a UTF-16LE encoded command by build-installer.ps1.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$version = '24.24.0'
$sha256 = '50f26ad6f4edf20c2e85800d344addc9c8173b174c2920cb926d4514282622c6'
$uri = "https://nodejs.org/dist/v$version/node-v$version-x64.msi"
$msi = Join-Path ([IO.Path]::GetTempPath()) ("SCMixer-node-" + [guid]::NewGuid() + ".msi")
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Invoke-WebRequest -UseBasicParsing -Uri $uri -OutFile $msi -TimeoutSec 180 -MaximumRedirection 0
    # Keep the verified file open read-only until Windows Installer finishes.
    $stream = [IO.File]::OpenRead($msi)
    try {
        if ((Get-FileHash -InputStream $stream -Algorithm SHA256).Hash -ne $sha256) { exit 10 }
        $signature = Get-AuthenticodeSignature -LiteralPath $msi
        if ($signature.Status -ne 'Valid' -or
            $signature.SignerCertificate.GetNameInfo('SimpleName', $false) -ne 'OpenJS Foundation') { exit 10 }
        $process = Start-Process -FilePath "$env:SystemRoot\System32\msiexec.exe" -Wait -PassThru `
            -ArgumentList "/i `"$msi`" /norestart"
        if ($process.ExitCode -ne 0) { exit $process.ExitCode }
    } finally { $stream.Dispose() }

    # The running Qt installer still has its original PATH. Use the same
    # executable a newly started SCMixer will find, including a custom path.
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' +
                [Environment]::GetEnvironmentVariable('Path', 'User')
    $node = Get-Command node.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (!$node) { exit 11 }
    [Console]::Write($node.Source)
} finally {
    Remove-Item -LiteralPath $msi -Force -ErrorAction SilentlyContinue
}
