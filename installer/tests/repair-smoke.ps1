[CmdletBinding()]
param([Parameter(Mandatory)][string]$Setup,[Parameter(Mandatory)][string]$Version,[Parameter(Mandatory)][string]$Report)
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -ne 'true' -or !$env:RUNNER_TEMP){throw 'Ce test est réservé au runner GitHub, jamais à une installation utilisateur.'}
$runner=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd('\','/')+[IO.Path]::DirectorySeparatorChar
$work=Join-Path $runner ('SCMixer-repair-'+[guid]::NewGuid().ToString('N'))
$root=Join-Path $work 'installation'
if(![IO.Path]::GetFullPath($root).StartsWith($runner,[StringComparison]::OrdinalIgnoreCase)){throw 'Cible de test hors runner'}
New-Item -ItemType Directory -Force $work|Out-Null
$setupExe=(Resolve-Path -LiteralPath $Setup).Path
$source=[IO.File]::ReadAllText((Join-Path $PSScriptRoot '../config/controlscript.qs'))
$probe=[IO.File]::ReadAllText((Join-Path $PSScriptRoot '../installed-version.ps1')).Replace('@VERSION@',$Version)
$source=$source.Replace('@VERSION_PROBE@',[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($probe)))
$fresh=Join-Path $work 'fresh.qs'
# Pas de faux pilote installé : le test désactive uniquement le prérequis matériel dans son contrôleur externe.
[IO.File]::WriteAllText($fresh,$source+"`nController.prototype.IntroductionPageCallback=function() {};`n")
$data=Join-Path $work 'data'
$session=Join-Path $data 'SCMixer/session.json'
New-Item -ItemType Directory -Force (Split-Path $session -Parent)|Out-Null
[IO.File]::WriteAllText($session,'{"qualification":"preserve-session"}')
function RunInstaller([string]$Exe,[string[]]$Arguments,[string]$Label,[bool]$AllowCancelled=$false){
 $info=[Diagnostics.ProcessStartInfo]::new($Exe)
 $info.UseShellExecute=$false;$info.CreateNoWindow=$true;$info.WindowStyle=[Diagnostics.ProcessWindowStyle]::Normal
 $info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
 $info.Environment['LOCALAPPDATA']=$data
 foreach($arg in $Arguments){$info.ArgumentList.Add($arg)}
 $process=[Diagnostics.Process]::Start($info)
 $stdout=$process.StandardOutput.ReadToEndAsync();$stderr=$process.StandardError.ReadToEndAsync()
 try {
  $timedOut=!$process.WaitForExit(120000)
  if($timedOut){$process.Kill($true);$process.WaitForExit()}
  $log=$stdout.GetAwaiter().GetResult()+$stderr.GetAwaiter().GetResult()
  [IO.File]::WriteAllText((Join-Path $work "$Label.log"),$log)
  if($timedOut){throw "Délai : $Label. Journal : $log"}
  if(!$AllowCancelled -and $process.ExitCode -ne 0){throw "Échec $Label ($($process.ExitCode)) : $log"}
  return $log
 }finally{if(!$process.HasExited){$process.Kill($true);$process.WaitForExit()};$process.Dispose()}
}
$installArgs=@('--verbose','--root',$root,'--script',$fresh,'--accept-licenses','--default-answer','--auto-answer','OverwriteTargetDirectory=Yes','--confirm-command','install')
$null=RunInstaller $setupExe $installArgs 'first-install'
$maintenance=Join-Path $root 'Desinstaller-SCMixer.exe'
if(!(Test-Path -LiteralPath $maintenance)){throw 'Outil de maintenance absent'}
$readme=Join-Path $root 'engine/README.md'
$expected=(Get-FileHash -LiteralPath $readme -Algorithm SHA256).Hash
[IO.File]::WriteAllText($readme,'fichier altéré par le test de réparation')
$repair=Join-Path $work 'repair.qs'
$rootJson=ConvertTo-Json $root -Compress
$driver=@"
var originalTargetPage=Controller.prototype.TargetDirectoryPageCallback;
Controller.prototype.IntroductionPageCallback=function() {
 console.log("MX-REPAIR-INTRO installer="+installer.isInstaller()+" cli="+installer.isCommandLineInstance());
 installer.autoAcceptMessageBoxes();
 installer.setMessageBoxAutomaticAnswer("scmixer.repair.confirm",QMessageBox.Yes);
 gui.clickButton(buttons.NextButton,1000);
};
Controller.prototype.TargetDirectoryPageCallback=function() {
 console.log("MX-REPAIR-TARGET");
 var root=$rootJson;
 gui.pageWidgetByObjectName("TargetDirectoryPage").TargetDirectoryLineEdit.text=root;
 originalTargetPage.call(this);
 if(installer.fileExists(root+"/Desinstaller-SCMixer.exe")) throw new Error("Réparation : retrait non confirmé");
 console.log("MX-REPAIR-PURGE-OK");
 gui.clickButton(buttons.CancelButton,1000);
};
"@
[IO.File]::WriteAllText($repair,$source+"`n"+$driver)
$log=RunInstaller $setupExe @('--verbose','--script',$repair) 'repair-purge' $true
if($log -notmatch 'MX-REPAIR-PURGE-OK' -or (Test-Path -LiteralPath $maintenance)){throw "Réparation non confirmée : $log"}
$null=RunInstaller $setupExe $installArgs 'reinstall'
if((Get-FileHash -LiteralPath $readme -Algorithm SHA256).Hash -ne $expected){throw 'Fichier non réparé'}
$manifest=[xml](Get-Content -LiteralPath (Join-Path $root 'components.xml') -Raw)
foreach($id in 'desktop','engine'){
 $package=@($manifest.Packages.Package|Where-Object Name -eq "fr.scmixer.$id")
 if($package.Count -ne 1 -or $package[0].Version -ne $Version){throw "Version réparée incorrecte : $id"}
}
foreach($name in 'classes/VSTPlugin.sc','classes/VSTPluginController.sc','plugins/VSTPlugin.scx','plugins/host.exe','LICENSE.txt'){
 if(!(Test-Path -LiteralPath (Join-Path $root "engine/vendor/VSTPlugin/$name"))){throw "VSTPlugin non installé : $name"}
}
if([IO.File]::ReadAllText($session) -ne '{"qualification":"preserve-session"}'){throw 'Session de test altérée'}
$null=RunInstaller $maintenance @('--default-answer','--accept-licenses','--confirm-command','purge') 'cleanup'
if(Test-Path -LiteralPath (Join-Path $root 'desktop/scmixer.exe')){throw 'Nettoyage de test incomplet'}
if([IO.File]::ReadAllText($session) -ne '{"qualification":"preserve-session"}'){throw 'Session supprimée par la désinstallation'}
$proof=@{version=$Version;utc=[DateTime]::UtcNow.ToString('o');firstInstall=$true;sameVersionRepair=$true;fileRestored=$true;sessionPreserved=$true;vstExtensionInstalled=$true;logs=$work;prerequisiteCheck='désactivé dans le contrôleur de test uniquement, aucun pilote factice'}
[IO.File]::WriteAllText([IO.Path]::GetFullPath($Report),($proof|ConvertTo-Json))
$proof|ConvertTo-Json
