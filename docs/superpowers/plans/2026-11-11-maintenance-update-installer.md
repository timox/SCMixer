# SCMixer Maintenance Update Installer Plan

> **For Codex:** Execute this plan in the current authorized SCMixer work session.

**Goal:** Build a silent installer that updates existing SCMixer installs through Qt Installer Framework without purging the working installation first.

**Architecture:** Keep the offline setup for fresh installations. Generate a compact local IFW repository containing updated desktop and engine packages, ship it beside the setup, and have the PowerShell-free `.cmd` helper invoke the installed Maintenance Tool for updates. If an update fails, leave IFW's existing installation and user session intact.

**Tech Stack:** Qt Installer Framework 4.11 (`repogen`, Maintenance Tool), Windows `cmd` and `tar.exe`, existing Node.js prerequisite.

---

### Task 1: Generate a local update repository

**Files:**
- Modify: `installer/build-installer.ps1`
- Test: generated repository metadata and archive in `installer/dist`

Generate the existing offline setup as before, then create a repository for desktop and engine updates with their IFW dependency packages. Include the dependency payload so Qt Installer Framework can resolve the repository correctly. Package the repository as a ZIP sidecar.

### Task 2: Update silently without purge

**Files:**
- Modify: generated `SCMixer-<version>-Silent.cmd` template in `installer/build-installer.ps1`
- Test: static scan confirms no PowerShell command or `.ps1` invocation in the helper

If a Maintenance Tool exists, unpack the local repository in `%TEMP%` and run its `update` command for desktop and engine. For a fresh install, use the offline setup's `install` command. Keep logs and return codes; never purge first.

### Task 3: Keep release and user instructions aligned

**Files:**
- Modify: `installer/release.ps1`
- Modify: `installer/README.md`

Require and publish the setup, update-repository ZIP, and silent helper together. Document that PowerShell is not required to install, update, or uninstall SCMixer; build/release scripts remain developer tooling.

### Task 4: Verify before upgrading the real install

Build a new local candidate, verify all desktop and engine tests, inspect repository package versions and helper contents, and test IFW's update operation in an isolated temporary installation. Do not alter `C:\Program Files\SCMixer` or start SuperCollider during this validation.
