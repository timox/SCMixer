# One observer per instance. stdin/stdout carry engine-private JSON commands and confirmations.
param([int]$ServerPid, [string]$HostExecutable)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$ProgressPreference = 'SilentlyContinue'
$owned = $null
function Report($message) { [Console]::WriteLine(($message | ConvertTo-Json -Compress)); [Console]::Out.Flush() }
function Inventory {
    if ($server.HasExited) { throw 'scsynth est arrete.' }
    Get-CimInstance Win32_Process -Filter "ParentProcessId = $ServerPid AND Name = 'host.exe'" |
        Where-Object { $_.ExecutablePath -eq $HostExecutable -and $_.CommandLine -match "^\s*(?:`"[^\`"]*host\.exe`"|\S*host\.exe)\s+bridge\s+$ServerPid\s+" }
}
function Claim {
    if ($null -ne $script:owned) { return }
    $new = @(Inventory | Where-Object { "$($_.ProcessId):$($_.CreationDate.Ticks)" -notin $baseline })
    if ($new.Count -ne 1) { throw "Ejection indisponible : $($new.Count) nouvel auxiliaire VST identifiable." }
    $proc = [Diagnostics.Process]::GetProcessById($new[0].ProcessId)
    try {
        $null = $proc.Handle
        if ($proc.MainModule.FileName -ne $HostExecutable -or [Math]::Abs(($proc.StartTime - $new[0].CreationDate).TotalMilliseconds) -gt 1) { throw 'Identite du processus modifiee.' }
        $script:owned = $proc
    } finally { if ($null -eq $script:owned) { $proc.Dispose() } }
}
function Terminate-Owned {
    if ($null -ne $owned -and -not $owned.HasExited) {
        if (-not [SCMixer.VstHandle]::TerminateProcess($owned.Handle, 1) -and -not $owned.HasExited) { throw 'Windows a refuse la terminaison.' }
        if (-not $owned.WaitForExit(3000)) { throw 'Terminaison du processus non confirmee.' }
    }
}
try {
    Add-Type -Namespace SCMixer -Name VstHandle -MemberDefinition @"
[System.Runtime.InteropServices.DllImport("kernel32.dll", SetLastError=true)]
public static extern bool TerminateProcess(System.IntPtr handle, uint exitCode);
"@
    $server = [Diagnostics.Process]::GetProcessById($ServerPid)
    $null = $server.Handle
    if ($server.ProcessName -ne 'scsynth') { throw 'Le PID moteur ne designe pas scsynth.' }
    $baseline = @(Inventory | ForEach-Object { "$($_.ProcessId):$($_.CreationDate.Ticks)" })
    Report @{ event = 'ready' }
    $reader = [IO.StreamReader]::new([Console]::OpenStandardInput())
    while ($true) {
        $pending = $reader.ReadLineAsync()
        while (-not $pending.Wait(200)) {
            if ($null -ne $owned -and $owned.HasExited) { Report @{ event = 'crash'; pid = $owned.Id }; return }
            if ($server.HasExited) { throw 'scsynth est arrete.' }
        }
        $line = $pending.Result
        if ($null -eq $line) { return }
        $request = $line | ConvertFrom-Json
        try {
            switch ($request.command) {
                'claim' { Claim }
                'eject' { Claim; Terminate-Owned }
                'close' { Terminate-Owned }
                default { throw 'Commande inconnue.' }
            }
            Report @{ id = $request.id; pid = $(if ($owned) { $owned.Id }); ok = $true }
            if ($request.command -ne 'claim') { return }
        } catch { Report @{ id = $request.id; ok = $false; reason = $_.Exception.Message } }
    }
} catch { Report @{ event = 'error'; reason = $_.Exception.Message }; exit 1 }
finally {
    if ($owned) { try { Terminate-Owned } finally { $owned.Dispose() } }
    if ($server) { $server.Dispose() }
}
