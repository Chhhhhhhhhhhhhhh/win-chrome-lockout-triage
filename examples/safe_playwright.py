"""Safe Playwright browser launcher for Windows 11 + Chrome 153+.

Prevents Windows Security Event 4625 (0xc000006a) / Event 4740 account lockouts by:
  1. Preferring Playwright's bundled Chromium (no channel="chrome").
  2. When system Chrome is required, reusing a pre-seeded persistent profile
     (or seeding Local State into an isolated temporary profile for parallel runs).
"""

from __future__ import annotations

import contextlib
import json
import os
import shutil
import tempfile
import time
from pathlib import Path
from typing import Iterator

from playwright.sync_api import BrowserContext, Page, sync_playwright

CHROMIUM_EPOCH_OFFSET_US = 11_644_473_600_000_000
DEFAULT_CHROME_PROFILE = Path.home() / ".cache" / "playwright-chrome-profile"


def chromium_now_us() -> str:
    """Return current UTC time in Chromium base::Time microseconds since 1601-01-01."""
    return str(int(time.time() * 1_000_000) + CHROMIUM_EPOCH_OFFSET_US)


def ensure_seeded_local_state(profile_dir: Path) -> Path:
    """Ensure Local State contains cached password_manager flags to skip LogonUser probe."""
    profile_dir.mkdir(parents=True, exist_ok=True)
    local_state = profile_dir / "Local State"
    data = {}
    if local_state.exists():
        try:
            data = json.loads(local_state.read_text(encoding="utf-8"))
        except Exception:
            data = {}

    pm = data.setdefault("password_manager", {})
    if pm.get("os_password_blank") is not False or not pm.get("os_password_last_changed"):
        pm["had_biometrics_available"] = True
        pm["is_biometric_avaliable"] = True  # Chromium's actual key spelling
        pm["os_password_blank"] = False
        pm["os_password_last_changed"] = chromium_now_us()
        local_state.write_text(json.dumps(data, indent=2), encoding="utf-8")
    return profile_dir


@contextlib.contextmanager
def safe_browser_page(
    *,
    use_system_chrome: bool = False,
    parallel_safe: bool = False,
    headless: bool = True,
    args: list[str] | None = None,
    profile_dir: Path | None = None,
) -> Iterator[Page]:
    """Yield a Playwright Page without triggering Windows Chrome blank-password Event 4625.

    - Default (`use_system_chrome=False`): uses Playwright's bundled Chromium (safe, parallel).
    - `use_system_chrome=True, parallel_safe=False`: reuses `%USERPROFILE%\\.cache\\playwright-chrome-profile`.
    - `use_system_chrome=True, parallel_safe=True`: creates an isolated temp profile pre-seeded
      with `Local State`, and cleans it up on exit.
    """
    launch_args = list(args or [])
    temp_dir: Path | None = None

    with sync_playwright() as p:
        if not use_system_chrome:
            browser = p.chromium.launch(headless=headless, args=launch_args)
            try:
                page = browser.new_page()
                yield page
            finally:
                browser.close()
            return

        if parallel_safe:
            temp_dir = Path(tempfile.mkdtemp(prefix="pw-chrome-seeded-"))
            target_profile = ensure_seeded_local_state(temp_dir)
        else:
            target_profile = ensure_seeded_local_state(profile_dir or DEFAULT_CHROME_PROFILE)

        ctx: BrowserContext = p.chromium.launch_persistent_context(
            str(target_profile),
            channel="chrome",
            headless=headless,
            args=launch_args,
        )
        try:
            page = ctx.pages[0] if ctx.pages else ctx.new_page()
            yield page
        finally:
            ctx.close()
            if temp_dir and temp_dir.exists():
                shutil.rmtree(temp_dir, ignore_errors=True)


if __name__ == "__main__":
    # Quick smoke test: run via `scripts/verify-no-4625.ps1 -Command "python examples/safe_playwright.py"`
    with safe_browser_page(use_system_chrome=False) as page:
        page.set_content("<h1>Bundled Chromium OK</h1>")
        print("Bundled Chromium title/text:", page.text_content("h1"))
