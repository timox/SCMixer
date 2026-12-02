// Prérequis vérifiés avant toute installation : Node.js (exécute le service moteur) et le pilote ASIO
// TimoxVasio (seul périphérique audio du moteur ; son pilote doit déjà être installé). Un prérequis absent : message
// explicite et arrêt de l'installation. La désinstallation n'est pas concernée.

function Controller()
{
}

function missingPrerequisites()
{
    var missing = [];
    var node = installer.execute("cmd", ["/c", "node --version"]);
    if (!node || node.length < 2 || node[1] !== 0 || String(node[0]).indexOf("v") !== 0)
        missing.push("Node.js est introuvable (commande « node » absente du PATH). Installer Node.js 22 ou plus récent.");
    var asio = installer.execute("reg", ["query", "HKLM\\SOFTWARE\\ASIO\\TimoxVasio"]);
    if (!asio || asio.length < 2 || asio[1] !== 0)
        missing.push("Le pilote ASIO TimoxVasio n'est pas enregistré (clé HKLM\\SOFTWARE\\ASIO\\TimoxVasio absente). Installer TimoxVasio avant SCMixer.");
    return missing;
}

Controller.prototype.IntroductionPageCallback = function ()
{
    if (!installer.isInstaller())
        return;
    if (installer.isCommandLineInstance())
        installer.autoAcceptMessageBoxes();
    var missing = missingPrerequisites();
    if (missing.length === 0)
        return;
    QMessageBox.critical("scmixer.prerequisites", "Prérequis manquants",
                         missing.join("\n\n") + "\n\nL'installation est arrêtée.", QMessageBox.Ok);
    gui.rejectWithoutPrompt();
};

function offerUpdate(directory)
{
    var maintenance = directory + "/Desinstaller-SCMixer.exe";
    var version = installer.value("ProductVersion");
    var repoName = "SCMixer-" + version + "-UpdateRepo";
    var archive = installer.value("InstallerDirPath") + "/" + repoName + ".zip";
    var title = "Mettre à jour SCMixer";
    if (QMessageBox.question("scmixer.update.confirm", title,
            "Mettre à jour l’installation de SCMixer vers la version " + version + " ?\n\n" + directory
            + "\n\nLes sessions sont conservées.", QMessageBox.Yes | QMessageBox.No, QMessageBox.No) !== QMessageBox.Yes)
        return;
    var probe = installer.execute("powershell.exe", ["-NoProfile", "-NonInteractive", "-EncodedCommand", "@VERSION_PROBE@"], directory + "\n", "UTF-8", "UTF-8");
    if (probe.length === 2 && probe[1] === 0) {
        QMessageBox.information("scmixer.update.current", title, "SCMixer " + version + " est déjà à jour.");
        gui.rejectWithoutPrompt();
        return;
    }
    if (installer.isProcessRunning("scmixer.exe")) {
        QMessageBox.warning("scmixer.update.running", title, "Ferme SCMixer, puis relance la mise à jour.");
        return;
    }
    if (!installer.fileExists(archive)) {
        QMessageBox.warning("scmixer.update.archive", title,
            "Place le fichier " + repoName + ".zip à côté du setup, puis relance la mise à jour.");
        return;
    }

    var temp = installer.execute("node", ["-e", "const p=require('node:path');process.stdout.write(require('node:fs').mkdtempSync(p.join(require('node:os').tmpdir(),'SCMixer-update-')))"], "", "UTF-8", "UTF-8");
    var result = [];
    var logPath = "";
    if (temp.length === 2 && temp[1] === 0 && temp[0]) {
        var staging = temp[0];
        try {
            var extracted = installer.execute("tar.exe", ["-xf", archive, "-C", staging]);
            var repo = installer.fromNativeSeparators(staging) + "/" + repoName;
            if (extracted.length === 2 && extracted[1] === 0 && installer.fileExists(repo + "/Updates.xml")) {
                var repoUrl = "file:///" + encodeURI(repo).replace(/#/g, "%23");
                // Le setup conserve son cache IFW verrouillé pendant l’exécution de l’outil de maintenance.
                result = installer.execute(maintenance, ["--cache-path", staging + "/cache", "--set-temp-repository", repoUrl,
                    "--accept-licenses", "--default-answer", "--confirm-command", "update",
                    "fr.scmixer.desktop", "fr.scmixer.engine"], "", "UTF-8", "UTF-8");
            } else {
                result = extracted.length ? extracted : ["Impossible d’extraire le dépôt de mise à jour.", 1];
                if (result[1] === 0)
                    result = ["Le dépôt de mise à jour est incomplet (Updates.xml manquant).", 1];
            }
            if (result[1] !== 0) {
                var detail = result.length ? "Code retour : " + result[1] + "\n\n" + result[0]
                                           : "Impossible de démarrer l’outil de maintenance.";
                var saved = installer.execute("node", ["-e", "const fs=require('node:fs');fs.writeFileSync(process.argv[1],fs.readFileSync(0))", staging + ".log"], detail, "UTF-8", "UTF-8");
                if (saved[1] === 0)
                    logPath = installer.toNativeSeparators(staging + ".log");
            }
        } finally {
            installer.execute("node", ["-e", "require('node:fs').rmSync(process.argv[1],{recursive:true,force:true})", staging]);
        }
    }
    if (result.length === 2 && result[1] === 0) {
        QMessageBox.information("scmixer.update.done", title, "La mise à jour de SCMixer est terminée.");
        gui.rejectWithoutPrompt();
    } else {
        var message = "La mise à jour de SCMixer n’a pas abouti.";
        if (logPath)
            message += "\n\nJournal de mise à jour :\n" + logPath;
        QMessageBox.critical("scmixer.update.failed", title, message);
    }
}

Controller.prototype.TargetDirectoryPageCallback = function ()
{
    if (!installer.isInstaller() || installer.isCommandLineInstance())
        return;
    var page = gui.pageWidgetByObjectName("TargetDirectoryPage");
    if (!this.targetMessage) {
        this.targetMessage = page.MessageLabel.text;
        var field = page.TargetDirectoryLineEdit;
        var label = page.MessageLabel;
        var message = this.targetMessage;
        var selectedInstallation = function () {
            var dir = installer.fromNativeSeparators(field.text.trim()).replace(/\/+$/, "");
            return dir && installer.fileExists(dir + "/Desinstaller-SCMixer.exe") ? dir : "";
        };
        this.selectedInstallation = selectedInstallation;
        this.refreshUpdateLink = function () {
            label.setText(selectedInstallation()
                ? 'SCMixer est déjà installé dans ce dossier. <a href="update">Mettre à jour SCMixer</a> ou choisir un autre dossier.'
                : message);
        };
        field.textChanged.connect(this.refreshUpdateLink);
        label.linkActivated.connect(function () {
            var dir = selectedInstallation();
            if (dir)
                offerUpdate(dir);
        });
        installer.setMessageBoxAutomaticAnswer("TargetDirectoryInUse", QMessageBox.No);
    }
    this.refreshUpdateLink();
    var directory = this.selectedInstallation();
    if (directory)
        offerUpdate(directory);
};
