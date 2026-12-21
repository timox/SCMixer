// Les outils de mise à jour et de réparation utilisent aussi ce chemin.
var nodeProgram = "node";

function Controller()
{
    if (installer.isInstaller())
        installer.setDefaultPageVisible(QInstaller.ComponentSelection, false);
}

function nodeVersion()
{
    var result;
    try {
        result = installer.execute(nodeProgram, ["--version"]);
    } catch (error) {
        return null;
    }
    if (!result || result.length < 2 || result[1] !== 0)
        return null;
    return /^v(\d+)\.\d+\.\d+$/.exec(String(result[0]).trim());
}

function ensureNode(interactive)
{
    var version = nodeVersion();
    if (version && Number(version[1]) >= 22)
        return "";
    var reason = version ? "Node.js " + version[0] + " est trop ancien." : "Node.js est introuvable ou inutilisable.";
    var manual = "Installez Node.js 22 ou supérieur depuis https://nodejs.org/ avec l’option « Add to PATH », puis relancez SCMixer Setup.";
    if (!interactive || QMessageBox.question("scmixer.node.download", "Installer Node.js",
            reason + " Le moteur de SCMixer nécessite Node.js 22 ou supérieur.\n\n"
            + "Télécharger Node.js 24 LTS pour Windows x64 depuis nodejs.org et ouvrir son assistant d’installation ?\n\n"
            + "Conservez l’option « Add to PATH ». Windows peut demander votre autorisation. SCMixer reprendra après cette étape.",
            QMessageBox.Yes | QMessageBox.No, QMessageBox.No) !== QMessageBox.Yes)
        return reason + "\n" + manual;

    var result = installer.execute("powershell.exe",
        ["-NoProfile", "-NonInteractive", "-EncodedCommand", "@NODE_INSTALL@"], "", "UTF-8", "UTF-8");
    var code = result && result.length >= 2 ? result[1] : -1;
    if (code === 1602)
        return "Installation de Node.js annulée.\n" + manual;
    if (code === 3010)
        return "Redémarrez Windows pour terminer l’installation de Node.js, puis relancez SCMixer Setup.";
    if (code === 10)
        return "Le fichier Node.js n’a pas passé les contrôles d’intégrité et de signature.\n" + manual;
    if (code === 11)
        return "Node.js reste absent du PATH.\n" + manual;
    if (code !== 0 || !result[0])
        return "Échec du téléchargement ou de l’installation de Node.js (code " + code + ").\n" + manual;
    nodeProgram = String(result[0]).trim();
    version = nodeVersion();
    return version && Number(version[1]) >= 22 ? "" :
        "La commande node du PATH ne fournit toujours pas Node.js 22 ou supérieur. Vérifiez l’ordre des dossiers du PATH.\n" + manual;
}

Controller.prototype.IntroductionPageCallback = function ()
{
    if (!installer.isInstaller())
        return;
    var interactive = !installer.isCommandLineInstance();
    if (!interactive)
        installer.autoAcceptMessageBoxes();
    var missing = ensureNode(interactive);
    if (!missing) {
        if (interactive && !this.offeredTimox) {
            this.offeredTimox = true;
            offerTimox();
        }
        return;
    }
    QMessageBox.critical("scmixer.prerequisites", "Prérequis manquants",
                         missing + "\n\nL’installation est arrêtée.", QMessageBox.Ok);
    gui.rejectWithoutPrompt();
};

// Comparer les composantes numériques, y compris les anciennes versions à quatre nombres.
function compareVersions(a, b)
{
    var left = a.split(".");
    var right = b.split(".");
    for (var i = 0; i < 4; ++i) {
        var difference = Number(left[i] || 0) - Number(right[i] || 0);
        if (difference !== 0)
            return difference;
    }
    return 0;
}

function offerTimox()
{
    var script = "eval(Buffer.from('@TIMOX@','base64').toString('utf8'))";
    var result = installer.execute(nodeProgram, ["-e", script, "detect"]);
    var current = result && result[1] === 0 ? String(result[0]).trim() : null;
    var title = "TimoxVasio (facultatif)";
    if (current === null) {
        QMessageBox.warning("scmixer.timox.detect", title, "Version de TimoxVasio indéterminée. Aucune modification.");
        return;
    }
    if (current && compareVersions(current, "1.5.17") >= 0)
        return;
    var action = current ? "Mettre à jour TimoxVasio " + current + " vers la version " : "Installer TimoxVasio ";
    if (QMessageBox.question("scmixer.timox.download", title,
            action + "1.5.17 ? Le téléchargement depuis GitHub sera vérifié avant de lancer son assistant.\n\n"
            + "Vous pouvez refuser et utiliser directement le pilote ASIO de votre interface.",
            QMessageBox.Yes | QMessageBox.No, QMessageBox.No) !== QMessageBox.Yes)
        return;
    var setup = installer.execute(nodeProgram, ["-e", script, "install"]);
    if (!setup || setup[1] !== 0)
        QMessageBox.warning("scmixer.timox.install", title,
            "Installation de TimoxVasio interrompue. SCMixer peut être installé seul.\n" + (setup ? setup[0] : ""));
}

function offerUpdate(directory, refresh)
{
    var maintenance = directory + "/Desinstaller-SCMixer.exe";
    var version = installer.value("ProductVersion");
    var title = "Mettre à jour SCMixer";
    // Qt transmet le dossier comme argument. Les deux parcours utilisent la même sonde et INSTALL_ROOT.
    var probe = installer.execute(nodeProgram, ["-e",
        "const r=require('node:child_process').spawnSync('powershell.exe',['-NoProfile','-NonInteractive','-EncodedCommand',process.argv[2]],{env:{...process.env,INSTALL_ROOT:process.argv[1]},stdio:['ignore','inherit','ignore'],windowsHide:true});process.exit(r.status??2)",
        directory, "@VERSION_PROBE@"]);
    var installed = probe && probe[1] === 0 ? String(probe[0]).trim().split(/\s+/) : [];
    var valid = /^\d+\.\d+\.\d+(?:\.\d+)?$/;
    if (installed.length !== 3 || !valid.test(version) || !valid.test(installed[0]) ||
            !valid.test(installed[1]) || !valid.test(installed[2])) {
        QMessageBox.warning("scmixer.update.unknown", title,
            "Impossible de vérifier les versions dans " + directory + "/components.xml. L’installation reste inchangée.");
        return;
    }
    var desktop = compareVersions(installed[0], version);
    var engine = compareVersions(installed[1], version);
    if (desktop > 0 || engine > 0) {
        QMessageBox.information("scmixer.update.newer", "Version plus récente déjà installée",
            "Interface " + installed[0] + " · Moteur " + installed[1] + "\nInstallateur SCMixer " + version
            + "\n\nConservez votre installation ou utilisez un installateur plus récent. Aucun fichier modifié.");
        return;
    }
    if (desktop === 0 && engine === 0) {
        if (compareVersions(installed[2], "3.14.1") !== 0) {
            QMessageBox.warning("scmixer.update.runtime", title,
                "SCMixer " + version + " est déjà installé avec SuperCollider " + installed[2]
                + ". La réparation automatique nécessite SuperCollider 3.14.1.");
            return;
        }
        repairInstallation(directory, maintenance, version, refresh);
        return;
    }
    if (QMessageBox.question("scmixer.update.confirm", title,
            "Mettre à jour l’installation de SCMixer vers la version " + version + " ?\n\n" + directory
            + "\n\nLes sessions sont conservées.", QMessageBox.Yes | QMessageBox.No, QMessageBox.No) !== QMessageBox.Yes)
        return;
    if (installer.isProcessRunning("scmixer.exe")) {
        QMessageBox.warning("scmixer.update.running", title, "Ferme SCMixer, puis relance la mise à jour.");
        return;
    }
    var temp = installer.execute(nodeProgram, ["-e", "const p=require('node:path');process.stdout.write(require('node:fs').mkdtempSync(p.join(require('node:os').tmpdir(),'SCMixer-update-')))"], "", "UTF-8", "UTF-8");
    var result = [];
    var logPath = "";
    if (temp.length === 2 && temp[1] === 0 && temp[0]) {
        var staging = temp[0];
        try {
            var repo = installer.fromNativeSeparators(staging) + "/update";
            var extracted = installer.performOperation("CreateLocalRepository", [installer.value("InstallerFilePath"), repo]);
            if (extracted && installer.fileExists(repo + "/Updates.xml")) {
                var repoUrl = "file:///" + encodeURI(repo).replace(/#/g, "%23");
                // Le setup conserve son cache IFW verrouillé pendant l’exécution de l’outil de maintenance.
                result = installer.execute(maintenance, ["--cache-path", staging + "/cache", "--set-temp-repository", repoUrl,
                    "--accept-licenses", "--default-answer", "--confirm-command", "update",
                    "fr.scmixer.desktop", "fr.scmixer.engine"], "", "UTF-8", "UTF-8");
            } else {
                result = ["Impossible de lire les paquets intégrés à cet installateur.", 1];
            }
            if (result[1] !== 0) {
                var detail = result.length ? "Code retour : " + result[1] + "\n\n" + result[0]
                                           : "Impossible de démarrer l’outil de maintenance.";
                var saved = installer.execute(nodeProgram, ["-e", "const fs=require('node:fs');fs.writeFileSync(process.argv[1],fs.readFileSync(0))", staging + ".log"], detail, "UTF-8", "UTF-8");
                if (saved[1] === 0)
                    logPath = installer.toNativeSeparators(staging + ".log");
            }
        } finally {
            installer.execute(nodeProgram, ["-e", "require('node:fs').rmSync(process.argv[1],{recursive:true,force:true})", staging]);
        }
    }
    if (result.length === 2 && result[1] === 0) {
        QMessageBox.information("scmixer.update.done", title, "La mise à jour de SCMixer est terminée.");
        gui.rejectWithoutPrompt();
    } else {
        var message = result[1] === 3
            ? "L’outil de maintenance ne trouve aucune mise à jour applicable.\nInterface " + installed[0]
                + " · Moteur " + installed[1] + " · Installateur " + version
            : "La mise à jour de SCMixer n’a pas abouti.";
        if (logPath)
            message += "\n\nJournal de mise à jour :\n" + logPath;
        QMessageBox.critical("scmixer.update.failed", title, message);
    }
}

function repairInstallation(directory, maintenance, version, refresh)
{
    var title = "Réparer SCMixer";
    if (QMessageBox.question("scmixer.repair.confirm", title,
            "SCMixer " + version + " est déjà installé dans ce dossier.\n\n" + directory
            + "\n\nRéparer SCMixer ? L’installation en place est retirée puis réinstallée à l’identique. "
            + "Les sessions et presets (%LOCALAPPDATA%\\SCMixer) sont conservés.",
            QMessageBox.Yes | QMessageBox.No, QMessageBox.No) !== QMessageBox.Yes)
        return;
    if (installer.isProcessRunning("scmixer.exe")) {
        QMessageBox.warning("scmixer.repair.running", title, "Ferme SCMixer, puis relance la réparation.");
        return;
    }
    var result = installer.execute(maintenance, ["--default-answer", "--accept-licenses", "--confirm-command", "purge"],
                                   "", "UTF-8", "UTF-8");
    // Sous Windows, IFW termine le retrait de son propre exécutable après la sortie du processus.
    if (result.length === 2 && result[1] === 0) {
        var removed = installer.execute(nodeProgram, ["-e",
            "const fs=require('node:fs');const until=Date.now()+10000;while(fs.existsSync(process.argv[1])&&Date.now()<until)Atomics.wait(new Int32Array(new SharedArrayBuffer(4)),0,0,100);process.exit(fs.existsSync(process.argv[1])?1:0)",
            directory + "/Desinstaller-SCMixer.exe"], "", "UTF-8", "UTF-8");
        if (removed.length !== 2 || removed[1] !== 0)
            result = ["L’outil de maintenance est encore présent après le retrait.", 1];
    }
    if (result.length !== 2 || result[1] !== 0 || installer.fileExists(directory + "/Desinstaller-SCMixer.exe")) {
        var detail = result.length ? "Code retour : " + result[1] + "\n\n" + result[0] : "Impossible de démarrer l’outil de maintenance.";
        QMessageBox.critical("scmixer.repair.failed", title, "Le retrait de l’installation en place n’a pas abouti.\n\n" + detail);
        return;
    }
    QMessageBox.information("scmixer.repair.ready", title,
        "L’installation en place est retirée. Cliquer sur Suivant pour réinstaller SCMixer " + version + " dans le même dossier.");
    if (refresh)
        refresh();
}

Controller.prototype.TargetDirectoryPageCallback = function ()
{
    if (!installer.isInstaller() || installer.isCommandLineInstance())
        return;
    var page = gui.pageWidgetByObjectName("TargetDirectoryPage");
    if (!this.targetMessage) {
        this.targetMessage = page.MessageLabel.text;
        var field = page.TargetDirectoryLineEdit;
        var standard = installer.value("ApplicationsDirX64") + "/SCMixer";
        if (installer.fileExists(standard + "/Desinstaller-SCMixer.exe")) {
            field.text = installer.toNativeSeparators(standard);
            field.readOnly = true;
            if (page.TargetDirectoryButton)
                page.TargetDirectoryButton.enabled = false;
        }
        var label = page.MessageLabel;
        var message = this.targetMessage;
        var selectedInstallation = function () {
            var dir = installer.fromNativeSeparators(field.text.trim()).replace(/\/+$/, "");
            return dir && installer.fileExists(dir + "/Desinstaller-SCMixer.exe") ? dir : "";
        };
        this.selectedInstallation = selectedInstallation;
        this.refreshUpdateLink = function () {
            label.setText(selectedInstallation()
                ? 'SCMixer est déjà installé dans ce dossier. <a href="update">Mettre à jour SCMixer</a>.'
                : message);
        };
        field.textChanged.connect(this.refreshUpdateLink);
        var refresh = this.refreshUpdateLink;
        label.linkActivated.connect(function () {
            var dir = selectedInstallation();
            if (dir)
                offerUpdate(dir, refresh);
        });
        installer.setMessageBoxAutomaticAnswer("TargetDirectoryInUse", QMessageBox.No);
    }
    this.refreshUpdateLink();
    var directory = this.selectedInstallation();
    if (directory)
        offerUpdate(directory, this.refreshUpdateLink);
};
