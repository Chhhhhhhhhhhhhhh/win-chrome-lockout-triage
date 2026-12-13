/**
 * Safe Playwright browser launcher for Windows 11 + Chrome 153+ (Node.js ESM).
 *
 * Strategy:
 *   1. Try Playwright's bundled Chromium first (no `channel: 'chrome'`).
 *   2. If unavailable or `useSystemChrome: true`, launch system Chrome with a
 *      pre-seeded `Local State` profile so Chromium skips the LogonUser blank-password probe.
 */

import fs from 'fs';
import os from 'os';
import path from 'path';
import { chromium } from 'playwright';

const CHROMIUM_EPOCH_OFFSET_US = 11644473600000000n;
const DEFAULT_CHROME_PROFILE = path.join(os.homedir(), '.cache', 'playwright-chrome-profile');

export function chromiumNowUs() {
    return (BigInt(Date.now()) * 1000n + CHROMIUM_EPOCH_OFFSET_US).toString();
}

export function ensureSeededLocalState(profileDir = DEFAULT_CHROME_PROFILE) {
    fs.mkdirSync(profileDir, { recursive: true });
    const localStatePath = path.join(profileDir, 'Local State');

    let data = {};
    if (fs.existsSync(localStatePath)) {
        try {
            data = JSON.parse(fs.readFileSync(localStatePath, 'utf-8'));
        } catch {
            data = {};
        }
    }

    data.password_manager = data.password_manager || {};
    const pm = data.password_manager;
    if (pm.os_password_blank !== false || !pm.os_password_last_changed) {
        pm.had_biometrics_available = true;
        pm.is_biometric_avaliable = true; // Chromium's actual key spelling
        pm.os_password_blank = false;
        pm.os_password_last_changed = chromiumNowUs();
        fs.writeFileSync(localStatePath, JSON.stringify(data, null, 2), 'utf-8');
    }

    return profileDir;
}

export async function launchSafeBrowser({
    useSystemChrome = false,
    parallelSafe = false,
    headless = true,
    args = [],
    profileDir = DEFAULT_CHROME_PROFILE,
} = {}) {
    if (!useSystemChrome) {
        try {
            const browser = await chromium.launch({ headless, args });
            const page = await browser.newPage();
            return { page, close: () => browser.close() };
        } catch {
            // Fall through to persistent seeded system Chrome if bundled binary is missing
        }
    }

    let tempDir = null;
    const targetDir = parallelSafe
        ? (tempDir = fs.mkdtempSync(path.join(os.tmpdir(), 'pw-chrome-seeded-')))
        : profileDir;

    ensureSeededLocalState(targetDir);
    const context = await chromium.launchPersistentContext(targetDir, {
        channel: 'chrome',
        headless,
        args,
    });
    const page = context.pages()[0] || (await context.newPage());

    return {
        page,
        close: async () => {
            await context.close();
            if (tempDir) {
                fs.rmSync(tempDir, { recursive: true, force: true });
            }
        },
    };
}
