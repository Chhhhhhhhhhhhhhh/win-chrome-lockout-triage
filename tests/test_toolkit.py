"""Offline checks. No test launches a browser or writes to a real profile."""

import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from examples import safe_playwright as launcher

ROOT = Path(__file__).resolve().parents[1]
SHELL = os.environ.get("TEST_POWERSHELL", "powershell.exe")


class ProfileTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.directory = Path(directory.name) / "test profile"
        self.directory.mkdir()
        self.state = self.directory / "Local State"

    def test_default_seeds_before_launch_without_switching_channels(self):
        with patch.object(launcher, "sync_playwright") as factory:
            chromium = factory.return_value.__enter__.return_value.chromium
            with launcher.safe_browser_page(profile_dir=self.directory):
                self.assertTrue(self.state.is_file())
                pm = json.loads(self.state.read_text())["password_manager"]
                self.assertIs(pm["os_password_blank"], False)
                self.assertRegex(pm["os_password_last_changed"], r"^[1-9]\d{16}$")
                args, options = chromium.launch_persistent_context.call_args
                self.assertEqual(Path(args[0]), self.directory)
                self.assertNotIn("channel", options)
            chromium.launch.assert_not_called()
            chromium.launch_persistent_context.return_value.close.assert_called_once()

    @unittest.skipUnless(os.name == "nt", "Windows Autofill mitigation")
    def test_python_launcher_preserves_driver_and_custom_switches(self):
        with patch.object(launcher, "sync_playwright") as factory:
            launch = factory.return_value.__enter__.return_value.chromium.launch_persistent_context
            with launcher.safe_browser_page(
                profile_dir=self.directory, use_system_chrome=True,
                args=["--lang=zh-CN", "--disable-features=Extra,AutofillAmbientAutofill"],
            ):
                options = launch.call_args.kwargs
                self.assertEqual(options["channel"], "chrome")
                self.assertIn("--lang=zh-CN", options["args"])
                switches = [s for s in options["args"] if s.startswith("--disable-features=")]
                self.assertEqual(len(switches), 1)
                flags = switches[0].split("=", 1)[1].split(",")
                for name in ("Extra", "AutofillAiWalletPrivatePasses", "AutofillAmbientAutofill"):
                    self.assertEqual(flags.count(name), 1)
                original, = options["ignore_default_args"]
                self.assertTrue(original.startswith("--disable-features="))
                self.assertTrue(set(original.split("=", 1)[1].split(",")).issubset(flags))

    @unittest.skipUnless(os.name == "nt", "Windows Autofill mitigation")
    def test_conflicting_feature_request_stops_before_launch(self):
        with patch.object(launcher, "sync_playwright") as factory:
            with self.assertRaisesRegex(ValueError, "Autofill"):
                with launcher.safe_browser_page(
                    profile_dir=self.directory,
                    args=["--enable-features=Other,AutofillAiWalletPrivatePasses<Trial"],
                ):
                    self.fail("unexpected browser launch")
            factory.assert_not_called()

    def test_bad_state_is_never_overwritten(self):
        self.state.write_bytes(b"{broken")
        with self.assertRaises(ValueError):
            launcher.ensure_seeded_local_state(self.directory)
        self.assertEqual(self.state.read_bytes(), b"{broken")

    def test_parallel_profile_is_removed_on_launch_error(self):
        with patch.object(launcher, "sync_playwright") as factory, \
                patch.object(tempfile, "tempdir", str(self.directory)):
            chromium = factory.return_value.__enter__.return_value.chromium
            launch = chromium.launch_persistent_context
            launch.side_effect = RuntimeError("unavailable")
            with self.assertRaisesRegex(RuntimeError, "unavailable"):
                with launcher.safe_browser_page(use_system_chrome=True, parallel_safe=True):
                    self.fail("unexpected page")
            self.assertEqual(launch.call_args.kwargs["channel"], "chrome")
            self.assertFalse(Path(launch.call_args.args[0]).exists())

    def run_script(self, script, *args):
        return subprocess.run(
            [SHELL, "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
             "-File", str(ROOT / "scripts" / script), *args],
            cwd=self.directory, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            timeout=30,
        )

    def seed(self, *args):
        return self.run_script("init-chrome-profile.ps1", "-ProfileDir", self.directory, *args)

    def test_force_updates_only_cache_keys(self):
        document = {"os_crypt": {"encrypted_key": "sentinel"},
                    "metadata": {"name": "测试", "large": 13441632698039461,
                                 "date": "2026-12-20T18:55:58.123Z", "nested": [[], {}, None]},
                    "password_manager": {"unrelated": [1, True], "os_password_last_changed": "1"}}
        self.state.write_text(json.dumps(document))
        result = self.seed("-Force")
        self.assertEqual(result.returncode, 0, result.stdout)
        after = json.loads(self.state.read_bytes())
        self.assertEqual(after.get("os_crypt"), document["os_crypt"])
        self.assertEqual(after["metadata"], document["metadata"])
        self.assertEqual(after["password_manager"]["unrelated"], [1, True])
        self.assertRegex(after["password_manager"]["os_password_last_changed"], r"^[1-9]\d{16}$")

    def test_new_profile_uses_string_timestamp_and_boolean_flags(self):
        result = self.seed()
        self.assertEqual(result.returncode, 0, result.stdout)
        pm = json.loads(self.state.read_bytes())["password_manager"]
        self.assertIs(pm["os_password_blank"], False)
        self.assertIs(pm["had_biometrics_available"], True)
        self.assertIs(pm["is_biometric_avaliable"], True)
        self.assertRegex(pm["os_password_last_changed"], r"^[1-9]\d{16}$")

    def test_force_refuses_damaged_file(self):
        for original in (b"{broken", b"[]", b'{"password_manager":123}'):
            with self.subTest(original=original):
                self.state.write_bytes(original)
                self.assertNotEqual(self.seed("-Force").returncode, 0)
                self.assertEqual(self.state.read_bytes(), original)

    def test_valid_cache_is_not_rewritten_due_to_age(self):
        original = (b'{"password_manager":{"os_password_blank":false,'
                    b'"os_password_last_changed":"13441632698039462",'
                    b'"is_biometric_avaliable":true,"had_biometrics_available":true}}')
        self.state.write_bytes(original)
        result = self.seed()
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertEqual(self.state.read_bytes(), original)

    @unittest.skipUnless(os.name == "nt", "Windows inventory")
    def test_diagnostics_show_installed_builds_and_cache_type(self):
        binary = self.directory / "chromium-1234" / "chrome-win64" / "chrome.exe"
        binary.parent.mkdir(parents=True)
        binary.touch()
        self.state.write_bytes(b'{"password_manager":{"os_password_blank":false,'
                               b'"os_password_last_changed":13441632698039462}}')
        with patch.dict(os.environ, {"PLAYWRIGHT_BROWSERS_PATH": str(self.directory)}):
            result = self.run_script("diagnose-lockout.ps1", "-Hours", "1",
                                     "-ProfileDir", self.directory)
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn(b"chromium-1234", result.stdout)
        self.assertIn(b"CacheFormatValid=False", result.stdout)
        self.assertNotIn(b"13441632698039462", result.stdout)

    @unittest.skipUnless(os.name == "nt", "read-only local SAM sampling requires Windows")
    def test_verifier_does_not_pass_failed_commands(self):
        result = self.run_script("verify-no-4625.ps1", "-WaitSeconds", "0",
                                 "-Command", "cmd.exe /c exit 7")
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn(b"Delta=0", result.stdout)
        self.assertIn(b"exit 7", result.stdout)
        self.assertNotIn(b"PASS", result.stdout)

    @unittest.skipUnless(os.name == "nt", "read-only local SAM sampling requires Windows")
    def test_verifier_samples_after_command_exits(self):
        result = self.run_script("verify-no-4625.ps1", "-WaitSeconds", "0",
                                 "-Command", "exit 0")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn(b"Delta=0", result.stdout)

    @unittest.skipUnless(os.name == "nt", "read-only local SAM sampling requires Windows")
    def test_verifier_reports_sample_without_certifying_events(self):
        result = self.run_script("verify-no-4625.ps1", "-WaitSeconds", "0",
                                 "-Command", "Write-Output 'test-command'")
        self.assertIn(b"test-command", result.stdout)
        self.assertIn(b"Delta=0", result.stdout)
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertNotIn(b"Zero failed logon", result.stdout)
