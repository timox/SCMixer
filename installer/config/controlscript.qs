// Prérequis vérifiés avant toute installation : Node.js 22 ou plus récent (exécute le service moteur) et le pilote
// ASIO TimoxVasio (seul périphérique audio du moteur ; son pilote doit déjà être installé). Si Node.js manque, le setup
// propose de télécharger l'installateur officiel de nodejs.org, vérifie sa somme SHA-256 et le lance. Un prérequis
// toujours absent : message explicite et arrêt de l'installation. La désinstallation n'est pas concernée.

var NODE_MINIMUM_MAJOR = 22;
var NODE_VERSION = "26.14.0";
var NODE_MSI = "node-v" + NODE_VERSION + "-x64.msi";
var NODE_URL = "https://nodejs.org/dist/v" + NODE_VERSION + "/" + NODE_MSI;
// https://nodejs.org/dist/v26.14.0/SHASUMS256.txt
var NODE_SHA256 = "15733229f9d24a1f152926ec7fe0ecde91060df53f260eef24ddcb24767237c5";

// Commande Node utilisée par le setup. Le PATH du setup ne voit pas une installation faite pendant son exécution :
// on passe alors par le chemin complet.
var nodeCommand = "node";

function Controller()
{
}

function succeeded(result)
{
    return result && result.length >= 2 && result[1] === 0;
}

function nodeMajor(result)
{
    var match = succeeded(result) ? /^v(\d+)\./.exec(String(result[0]).trim()) : null;
    return match ? parseInt(match[1], 10) : 0;
}

// Renvoie la commande d'un Node.js utilisable, ou "" s'il n'y en a pas.
function findNode()
{
    if (nodeMajor(installer.execute("cmd", ["/c", "node --version"])) >= NODE_MINIMUM_MAJOR)
        return "node";
    var installed = installer.environmentVariable("ProgramFiles") + "\\nodejs\\node.exe";
    if (installer.fileExists(installed) && nodeMajor(installer.execute(installed, ["--version"])) >= NODE_MINIMUM_MAJOR)
        return installed;
    return "";
}

// Télécharge, vérifie et installe Node.js. Renvoie "" en cas de succès, sinon le motif de l'échec.
function installNode()
{
    var msi = installer.environmentVariable("TEMP") + "\\" + NODE_MSI;
    var download = installer.execute("curl.exe", ["-fsSL", "--retry", "2", "-o", msi, NODE_URL]);
    if (!succeeded(download))
        return "Le téléchargement de Node.js a échoué (" + NODE_URL + ").";
    var hash = installer.execute("certutil", ["-hashfile", msi, "SHA256"]);
    var lines = succeeded(hash) ? String(hash[0]).split(/\r?\n/) : [];
    var digest = lines.length > 1 ? lines[1].replace(/\s/g, "").toLowerCase() : "";
    if (digest !== NODE_SHA256) {
        installer.execute("cmd", ["/c", "del", "/q", msi]);
        return "Le fichier téléchargé ne correspond pas à l'installateur officiel de Node.js " + NODE_VERSION
            + " (somme SHA-256 différente). Il a été supprimé.";
    }
    var setup = installer.execute("msiexec", ["/i", msi, "/passive", "/norestart"]);
    installer.execute("cmd", ["/c", "del", "/q", msi]);
    if (!setup || setup.length < 2 || (setup[1] !== 0 && setup[1] !== 3010))
        return "L'installation de Node.js " + NODE_VERSION + " n'a pas abouti (code msiexec "
            + (setup && setup.length >= 2 ? setup[1] : "inconnu") + ").";
    return "";
}

function missingPrerequisites()
{
    var missing = [];
    var node = findNode();
    if (!node) {
        var answer = QMessageBox.question("scmixer.node.install", "Node.js requis",
            "SCMixer a besoin de Node.js " + NODE_MINIMUM_MAJOR + " ou plus récent pour son service moteur, "
            + "et il est introuvable.\n\nTélécharger et installer Node.js " + NODE_VERSION + " LTS depuis nodejs.org ? "
            + "Le fichier est vérifié par sa somme SHA-256 avant d'être lancé.",
            QMessageBox.Yes | QMessageBox.No, QMessageBox.Yes);
        if (answer === QMessageBox.Yes) {
            var failure = installNode();
            node = failure ? "" : findNode();
            if (failure)
                missing.push(failure);
            else if (!node)
                missing.push("Node.js " + NODE_VERSION + " est installé mais reste introuvable. Redémarrer Windows, puis relancer le setup.");
        } else {
            missing.push("Node.js " + NODE_MINIMUM_MAJOR + " ou plus récent est requis : https://nodejs.org");
        }
    }
    if (node)
        nodeCommand = node;
    var asio = installer.execute("reg", ["query", "HKLM\\SOFTWARE\\ASIO\\TimoxVasio"]);
    if (!succeeded(asio))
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

    var temp = installer.execute(nodeCommand, ["-e", "const p=require('node:path');process.stdout.write(require('node:fs').mkdtempSync(p.join(require('node:os').tmpdir(),'SCMixer-update-')))"], "", "UTF-8", "UTF-8");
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
                var saved = installer.execute(nodeCommand, ["-e", "const fs=require('node:fs');fs.writeFileSync(process.argv[1],fs.readFileSync(0))", staging + ".log"], detail, "UTF-8", "UTF-8");
                if (saved[1] === 0)
                    logPath = installer.toNativeSeparators(staging + ".log");
            }
        } finally {
            installer.execute(nodeCommand, ["-e", "require('node:fs').rmSync(process.argv[1],{recursive:true,force:true})", staging]);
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
