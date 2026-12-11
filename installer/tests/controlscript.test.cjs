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

function scenario({ reply = 1, missingArchive = false, running = false, updateStatus = 0, current = false, purgeStatus = 0, removalStatus = 0 } = {}) {
    const calls = [];
    const installer = {
        value: key => ({ ProductVersion: '0.1.26', InstallerFilePath: setup })[key],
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
                return ['', current ? 0 : 1];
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
            information: id => calls.push([id]),
            critical: (id, title, message) => calls.push([id, message]),
        },
    };
    runInNewContext(source, context);
    context.offerUpdate(directory, () => calls.push(['refresh']));
    return calls;
}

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
    assert.deepEqual(scenario({ current: true, reply: 2 }), [['scmixer.repair.confirm']]);
    assert.deepEqual(scenario({ current: true, running: true }), [['scmixer.repair.confirm'], ['scmixer.repair.running']]);
});

test('réparer retire l’installation en place puis laisse l’assistant réinstaller dans le même dossier', () => {
    assert.deepEqual(scenario({ current: true }), [
        ['scmixer.repair.confirm'],
        [maintenance, '--default-answer', '--accept-licenses', '--confirm-command', 'purge'],
        ['scmixer.repair.ready'],
        ['refresh'],
    ]);
    const failed = scenario({ current: true, purgeStatus: 1 });
    assert.equal(failed.at(-1)[0], 'scmixer.repair.failed');
    assert.ok(failed.at(-1)[1].includes('Code retour : 1'));
});

test('réparer refuse de continuer si Windows conserve l’outil de maintenance', () => {
    const calls = scenario({ current: true, removalStatus: 1 });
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
