const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { spawnSync } = require("node:child_process");

test(
  "VSTPlugin : une archive corrompue est refusée avant extraction",
  { skip: process.platform !== "win32" },
  () => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), "scmixer-vst-pin-"));
    try {
      const archive = path.join(dir, "bad.zip"),
        destination = path.join(dir, "extension");
      fs.writeFileSync(archive, "archive corrompue");
      const result = spawnSync(
        "pwsh",
        [
          "-NoProfile",
          "-File",
          path.resolve(__dirname, "../fetch-vst-extension.ps1"),
          "-Destination",
          destination,
          "-ArchivePath",
          archive,
        ],
        { encoding: "utf8", windowsHide: true },
      );
      assert.notEqual(result.status, 0);
      assert.match(result.stderr + result.stdout, /SHA-256/);
      assert.equal(fs.existsSync(destination), false);
    } finally {
      fs.rmSync(dir, { recursive: true, force: true });
    }
  },
);
