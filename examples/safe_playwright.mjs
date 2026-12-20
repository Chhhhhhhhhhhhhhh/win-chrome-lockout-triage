/**
 * Playwright on Windows with dedicated profiles. Validate each build and mode locally.
 * Keep the returned page for the whole job and call close() in a finally block.
 */

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { chromium } from 'playwright';
import features from './chromium-features.cjs';

const CHROMIUM_EPOCH_OFFSET_US = 11644473600000000n;
const DEFAULT_CHROME_PROFILE = path.join(os.homedir(), '.cache', 'playwright-chrome-profile');

export function chromiumNowUs() {
    return (BigInt(Date.now()) * 1000n + CHROMIUM_EPOCH_OFFSET_US).toString();
}

export function ensureSeededLocalState(profileDir = DEFAULT_CHROME_PROFILE) {
    fs.mkdirSync(profileDir, { recursive: true });
    const localStatePath = path.join(profileDir, 'Local State');
    if (fs.existsSync(localStatePath)) {
        const data = JSON.parse(fs.readFileSync(localStatePath, 'utf8').replace(/^\uFEFF/, ''));
        const pm = data?.password_manager;
        if (pm?.os_password_blank !== false || typeof pm.os_password_last_changed !== 'string' ||
                !/^[1-9][0-9]{16}$/.test(pm.os_password_last_changed)) {
            throw Error('Invalid cache. Close the browser and check the automation profile with scripts/init-chrome-profile.ps1 -ProfileDir.');
        }
        return profileDir;
    }

    const password_manager = {
        had_biometrics_available: true,
        is_biometric_avaliable: true, // Chromium's key spelling
        os_password_blank: false,
        os_password_last_changed: chromiumNowUs(),
    };
    fs.writeFileSync(localStatePath, JSON.stringify({ password_manager }), { flag: 'wx' });
    return profileDir;
}

export async function launchSafeBrowser({
    useSystemChrome = false,
    parallelSafe = false,
    headless = true,
    args = [],
    profileDir = useSystemChrome ? DEFAULT_CHROME_PROFILE : undefined,
} = {}) {
    const channel = useSystemChrome ? { channel: 'chrome' } : {};
    const flags = process.platform === 'win32'
        ? await features.launchFlags(chromium, { headless, args, ...channel })
        : { args };
    // Keep bundled jobs isolated by default. Never downgrade a system Chrome profile.
    const temporary = parallelSafe || !profileDir;
    const targetDir = temporary
        ? fs.mkdtempSync(path.join(os.tmpdir(), 'pw-chrome-seeded-'))
        : profileDir;

    let context;
    async function close() {
        try {
            await context?.close();
        } finally {
            if (temporary)
                fs.rmSync(targetDir, { recursive: true, force: true, maxRetries: 3 });
        }
    }

    try {
        ensureSeededLocalState(targetDir);
        context = await chromium.launchPersistentContext(targetDir, {
            ...channel,
            headless,
            ...flags,
        });
        const page = context.pages()[0] ?? await context.newPage();
        return { page, close };
    } catch (error) {
        await close();
        throw error;
    }
}
