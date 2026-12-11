[CmdletBinding()]
param([string]$ScDir='C:\Program Files\SuperCollider-3.14.1',[Parameter(Mandatory)][string]$Report)
$ErrorActionPreference='Stop'
$info=[Diagnostics.ProcessStartInfo]::new((Join-Path $ScDir 'sclang.exe'))
$info.UseShellExecute=$false
$info.CreateNoWindow=$true
$info.RedirectStandardOutput=$true
$info.RedirectStandardError=$true
foreach($arg in '-a','--include-path',(Join-Path $ScDir 'SCClassLibrary'),'-u','57168',(Join-Path $PSScriptRoot '../tests/sc/lane-spectrum-cpu.scd')){$info.ArgumentList.Add($arg)}
$process=[Diagnostics.Process]::Start($info)
$out=$process.StandardOutput.ReadToEndAsync();$err=$process.StandardError.ReadToEndAsync()
try {
 if(!$process.WaitForExit(65000)){$process.Kill($true);throw 'Délai du banc CPU Spectre'}
 $log=$out.GetAwaiter().GetResult()+$err.GetAwaiter().GetResult()
 if($process.ExitCode -ne 0 -or $log -notmatch '(?m)^MX-SPECTRUM-CPU-OK\s*$'){throw $log}
 [IO.File]::WriteAllText([IO.Path]::GetFullPath($Report)+'.log',$log)
 $configuration=[regex]::Match($log,'MX-SPECTRUM-CONFIG ([\d.]+) (\d+)')
 if(!$configuration.Success){throw 'Configuration réelle du banc absente'}
 $rows=@([regex]::Matches($log,'(?m)^MX-SPECTRUM-CPU (\d+) ([\d.]+) ([\d.]+) ([\d.]+) ([\d.]+)')|ForEach-Object{
  @{lanes=[int]$_.Groups[1].Value;averagePercent=[double]::Parse($_.Groups[2].Value,[Globalization.CultureInfo]::InvariantCulture);minimumPercent=[double]::Parse($_.Groups[3].Value,[Globalization.CultureInfo]::InvariantCulture);maximumPercent=[double]::Parse($_.Groups[4].Value,[Globalization.CultureInfo]::InvariantCulture);peakPercent=[double]::Parse($_.Groups[5].Value,[Globalization.CultureInfo]::InvariantCulture)}
 })
 if($rows.Count -ne 4){throw 'Quatre mesures CPU attendues'}
 $reportData=@{utc=[DateTime]::UtcNow.ToString('o');processor=(Get-CimInstance Win32_Processor|Select-Object -First 1 -ExpandProperty Name);driver='MME Microsoft Sound Mapper, serveur dédié';sampleRate=[double]::Parse($configuration.Groups[1].Value,[Globalization.CultureInfo]::InvariantCulture);blockSize=[int]$configuration.Groups[2].Value;warmupSeconds=2;samplesPerCase=20;intervalSeconds=0.2;results=$rows}
 [IO.File]::WriteAllText([IO.Path]::GetFullPath($Report),($reportData|ConvertTo-Json -Depth 5))
 $rows|ConvertTo-Json -Depth 3
} finally {if(!$process.HasExited){$process.Kill($true);$process.WaitForExit()};$process.Dispose()}
