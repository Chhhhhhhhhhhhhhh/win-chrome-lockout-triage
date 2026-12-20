"""Playwright on Windows with dedicated profiles. Validate each build and mode locally."""

from __future__ import annotations

import contextlib
import json
import os
import re
import subprocess
import tempfile
import time
from pathlib import Path
from typing import Iterator

from playwright.sync_api import Page, sync_playwright

CHROMIUM_EPOCH_OFFSET_US = 11_644_473_600_000_000
DEFAULT_CHROME_PROFILE = Path.home() / ".cache" / "playwright-chrome-profile"


def launch_flags(args: list[str], headless: bool, channel: dict[str, str]) -> dict:
    """Use the same driver that Python Playwright uses, without launching Chrome."""
    if os.name != "nt":
        return {"args": args}
    from playwright._impl._driver import compute_driver_executable

    node, cli = compute_driver_executable()
    helper = Path(__file__).with_name("chromium-features.cjs")
    result = subprocess.run(
        [node, str(helper), str(Path(cli).parent)],
        input=json.dumps({"args": args, "headless": headless, **channel}),
        capture_output=True, encoding="utf-8", timeout=20,
        creationflags=subprocess.CREATE_NO_WINDOW,
    )
    if result.returncode:
        raise ValueError(result.stderr.strip() or "Cannot inspect Playwright defaults")
    flags = json.loads(result.stdout)
    return {"args": flags["args"], "ignore_default_args": flags["ignoreDefaultArgs"]}


def chromium_now_us() -> str:
    """Return UTC microseconds since 1601 as a Chromium int64 preference."""
    return str(time.time_ns() // 1000 + CHROMIUM_EPOCH_OFFSET_US)


def ensure_seeded_local_state(profile_dir: Path) -> Path:
    """Seed a new automation directory. Leave existing browser data untouched."""
    profile_dir.mkdir(parents=True, exist_ok=True)
    local_state = profile_dir / "Local State"
    if local_state.exists():
        data = json.loads(local_state.read_text(encoding="utf-8-sig"))
        pm = data.get("password_manager") if isinstance(data, dict) else None
        if (not isinstance(pm, dict) or pm.get("os_password_blank") is not False
                or not isinstance(pm.get("os_password_last_changed"), str)
                or not re.fullmatch(r"[1-9][0-9]{16}", pm["os_password_last_changed"])):
            raise ValueError("Invalid cache. Close the browser and check the automation profile "
                             "with scripts/init-chrome-profile.ps1 -ProfileDir.")
        return profile_dir

    with local_state.open("x", encoding="utf-8") as file:
        json.dump({"password_manager": {
            "had_biometrics_available": True,
            "is_biometric_avaliable": True,  # Chromium's key spelling
            "os_password_blank": False,
            "os_password_last_changed": chromium_now_us(),
        }}, file)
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
    """Reuse this page for the entire job. Never retry with a different browser.

    Bundled Chromium keeps its per-job isolation unless given a dedicated directory.
    Serial system Chrome uses DEFAULT_CHROME_PROFILE. Parallel jobs always get their
    own prepared directory. Never share a profile between browsers or workers.
    """
    if use_system_chrome and profile_dir is None:
        profile_dir = DEFAULT_CHROME_PROFILE

    channel = {"channel": "chrome"} if use_system_chrome else {}
    flags = launch_flags(list(args or []), headless, channel)
    with contextlib.ExitStack() as stack:
        if parallel_safe or profile_dir is None:
            directory = stack.enter_context(tempfile.TemporaryDirectory(prefix="pw-chrome-seeded-"))
            profile_dir = Path(directory)
        target = ensure_seeded_local_state(profile_dir)
        playwright = stack.enter_context(sync_playwright())
        context = playwright.chromium.launch_persistent_context(
            str(target), headless=headless, **flags, **channel
        )
        stack.callback(context.close)
        yield context.pages[0] if context.pages else context.new_page()


if __name__ == "__main__":
    with safe_browser_page() as page:
        page.set_content("<h1>Bundled Chromium OK</h1>")
        print("Bundled Chromium title/text:", page.text_content("h1"))
