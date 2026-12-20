// Read-only preflight for @playwright/cli 0.1.17 on Windows. Never run the CLI or a browser.
const fs = require('node:fs');
const path = require('node:path');
const { createRequire } = require('node:module');
const { parseArgs } = require('node:util');
const { verifyFlags } = require('../examples/chromium-features.cjs');

async function main() {
    const { values } = parseArgs({ options: {
        'cli-dir': { type: 'string' },
        browser: { type: 'string' },
        config: { type: 'string' },
        profile: { type: 'string' },
        headed: { type: 'boolean' },
    } });
    const dir = values['cli-dir'] || path.join(process.env.APPDATA, 'npm/node_modules/@playwright/cli');
    const manifest = path.resolve(dir, 'package.json');
    const pkg = JSON.parse(fs.readFileSync(manifest, 'utf8'));
    if (pkg.name !== '@playwright/cli' || pkg.version !== '0.1.17')
        throw Error('Unsupported CLI. This check uses the 0.1.17 internal resolver.');

    // Resolve against the CLI's own dependency, which can differ from Python or a project.
    const fromCli = createRequire(manifest);
    const { tools, registry: { registry } } = fromCli('playwright-core/lib/coreBundle');
    const config = await tools.resolveCLIConfigForCLI(process.cwd(), 'inspect', values);
    const { browser } = config;
    if (config.extension || browser.cdpEndpoint || browser.remoteEndpoint || browser.browserName !== 'chromium')
        throw Error('Only a local Chromium launch can be inspected.');

    const { channel, headless, executablePath } = browser.launchOptions;
    const name = registry.isChromiumAlias(channel) ? 'chromium'
        : channel || (headless ? 'chromium-headless-shell' : 'chromium');
    const executable = executablePath || registry.findExecutable(name)?.executablePath();
    const profile = browser.userDataDir && path.resolve(browser.userDataDir);
    console.log('CLI=' + manifest);
    console.log('channel=' + (channel || '(none)') + ' headless=' + headless);
    console.log('executable=' + (executable || '(unresolved)'));
    console.log('profile=' + (profile || '(temporary)'));

    if (name !== 'chromium' && name !== 'chromium-headless-shell')
        throw Error('System or unsupported channel. Do not fall back to system Chrome.');
    if (!executable || !path.isAbsolute(executable) || !fs.existsSync(executable) || !fs.statSync(executable).isFile())
        throw Error('Missing executable. Check the CLI revision and the absolute path.');
    if (executablePath) {
        const chrome = registry.findExecutable('chrome')?.executablePath();
        if (chrome && path.resolve(chrome).toLowerCase() === path.resolve(executable).toLowerCase())
            throw Error('The executable override selects system Chrome.');
        console.warn('Explicit executable override. Verify its origin and compatibility manually.');
    }
    if (!profile || browser.isolated)
        throw Error('No persistent user-data directory. Specify a prepared --profile.');
    const statePath = path.join(profile, 'Local State');
    if (!fs.existsSync(statePath)) throw Error('Missing Local State in the selected profile.');
    let pm;
    try {
        pm = JSON.parse(fs.readFileSync(statePath, 'utf8').replace(/^\uFEFF/, ''))?.password_manager;
    } catch {
        throw Error('Unable to read Local State as JSON. Leave it intact.');
    }
    if (pm?.os_password_blank !== false || typeof pm.os_password_last_changed !== 'string' ||
            !/^[1-9][0-9]{16}$/.test(pm.os_password_last_changed))
        throw Error('Missing or invalid password cache in Local State.');
    await verifyFlags(fromCli('playwright-core').chromium, browser.launchOptions);
    console.log('One --disable-features switch preserves driver defaults and both Autofill exclusions.');
    console.log('Configuration checked only. No launch performed or Security events checked.');
}

main().catch(error => {
    console.error('STOP: ' + error.message);
    process.exitCode = 1;
});
