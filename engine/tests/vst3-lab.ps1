[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Extension,
    [Parameter(Mandatory)][string]$Effect,
    [string]$EightChannelEffect,
    [switch]$ManualEject,
    [switch]$RecallOnly,
    [string]$Parameter = '',
    [ValidateRange(0.0,1.0)][double]$Value = 0.65,
    [string]$ScDir = 'C:\Program Files\SuperCollider-3.14.1'
)
$ErrorActionPreference = 'Stop'
$ext = (Resolve-Path -LiteralPath $Extension).Path
$effectPath = (Resolve-Path -LiteralPath $Effect).Path
$helper = (Resolve-Path -LiteralPath (Join-Path $ext 'plugins/host.exe')).Path
$langExe = (Resolve-Path -LiteralPath (Join-Path $ScDir 'sclang.exe')).Path
$lab = New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) ('SCMixer-vst-lab-' + [guid]::NewGuid().ToString('N')))
$conf = Join-Path $lab 'sclang_conf.yaml'
"includePaths:`n  - '$($ext.Replace("'", "''"))'`nexcludePaths: []`npostInlineWarnings: false" | Set-Content -LiteralPath $conf -Encoding utf8NoBOM
$ports = @()
try {
    foreach ($n in 1..2) { $ports += [Net.Sockets.UdpClient]::new([Net.IPEndPoint]::new([Net.IPAddress]::Loopback, 0)) }
    $langPort, $serverPort = $ports | ForEach-Object { $_.Client.LocalEndPoint.Port }
} finally { foreach ($port in $ports) { $port.Dispose() } }
$info = [Diagnostics.ProcessStartInfo]::new($langExe)
$info.UseShellExecute = $false
$info.CreateNoWindow = $true
$info.RedirectStandardOutput = $true
$info.RedirectStandardError = $true
foreach ($arg in '-a','--include-path',(Join-Path $ScDir 'SCClassLibrary'),'-u',"$langPort",'-l',$conf,(Join-Path $PSScriptRoot 'sc/vst3-lab.scd')) { $info.ArgumentList.Add($arg) }
$info.Environment['SCMIXER_VST_LAB'] = $lab.FullName
$info.Environment['SCMIXER_VST_EXT'] = $ext
$info.Environment['SCMIXER_VST_MANUAL'] = if ($ManualEject) { '1' } else { '0' }
$info.Environment['SCMIXER_VST_RECALL_ONLY'] = if ($RecallOnly) { '1' } else { '0' }
$info.Environment['SCMIXER_VST_PARAMETER'] = $Parameter
$info.Environment['SCMIXER_VST_VALUE'] = $Value.ToString([Globalization.CultureInfo]::InvariantCulture)
$info.Environment['SCMIXER_VST_EFFECT'] = $effectPath
if ($EightChannelEffect) {
    if (!$RecallOnly) { throw '-EightChannelEffect requiert -RecallOnly' }
    $info.Environment['SCMIXER_VST_EIGHT'] = (Resolve-Path -LiteralPath $EightChannelEffect).Path
} else { $info.Environment.Remove('SCMIXER_VST_EIGHT') | Out-Null }
$info.Environment['SCMIXER_VST_SERVER_PORT'] = "$serverPort"
# Ouvrir un handle stable avant toute injection de panne ; le PID peut être recyclé.
Add-Type -Name VstFault -Namespace SCMixerLab -MemberDefinition @"
[System.Runtime.InteropServices.DllImport("ntdll.dll")]
public static extern int NtSuspendProcess(System.IntPtr processHandle);
"@
$lang = [Diagnostics.Process]::Start($info)
$outTask = $lang.StandardOutput.ReadToEndAsync()
$errTask = $lang.StandardError.ReadToEndAsync()
$hosts = @()
function Wait-Stage([string]$Name) {
    $deadline = (Get-Date).AddSeconds(65)
    while (-not (Test-Path -LiteralPath (Join-Path $lab $Name))) {
        if ($lang.HasExited -or (Get-Date) -ge $deadline) { throw "Étape '$Name' absente" }
        Start-Sleep -Milliseconds 50
    }
}
function Ack([string]$Name) { [IO.File]::WriteAllText((Join-Path $lab "$Name-ack"), 'ok') }
function New-HostHandle {
    # Instantané unique, arborescence issue du sclang du banc, binaire extrait identique.
    $tree = @(Get-CimInstance Win32_Process -Property ProcessId,ParentProcessId,ExecutablePath,CreationDate)
    $known = @($lang.Id)
    do {
        $children = @($tree | Where-Object { $_.ParentProcessId -in $known -and $_.ProcessId -notin $known })
        $known += @($children | ForEach-Object ProcessId)
    } while ($children.Count)
    $matches = @($tree | Where-Object { $_.ProcessId -in $known -and $_.ExecutablePath -eq $helper -and $_.ProcessId -notin @($hosts | ForEach-Object Id) })
    if ($matches.Count -ne 1) { throw "Identification équivoque : $($matches.Count) nouveau(x) host.exe du banc" }
    $handle = [Diagnostics.Process]::GetProcessById($matches[0].ProcessId)
    $null = $handle.Handle
    if ($handle.MainModule.FileName -ne $helper -or [Math]::Abs(($handle.StartTime - $matches[0].CreationDate).TotalMilliseconds) -gt 1) {
        $handle.Dispose()
        throw 'Identité du processus auxiliaire modifiée'
    }
    return $handle
}
try {
    foreach ($i in 0..1) {
        Wait-Stage "opened-$i"
        if (!$RecallOnly) {
            $hosts += New-HostHandle
            Write-Output "MX-VST-HOST instance=$i pid=$($hosts[$i].Id)"
        }
        Ack "opened-$i"
    }
    if (!$RecallOnly) {
        Wait-Stage 'suspend'
        if ($hosts[0].HasExited -or $hosts[1].HasExited) { throw 'Auxiliaire arrêté avant injection' }
        if ([SCMixerLab.VstFault]::NtSuspendProcess($hosts[0].Handle) -ne 0) { throw 'Suspension refusée' }
        Ack 'suspend'
        Wait-Stage 'eject'
        if ($ManualEject) {
            $null = Read-Host "Instance 0 suspendue, PID $($hosts[0].Id). Entrée pour éjecter (dans les cinq minutes)"
        }
        $hosts[0].Kill()
        if (-not $hosts[0].WaitForExit(3000) -or $hosts[1].HasExited) { throw 'Éjection isolée non confirmée' }
        Ack 'eject'
    }
    $finishTimeout = if ($RecallOnly) { 60000 } else { 12000 }
    if (-not $lang.WaitForExit($finishTimeout)) { throw 'Le banc ne termine pas' }
} finally {
    # Seul l’arbre créé par ce lancement est concerné, y compris si un auxiliaire est suspendu.
    if (-not $lang.HasExited) { $lang.Kill($true); $lang.WaitForExit() }
    foreach ($p in $hosts) { $p.Dispose() }
    $output = $outTask.GetAwaiter().GetResult() + $errTask.GetAwaiter().GetResult()
    $output | Set-Content -LiteralPath (Join-Path $lab 'bench.log')
    ($output -split '\r?\n' | Where-Object { $_ -match '^MX-VST-|^ERROR:|^exception' })
    Write-Output "Journal : $($lab.FullName)/bench.log"
}
if ($output -notmatch '(?m)^MX-VST-OK reprise\s*$' -or $lang.ExitCode -ne 0) { throw 'Échec du banc VST3' }

if ($RecallOnly) {
    node (Join-Path $PSScriptRoot 'vst3-render.mjs') $lab.FullName (Join-Path $ScDir 'scsynth.exe') $ext $Parameter
    if ($LASTEXITCODE -ne 0) { throw 'Échec du rendu hors ligne VST3' }
}
