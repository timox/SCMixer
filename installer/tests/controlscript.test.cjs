const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const test = require('node:test');
const { runInNewContext } = require('node:vm');

const source = readFileSync(join(__dirname, '../config/controlscript.qs'), 'utf8');
const directory = 'C:/Program Files/SCMixer';
const maintenance = `${directory}/Desinstaller-SCMixer.exe`;
const archive = 'D:/Livraison/SCMixer-0.1.26-UpdateRepo.zip';
const staging = 'C:/Temp/Timo #1/SCMixer-update-test';
const repo = `${staging}/SCMixer-0.1.26-UpdateRepo`;

function scenario({ reply = 1, missingArchive = false, running = false, updateStatus = 0 } = {}) {
    const calls = [];
    const installer = {
        value: key => ({ ProductVersion: '0.1.26', InstallerDirPath: 'D:/Livraison' })[key],
        fileExists: path => [archive, `${repo}/Updates.xml`].includes(path) && !(path === archive && missingArchive),
        isProcessRunning: () => running,
        fromNativeSeparators: path => path.replaceAll('\\', '/'),
        toNativeSeparators: path => path,
        execute(program, args, stdin) {
            calls.push([program, ...args]);
            if (program === 'node' && args[1].includes('mkdtempSync')) return [staging, 0];
            if (program === 'node' && args[1].includes('writeFileSync')) {
                assert.equal(args[2], `${staging}.log`);
                assert.ok(stdin.includes('maintenance output'));
            }
            if (program === maintenance) return ['maintenance output', updateStatus];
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
    context.offerUpdate(directory);
    return calls;
}

test('declining the confirmation leaves the installation untouched', () => {
    assert.deepEqual(scenario({ reply: 2 }), [['scmixer.update.confirm']]);
});

test('running SCMixer or missing media prevents the maintenance command', () => {
    assert.deepEqual(scenario({ running: true }), [['scmixer.update.confirm'], ['scmixer.update.running']]);
    assert.deepEqual(scenario({ missingArchive: true }), [['scmixer.update.confirm'], ['scmixer.update.archive']]);
});

test('confirmation updates only Desktop and Engine using the selected location', () => {
    const calls = scenario();
    assert.deepEqual(calls[2], ['tar.exe', '-xf', archive, '-C', staging]);
    assert.deepEqual(calls[3], [maintenance, '--cache-path', `${staging}/cache`, '--set-temp-repository',
        'file:///C:/Temp/Timo%20%231/SCMixer-update-test/SCMixer-0.1.26-UpdateRepo',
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
