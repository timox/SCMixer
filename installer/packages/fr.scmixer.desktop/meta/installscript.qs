// Raccourcis directs vers l'interface Qt. À la désinstallation, arrêter le service inscrit par le moteur.

function Component()
{
}

Component.prototype.createOperations = function ()
{
    component.createOperations();
    if (systemInfo.productType !== "windows")
        return;
    var app = "@TargetDir@/desktop/scmixer.exe";
    var options = "workingDirectory=@TargetDir@ iconId=0 description=Interface audio SCMixer";
    component.addOperation("CreateShortcut", app, "@StartMenuDir@/SCMixer.lnk", options);
    component.addOperation("CreateShortcut", app, "@DesktopDir@/SCMixer.lnk", options);
    var runtimeFiles = ["D3Dcompiler_47.dll", "libgcc_s_seh-1.dll", "libstdc++-6.dll", "libwinpthread-1.dll"];
    for (var i = 0; i < runtimeFiles.length; ++i) {
        var payload = "@TargetDir@/desktop/" + runtimeFiles[i] + ".payload";
        component.addOperation("Copy", payload, "@TargetDir@/desktop/" + runtimeFiles[i]);
        component.addOperation("Delete", payload);
    }
    component.addOperation("Execute", "powershell.exe", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
                               "-File", "@TargetDir@/engine/tools/remove-legacy-alpha.ps1", "-InstallRoot", "@TargetDir@");
    component.addOperation("Execute", "cmd", "/c", "exit", "0",
                           "UNDOEXECUTE", "cmd", "/c", "@TargetDir@/engine/engine.cmd", "stop");
};
