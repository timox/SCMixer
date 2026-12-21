const { execFileSync, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { createHash } = require('node:crypto');

function installed() {
    const versions = [];
    for (const root of ['HKLM', 'HKCU']) {
        for (const view of ['/reg:64', '/reg:32']) {
            const base = root + '\\Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall';
            const result = spawnSync('reg.exe', ['query', base, '/s', '/f', 'TimoxVasio', '/d', view], { encoding: 'utf8' });
            if (result.error) throw result.error;
            for (const section of result.stdout.split(/\r?\n(?=HKEY_)/)) {
                if (!/DisplayName\s+REG_SZ\s+TimoxVasio(\s+\d+(?:\.\d+){2,3})?\s*$/im.test(section)) continue;
                const key = section.trim().split(/\r?\n/)[0];
                const value = execFileSync('reg.exe', ['query', key, '/v', 'DisplayVersion', view], { encoding: 'utf8' });
                const match = /DisplayVersion\s+REG_SZ\s+(\d+\.\d+\.\d+(?:\.\d+)?)\s*$/im.exec(value);
                if (!match) throw Error('DisplayVersion');
                versions.push(match[1]);
            }
        }
    }
    return versions.sort((a,b) => b.localeCompare(a,'en',{ numeric: true }))[0] || '';
}

async function install() {
    const name = 'TimoxVasio-1.5.17-Setup.exe';
    const response = await fetch('https://github.com/timox/TimoxVasio/releases/download/v1.5.17/' + name);
    if (!response.ok) throw Error('HTTP ' + response.status);
    const bytes = Buffer.from(await response.arrayBuffer());
    if (createHash('sha256').update(bytes).digest('hex') !== '6626c4e2e1ed1e7fd8a15bf57226e6f5a6ff25e2a16e82c370d4521851caf8e9')
        throw Error('SHA-256');
    const dir = fs.mkdtempSync(path.join(require('node:os').tmpdir(), 'scmixer-'));
    const file = path.join(dir,name);
    try {
        fs.writeFileSync(file,bytes,{flag:'wx'});
        execFileSync(file, [], { stdio:'ignore' });
    } finally {
        fs.rmSync(file,{force:true});
        fs.rmdirSync(dir);
    }
}
if (process.argv[1] === 'install') install().catch(e => { console.log(e.message); process.exitCode = 1; });
else console.log(installed());
