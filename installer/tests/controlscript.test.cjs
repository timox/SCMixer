const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const test = require('node:test');
const { runInNewContext } = require('node:vm');

const source = readFileSync(join(__dirname, '../config/controlscript.qs'), 'utf8');
const directory = 'C:/Program Files/SCMixer';
const maintenance = `${directory}/Desinstaller-SCMixer.exe`;
const staging = 'C:/Temp/Timo #1/SCMixer-update-test';
const repo = `${staging}/update`;
const setup = "D:/Livraison/SCMixer-0.1.26-Setup.exe";

function scenario({ reply = 1, missingArchive = false, running = false, updateStatus = 0, versions = '0.2.19 0.2.19 3.14.1', target = '0.2.20', probeCode = 0, purgeStatus = 0, removalStatus = 0 } = {}) {
    const calls = [];
    const installer = {
        value: key => ({ ProductVersion: target, InstallerFilePath: setup })[key],
        fileExists: path => path === `${repo}/Updates.xml`,
        performOperation(op, args) {
            calls.push([op, ...args]);
            assert.equal(op, 'CreateLocalRepository');
            assert.deepEqual([...args], [setup, repo]);
            return !missingArchive;
        },
        isProcessRunning: () => running,
        fromNativeSeparators: path => path.replaceAll('\\', '/'),
        toNativeSeparators: path => path,
        execute(program, args, stdin) {
            if (program === 'node' && args[1].includes('spawnSync')) {
                assert.equal(args[2], directory);
                return [versions, probeCode];
            }
            if (program === 'node' && args[1].includes('Atomics.wait')) {
                assert.equal(args[2], maintenance);
                return ['', removalStatus];
            }
            calls.push([program, ...args]);
            if (program === 'node' && args[1].includes('mkdtempSync')) return [staging, 0];
            if (program === 'node' && args[1].includes('writeFileSync')) {
                assert.equal(args[2], `${staging}.log`);
                assert.ok(stdin.includes(missingArchive ? 'paquets intégrés' : 'maintenance output'));
            }
            if (program === maintenance) return ['maintenance output', args.includes('purge') ? purgeStatus : updateStatus];
            return ['', 0];
        },
    };
    const context = {
        installer,
        gui: { rejectWithoutPrompt: () => calls.push(['close']) },
        QMessageBox: {
            Yes: 1,
            No: 2,
            question: id => { calls.push([id]); return reply; },
            warning: id => calls.push([id]),
            information: (id, title, message) => calls.push(id === "scmixer.update.newer" ? [id, message] : [id]),
            critical: (id, title, message) => calls.push([id, message]),
        },
    };
    runInNewContext(source, context);
    context.offerUpdate(directory, () => calls.push(['refresh']));
    return calls;
}

test('0.2.19 installée avec le setup 0.2.18 : informer sans lancer de maintenance', () => {
    for (const versions of ['0.2.19 0.2.19 3.14.1', '0.2.19 0.2.17 3.14.1', '0.2.17 0.2.19 3.14.1']) {
        const calls = scenario({ target: '0.2.18', versions });
        assert.equal(calls.length, 1);
        assert.equal(calls[0][0], 'scmixer.update.newer');
        assert.match(calls[0][1], /0\.2\.19.*0\.2\.18/s);
    }
});

test('une sonde en échec ou un manifeste incomplet ne déclenche aucune opération', () => {
    for (const options of [{ probeCode: 1 }, { versions: '0.2.19' }, { versions: 'x 0.2.19 3.14.1' }])
        assert.deepEqual(scenario(options), [['scmixer.update.unknown']]);
    assert.deepEqual(scenario({ versions: '0.2.20 0.2.20 3.15.0' }), [['scmixer.update.runtime']]);
});

test('le code 3 explique l’absence de mise à jour et conserve le journal', () => {
    const calls = scenario({ updateStatus: 3 });
    assert.match(calls.at(-1)[1], /aucune mise à jour applicable/);
    assert.ok(calls.at(-1)[1].includes(staging + '.log'));
    assert.ok(!calls.some(call => call.includes('purge')));
});

test('declining the confirmation leaves the installation untouched', () => {
    assert.deepEqual(scenario({ reply: 2 }), [['scmixer.update.confirm']]);
});

test('running SCMixer or missing media prevents the maintenance command', () => {
    assert.deepEqual(scenario({ running: true }), [['scmixer.update.confirm'], ['scmixer.update.running']]);
    assert.equal(scenario({ missingArchive: true }).at(-1)[0], 'scmixer.update.failed');
});

test('confirmation updates only Desktop and Engine using the selected location', () => {
    const calls = scenario();
    assert.deepEqual(calls[2], ['CreateLocalRepository', setup, repo]);
    assert.deepEqual(calls[3], [maintenance, '--cache-path', `${staging}/cache`, '--set-temp-repository',
        'file:///C:/Temp/Timo%20%231/SCMixer-update-test/update',
        '--accept-licenses', '--default-answer', '--confirm-command', 'update', 'fr.scmixer.desktop', 'fr.scmixer.engine']);
    assert.equal(calls[4][3], staging);
    assert.deepEqual(calls.slice(-2), [['scmixer.update.done'], ['close']]);
});

test('maintenance failure cleans the temporary repository and keeps setup open', () => {
    const calls = scenario({ updateStatus: 1 });
    assert.equal(calls.at(-2)[3], staging);
    const [id, message] = calls.at(-1);
    assert.equal(id, 'scmixer.update.failed');
    assert.ok(message.includes(`${staging}.log`));
    assert.ok(!message.includes('maintenance output'));
});

test('même version : réparer est proposé, et refuser ne touche à rien', () => {
    assert.deepEqual(scenario({ target: '0.2.19', reply: 2 }), [['scmixer.repair.confirm']]);
    assert.deepEqual(scenario({ target: '0.2.19', running: true }), [['scmixer.repair.confirm'], ['scmixer.repair.running']]);
});

test('réparer retire l’installation en place puis laisse l’assistant réinstaller dans le même dossier', () => {
    assert.deepEqual(scenario({ target: '0.2.19' }), [
        ['scmixer.repair.confirm'],
        [maintenance, '--default-answer', '--accept-licenses', '--confirm-command', 'purge'],
        ['scmixer.repair.ready'],
        ['refresh'],
    ]);
    const failed = scenario({ target: '0.2.19', purgeStatus: 1 });
    assert.equal(failed.at(-1)[0], 'scmixer.repair.failed');
    assert.ok(failed.at(-1)[1].includes('Code retour : 1'));
});

test('réparer refuse de continuer si Windows conserve l’outil de maintenance', () => {
    const calls = scenario({ target: '0.2.19', removalStatus: 1 });
    assert.equal(calls.at(-1)[0], 'scmixer.repair.failed');
    assert.ok(!calls.some(call => call[0] === 'refresh'));
});

test('installation complète sans sélection de composants', () => {
    const pages = [];
    const context = {
        installer: { isInstaller: () => true, setDefaultPageVisible: (...args) => pages.push(args) },
        QInstaller: { ComponentSelection: 4 }
    };
    runInNewContext(source, context);
    new context.Controller();
    assert.deepEqual(pages, [[4, false]]);
    for (const id of ['desktop','engine','supercollider']) {
        const xml = readFileSync(join(__dirname, '../packages/fr.scmixer.' + id + '/meta/package.xml'), 'utf8');
        assert.match(xml, /<ForcedInstallation>true<\/ForcedInstallation>/);
    }
});

function introduction({ initial = [], version = "", download = false, cli = false, accept = true, install = true,
                        code = 0, after = 'v24.24.0' } = {}) {
    const executable = 'C:/Program Files/nodejs/node.exe';
    const calls = [];
    const context = {
        installer: {
            isInstaller: () => install,
            isCommandLineInstance: () => cli,
            autoAcceptMessageBoxes() {},

            execute(program, args) {
                if (args[1]?.includes("@TIMOX@")) { calls.push(args[2]); return [version, 0]; }
                calls.push(program);
                if (program === 'node') return initial;
                if (program === 'powershell.exe') {
                    assert.equal(args.at(-1), '@NODE_INSTALL@');
                    return [executable, code];
                }
                assert.equal(program, executable);
                assert.equal(args[0], '--version');
                return [after, 0];
            }
        },
        QMessageBox: {
            Yes: 1, No: 2,
            question(id) { if (id === 'scmixer.timox.download') { calls.push('offer'); return download ? 1 : 2; } calls.push('question'); return accept ? 1 : 2; },
            critical(id, title, text) { calls.push(text); }
        },
        gui: { rejectWithoutPrompt() { calls.push('stop'); } }
    };
    runInNewContext(source, context);
    context.Controller.prototype.IntroductionPageCallback();
    return calls;
}

test('Node 22+ déjà disponible, maintenance et absence du pilote', () => {
    assert.deepEqual(introduction({ initial: ['v22.0.0\r\n', 0] }), ['node', 'detect', 'offer']);
    assert.deepEqual(introduction({ initial: ['v22.0.0', 0], cli: true }), ['node']);
    assert.deepEqual(introduction({ initial: ['v22.0.0', 0], download: true }),
        ['node', 'detect', 'offer', 'install']);
    for (const version of ['1.5.17','1.16.0'])
        assert.deepEqual(introduction({ initial: ['v22.0.0', 0], version }), ['node','detect']);
    assert.deepEqual(introduction({ initial: ['v22.0.0', 0], version: '1.5.9' }), ['node','detect','offer']);
    assert.deepEqual(introduction({ install: false }), []);
});

test('Node absent ou trop ancien, téléchargement accepté et nouvelle vérification', () => {
    for (const initial of [[], ['v21.3.0', 0], ['v22.1.1', 1], ['version inconnue', 0]])
        assert.deepEqual(introduction({ initial }),
            ['node', 'question', 'powershell.exe', 'C:/Program Files/nodejs/node.exe', 'detect', 'offer']);
});

test('aucun téléchargement en ligne de commande ou après refus', () => {
    for (const cli of [false, true]) {
        const calls = introduction({ cli, accept: false });
        assert.equal(calls.includes('powershell.exe'), false);
        assert.equal(calls.includes('question'), !cli);
        assert.equal(calls.at(-1), 'stop');
    }
});

test('aucune poursuite après erreur, annulation, redémarrage ou version toujours invalide', () => {
    for (const code of [1, 10, 11, 1602, 3010])
        assert.equal(introduction({ code }).at(-1), 'stop');
    assert.equal(introduction({ after: 'v20.0.0' }).at(-1), 'stop');
});

test('sonde TimoxVasio · nom avec version, sélection de la version la plus récente, exclusion des autres outils', () => {
    const script = readFileSync(join(__dirname, '../config/timox.cjs'), 'utf8');
    const versions = ['1.5.8','1.16.0','1.5.17'];
    const registry = {
        spawnSync(program, args) {
            assert.equal(program,'reg.exe');
            assert.ok(!args.includes('/e'));
            assert.ok([String.raw`HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall`,
                       String.raw`HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall`].includes(args[1]), args[1]);
            return {stdout: versions.map((v,i) =>
                'HKEY_LOCAL_MACHINE\\' + i + '\r\n    DisplayName    REG_SZ    TimoxVasio' +
                (i ? ' ' + v : '') + '\r\n').join('\r\n') +
                'HKEY_LOCAL_MACHINE\\X\r\n    DisplayName    REG_SZ    TimoxVasio SDK\r\n'};
        },
        execFileSync(program, args) {
            return '    DisplayVersion    REG_SZ    ' + versions[Number(args[1].at(-1))];
        }
    };
    let found;
    runInNewContext(script, {
        process: { argv: ['node','detect'] },
        require: name => name === 'node:child_process' ? registry : require(name),
        console: { log(value) { found=value; } }
    });
    assert.equal(found,'1.16.0');
});
