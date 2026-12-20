// Windows workaround for https://issues.chromium.org/issues/541310282
// Inspect the installed Playwright driver without launching a browser.
const fs = require('node:fs');
const path = require('node:path');

const workaround = ['AutofillAiWalletPrivatePasses', 'AutofillAmbientAutofill'];
const prefix = '--disable-features=';

function features(switchValue) {
    return switchValue.slice(switchValue.indexOf('=') + 1).split(',').map(s => s.trim()).filter(Boolean);
}

function checkConflicts(args) {
    for (const arg of args) {
        if (/^--(?:enable|disable)-features$/i.test(arg))
            throw Error('Use --enable-features=... or --disable-features=... with a single value.');
        if (!/^--enable-features=/i.test(arg)) continue;
        for (const feature of features(arg)) {
            const name = feature.replace(/^\*/, '').split(/[<:]/)[0];
            if (workaround.includes(name))
                throw Error('Cannot enable ' + name + ' while using the Windows Autofill workaround.');
        }
    }
}

// No public defaultArgs API exists in Playwright 1.62. Stop if its internal API changes.
async function driverSwitch(chromium, options) {
    const impl = chromium._connection?.toImpl?.(chromium);
    if (typeof impl?.defaultArgs !== 'function')
        throw Error('Cannot inspect Playwright defaults. Review the installed driver before launching.');
    const { headless = true, channel } = options;
    const defaults = await impl.defaultArgs({ headless, channel }, true, 'unused-profile-path');
    checkConflicts(defaults);
    const switches = defaults.filter(arg => arg.startsWith(prefix));
    if (switches.length !== 1)
        throw Error('Unexpected Playwright defaults. Inspect --disable-features before launching.');
    return switches[0];
}

async function launchFlags(chromium, options = {}) {
    const args = options.args ?? [];
    checkConflicts(args);
    const original = await driverSwitch(chromium, options);
    const disabled = new Set(features(original));
    const other = [];
    for (const arg of args) {
        if (/^--disable-features=/i.test(arg)) {
            for (const feature of features(arg)) disabled.add(feature);
        } else {
            other.push(arg);
        }
    }
    for (const feature of workaround) disabled.add(feature);
    return { ignoreDefaultArgs: [original], args: [...other, prefix + [...disabled].join(',')] };
}

async function verifyFlags(chromium, options) {
    const { args = [], ignoreDefaultArgs = [] } = options;
    if (!Array.isArray(ignoreDefaultArgs))
        throw Error('Do not discard all Playwright defaults.');
    const original = await driverSwitch(chromium, options);
    const effective = [original, ...args].filter(arg => !ignoreDefaultArgs.includes(arg));
    checkConflicts(effective);
    const switches = effective.filter(arg => /^--disable-features=/i.test(arg));
    if (switches.length !== 1)
        throw Error('Expected one --disable-features switch. Check the preset against the installed version.');
    const actual = new Set(features(switches[0]));
    const missing = [...features(original), ...workaround].filter(name => !actual.has(name));
    if (missing.length)
        throw Error('Missing disabled features: ' + missing.join(', '));
}

module.exports = { launchFlags, verifyFlags };

// The Python example invokes this with Playwright's own Node and driver package.
// Receive user arguments on stdin, keeping them off the helper's command line.
if (require.main === module) {
    const { chromium } = require(path.resolve(process.argv[2]));
    launchFlags(chromium, JSON.parse(fs.readFileSync(0, 'utf8'))).then(options => {
        process.stdout.write(JSON.stringify(options));
    }).catch(error => {
        console.error(error.message);
        process.exitCode = 1;
    });
}
