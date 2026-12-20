import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { test } from 'node:test';
import { pathToFileURL } from 'node:url';

// Load a copy next to a Playwright stub. Never import a machine's real browser launcher.
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'test-launcher-'));
const stub = path.join(root, 'node_modules', 'playwright');
fs.mkdirSync(stub, { recursive: true });
fs.writeFileSync(path.join(stub, 'index.js'), 'exports.chromium = {};');
const copy = path.join(root, 'launcher.mjs');
fs.copyFileSync(new URL('../examples/safe_playwright.mjs', import.meta.url), copy);
const helper = new URL('../examples/chromium-features.cjs', import.meta.url);
fs.copyFileSync(helper, path.join(root, 'chromium-features.cjs'));
const { chromium } = await import(pathToFileURL(path.join(stub, 'index.js')));
const original = '--disable-features=DriverFeature,KeepThisOne';
chromium._connection = { toImpl: () => ({ defaultArgs: async () => [original, '--other-default'] }) };
const { launchSafeBrowser, ensureSeededLocalState } = await import(pathToFileURL(copy));
test.after(() => fs.rmSync(root, { recursive: true, force: true }));

test('bundled launch uses the prepared directory and never retries via system Chrome', async () => {
    const calls = [];
    chromium.launch = async () => { calls.push('unseeded'); throw Error('missing'); };
    chromium.launchPersistentContext = async (dir, options) => {
        calls.push(options.channel ?? 'bundled');
        const state = JSON.parse(fs.readFileSync(path.join(dir, 'Local State')));
        assert.equal(state.password_manager.os_password_blank, false);
        assert.match(state.password_manager.os_password_last_changed, /^[1-9]\d{16}$/);
        throw Error('missing');
    };
    await assert.rejects(launchSafeBrowser({ profileDir: root }), /missing/);
    assert.deepEqual(calls, ['bundled']);
});

test('malformed state stays intact', () => {
    const file = path.join(root, 'Local State');
    fs.writeFileSync(file, '{broken');
    assert.throws(() => ensureSeededLocalState(root));
    assert.equal(fs.readFileSync(file, 'utf8'), '{broken');
});

test('merges installed and supplied feature lists once without touching other arguments',
    { skip: process.platform !== 'win32' }, async () => {
        const args = ['--lang=fr', '--disable-features=One,DriverFeature',
            '--disable-features=Two,AutofillAmbientAutofill', '--enable-features=Third'];
        const input = [...args];
        chromium.launchPersistentContext = async (dir, options) => {
            assert.deepEqual(options.ignoreDefaultArgs, [original]);
            const merged = options.args.filter(a => a.startsWith('--disable-features='));
            assert.equal(merged.length, 1);
            assert.deepEqual(merged[0].split('=')[1].split(',').sort(),
                ['AutofillAiWalletPrivatePasses', 'AutofillAmbientAutofill', 'DriverFeature',
                    'KeepThisOne', 'One', 'Two']);
            assert.ok(options.args.includes('--lang=fr'));
            assert.ok(options.args.includes('--enable-features=Third'));
            return { pages: () => [{}], close: async () => {} };
        };
        const job = await launchSafeBrowser({ args, profileDir: path.join(root, 'flags') });
        await job.close();
        assert.deepEqual(args, input);
    });

test('stops if installed driver defaults cannot be inspected',
    { skip: process.platform !== 'win32' }, async (t) => {
        t.mock.method(chromium._connection, 'toImpl', () => null);
        chromium.launchPersistentContext = async () => assert.fail('must not start');
        await assert.rejects(launchSafeBrowser({ profileDir: path.join(root, 'unknown') }), /defaults/i);
    });

test('the same page and prepared profile last for the whole job', async () => {
    const profileDir = path.join(root, 'serial');
    const page = {};
    let closed = false;
    chromium.launchPersistentContext = async (dir, options) => {
        assert.equal(dir, profileDir);
        assert.equal(options.channel, 'chrome');
        assert.ok(fs.existsSync(path.join(dir, 'Local State')));
        return { pages: () => [page], close: async () => { closed = true; } };
    };
    const job = await launchSafeBrowser({ useSystemChrome: true, profileDir });
    assert.equal(job.page, page);
    assert.equal(closed, false);
    await job.close();
    assert.ok(closed);
    assert.ok(fs.existsSync(path.join(profileDir, 'Local State')));
});

test('isolated profile is removed on a failed launch', async () => {
    let profile;
    chromium.launchPersistentContext = async (dir) => {
        profile = dir;
        throw Error('missing');
    };
    try {
        await assert.rejects(launchSafeBrowser({ useSystemChrome: true, parallelSafe: true }), /missing/);
        assert.ok(profile);
        assert.equal(fs.existsSync(profile), false);
    } finally {
        if (profile && path.dirname(profile) === os.tmpdir() && path.basename(profile).startsWith('pw-chrome-seeded-'))
            fs.rmSync(profile, { recursive: true, force: true });
    }
});
