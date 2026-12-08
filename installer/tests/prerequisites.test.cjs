const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const test = require('node:test');
const { runInNewContext } = require('node:vm');

const source = readFileSync(join(__dirname, '../config/controlscript.qs'), 'utf8');
const installedNode = 'C:\\Program Files\\nodejs\\node.exe';
const msi = 'C:\\Temp\\node-v26.14.0-x64.msi';
const officialHash = '15733229f9d24a1f152926ec7fe0ecde91060df53f260eef24ddcb24767237c5';

// pathNode : version renvoyée par « node » du PATH (null : absent). Après msiexec, Node apparaît sous Program Files.
function scenario({ pathNode = null, reply = 1, hash = officialHash, msiStatus = 0, asio = true } = {}) {
    const calls = [];
    let nodeInstalled = false;
    const installer = {
        environmentVariable: name => ({ ProgramFiles: 'C:\\Program Files', TEMP: 'C:\\Temp' })[name],
        fileExists: path => path === installedNode && nodeInstalled,
        execute(program, args) {
            calls.push([program, ...args]);
            if (program === 'cmd' && args[1] === 'node --version') return pathNode ? [`${pathNode}\r\n`, 0] : ['', 1];
            if (program === installedNode) return ['v26.14.0\r\n', 0];
            if (program === 'certutil') return [`SHA256 hash of ${msi}:\r\n${hash.replace(/(..)/g, '$1 ')}\r\nCertUtil: OK\r\n`, 0];
            if (program === 'msiexec') { nodeInstalled = msiStatus === 0; return ['', msiStatus]; }
            if (program === 'reg') return ['', asio ? 0 : 1];
            return ['', 0];
        },
    };
    const context = {
        installer,
        QMessageBox: { Yes: 1, No: 2, question: id => { calls.push([id]); return reply; } },
    };
    runInNewContext(source, context);
    const missing = context.missingPrerequisites();
    return { calls, missing, nodeCommand: runInNewContext('nodeCommand', context) };
}

const programs = calls => calls.map(call => call[0]);

test('un Node.js récent du PATH suffit : aucune question ni téléchargement', () => {
    const { calls, missing, nodeCommand } = scenario({ pathNode: 'v22.23.5' });
    assert.equal(missing.length, 0);
    assert.equal(nodeCommand, 'node');
    assert.deepEqual(programs(calls), ['cmd', 'reg']);
});

test('Node.js absent : téléchargement, vérification SHA-256, installation puis chemin complet', () => {
    const { calls, missing, nodeCommand } = scenario();
    assert.equal(missing.length, 0);
    assert.equal(nodeCommand, installedNode);
    assert.deepEqual(programs(calls), ['cmd', 'scmixer.node.install', 'curl.exe', 'certutil', 'msiexec', 'cmd', 'cmd', installedNode, 'reg']);
    assert.deepEqual(calls[2], ['curl.exe', '-fsSL', '--retry', '2', '-o', msi, 'https://nodejs.org/dist/v26.14.0/node-v26.14.0-x64.msi']);
    assert.deepEqual(calls[4], ['msiexec', '/i', msi, '/passive', '/norestart']);
    assert.deepEqual(calls[5], ['cmd', '/c', 'del', '/q', msi]);
});

test('un Node.js trop ancien déclenche la même proposition', () => {
    const { calls } = scenario({ pathNode: 'v20.19.0' });
    assert.ok(programs(calls).includes('scmixer.node.install'));
});

test('une somme SHA-256 différente supprime le fichier sans le lancer', () => {
    const { calls, missing } = scenario({ hash: '0'.repeat(64) });
    assert.ok(!programs(calls).includes('msiexec'));
    assert.ok(calls.some(call => call.join(' ') === `cmd /c del /q ${msi}`));
    assert.match(missing[0], /SHA-256 différente/);
});

test('un refus ou un échec de msiexec arrête l’installation avec son motif', () => {
    const declined = scenario({ reply: 2 });
    assert.ok(!programs(declined.calls).includes('curl.exe'));
    assert.match(declined.missing[0], /requis : https:\/\/nodejs\.org/);
    const failed = scenario({ msiStatus: 1603 });
    assert.match(failed.missing[0], /code msiexec 1603/);
});

test('TimoxVasio reste un prérequis bloquant', () => {
    const { missing } = scenario({ pathNode: 'v26.14.0', asio: false });
    assert.equal(missing.length, 1);
    assert.match(missing[0], /HKLM\\SOFTWARE\\ASIO\\TimoxVasio/);
});
