import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

// Exercise the actual 0.1.17 config parser, with an empty, isolated browser registry.
const cliDir = process.env.TEST_CLI_DIR || path.join(process.env.APPDATA || '', 'npm/node_modules/@playwright/cli');
const installed = fs.existsSync(path.join(cliDir, 'package.json'));
const script = fileURLToPath(new URL('../scripts/check-playwright-cli.cjs', import.meta.url));

test('CLI preflight distinguishes channel, revision and profile without launching', {
    skip: !installed && 'Set TEST_CLI_DIR to the @playwright/cli 0.1.17 package directory',
}, (t) => {
    const cwd = fs.mkdtempSync(path.join(os.tmpdir(), 'cli-config-'));
    t.after(() => fs.rmSync(cwd, { recursive: true, force: true }));
    const env = { ...process.env, PLAYWRIGHT_BROWSERS_PATH: cwd, PWTEST_CLI_GLOBAL_CONFIG: cwd };
    for (const key of Object.keys(env))
        if (key.startsWith('PLAYWRIGHT_MCP_')) delete env[key];
    function check(...args) {
        const result = spawnSync(process.execPath, [script, '--cli-dir', cliDir, ...args],
            { cwd, env, encoding: 'utf8', timeout: 10000 });
        assert.equal(result.error, undefined);
        return { status: result.status, log: result.stdout + result.stderr };
    }

    for (const args of [[], ['--profile=profile']]) {
        const result = check(...args);
        assert.notEqual(result.status, 0);
        assert.match(result.log, /channel=chrome\b/);
    }
    const missing = check('--browser=chromium');
    assert.notEqual(missing.status, 0);
    assert.match(missing.log, /channel=chrome-for-testing/);
    assert.match(missing.log, /chromium-1232/);
    assert.deepEqual(fs.readdirSync(cwd), []);

    const config = path.join(cwd, 'config.json');
    const executablePath = path.join(cwd, 'chrome-headless-shell.exe');
    fs.writeFileSync(executablePath, 'fixture only');
    fs.writeFileSync(config, JSON.stringify({ browser: { browserName: 'chromium',
        launchOptions: { executablePath }, userDataDir: cwd } }));
    assert.notEqual(check('--config', config).status, 0);
    fs.writeFileSync(path.join(cwd, 'Local State'), JSON.stringify({
        password_manager: { os_password_blank: false, os_password_last_changed: '13441632698039462' },
    }));
    // A valid cache alone must not bypass the feature check.
    const unguarded = check('--config', config);
    assert.notEqual(unguarded.status, 0);
    assert.match(unguarded.log, /Autofill/);
    const preset = JSON.parse(fs.readFileSync(new URL('../examples/playwright-cli-0.1.17.json', import.meta.url)));
    const options = preset.browser.launchOptions;
    options.executablePath = executablePath;
    preset.browser.userDataDir = cwd;
    fs.writeFileSync(config, JSON.stringify(preset));
    const configured = check('--config', config, '--browser=chromium');
    assert.equal(configured.status, 0, configured.log);
    assert.ok(configured.log.includes(executablePath));
    for (const change of [
        { ignoreDefaultArgs: true },
        { ignoreDefaultArgs: ['--disable-features=StaleBuild'] },
        { args: [...options.args, '--disable-features=Other'] },
        { args: [...options.args, '--enable-features=AutofillAmbientAutofill'] },
        { args: ['--disable-features=AutofillAiWalletPrivatePasses,AutofillAmbientAutofill'] },
        { args: [options.args[0].replace(',AutofillAmbientAutofill', '')] },
    ]) {
        preset.browser.launchOptions = { ...options, ...change };
        fs.writeFileSync(config, JSON.stringify(preset));
        assert.notEqual(check('--config', config).status, 0, JSON.stringify(change));
    }
});
