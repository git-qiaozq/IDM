"""在临时目录执行原位升级，替换系统注册、进程控制和 Dock 命令。"""
import os
from pathlib import Path
import plistlib
import runpy
import shutil
import subprocess
import tempfile
import unittest

SCRIPTS = Path(__file__).resolve().parents[1] / "script"
CURRENT = "io.github.git-qiaozq.idm"
PREVIOUS = "io.github.chenmozhe008.shandian"


class DevInstallerTests(unittest.TestCase):
    def setUp(self):
        home = tempfile.TemporaryDirectory(prefix="IDM install ")
        self.addCleanup(home.cleanup)
        self.root = Path(home.name)
        self.apps = self.root / "SystemApplications"
        self.apps.mkdir()
        self.target = self.apps / "IDM.app"
        self.user_target = self.root / "Applications/IDM.app"
        self.previous = self.apps / "闪电全能下载.app"
        self.backups = self.root / "Library/Application Support/IDM-Backups"
        self.source = self.root / "IDM.app"
        self.app(self.source, CURRENT, "new")
        self.bin = self.root / "bin"
        self.bin.mkdir()
        for name, body in {
            "defaults": "exit 1",
            "killall": "exit 15",
            "osascript": "exit 1",
            "pgrep": '[[ "$FAIL" == running && "$2" == Shandian ]]',
            "codesign": '[[ "$FAIL" != signature && ( "$FAIL" != copy_signature || "${!#}" != "$HOME"/Applications/* ) ]]',
            "lsregister": '[[ "$FAIL" != registration || "$1" != -f || "$2" != "$HOME/SystemApplications/IDM.app" ]]',
            "mv": '''if [[ "$FAIL" == replace && "$1" == */.idm-dev.*/IDM.app ]]; then exit 1; fi
if [[ "$FAIL" == copy_replace && "$1" == "$HOME"/Applications/.idm-dev.*/IDM.app ]]; then exit 1; fi
exec /bin/mv "$@"''',
        }.items():
            command = self.bin / name
            command.write_text("#!/bin/bash\n" + body + "\n")
            command.chmod(0o755)
        self.script = self.root / "test.sh"
        source = (SCRIPTS / "install_dev_local.sh").read_text()
        self.assertIn("apps=/Applications\n", source)
        source = source.replace("apps=/Applications\n", 'apps="$HOME/SystemApplications"\n')
        source = source.replace('lsr="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"', 'lsr="$HOME/bin/lsregister"')
        self.assertNotIn("lsr=\"/System", source)
        self.script.write_text(source)

    def app(self, path, identifier, version, dev=True):
        contents = path / "Contents"
        for file in ["MacOS/IDM", "MacOS/idm-mcp", "Resources/gopeed"]:
            item = contents / file
            item.parent.mkdir(parents=True, exist_ok=True)
            item.write_text(version)
            item.chmod(0o755)
        (contents / "Info.plist").write_bytes(plistlib.dumps({
            "CFBundleIdentifier": identifier, "CFBundleShortVersionString": version,
            "SDDevBuild": "1" if dev else "0"
        }))

    def install(self, fail="", expect_success=True):
        env = dict(os.environ, HOME=str(self.root), PATH=f"{self.bin}:/usr/bin:/bin:/usr/sbin:/sbin", FAIL=fail)
        result = subprocess.run(["/bin/bash", str(self.script), str(self.source)], env=env,
                                capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode == 0, expect_success, result.stdout + result.stderr)
        self.assertEqual(list(self.apps.glob(".idm-dev.*")), [])
        self.assertEqual(list(self.user_target.parent.glob(".idm-dev.*")), [])
        if expect_success:
            self.assertFalse(self.user_target.samefile(self.target))
            for path in ["Contents/Info.plist", "Contents/MacOS/IDM", "Contents/MacOS/idm-mcp", "Contents/Resources/gopeed"]:
                self.assertEqual((self.user_target / path).read_bytes(), (self.target / path).read_bytes())

    def test_upgrade_and_repeat_keep_distinct_backups(self):
        self.app(self.previous, PREVIOUS, "previous")
        self.install()
        self.assertFalse(self.previous.exists())
        self.assertEqual((self.target / "Contents/MacOS/IDM").read_text(), "new")
        self.assertEqual(len(list(self.backups.glob("*/闪电全能下载.app.backup"))), 1)
        self.app(self.source, CURRENT, "next")
        (self.user_target / "obsolete").touch()
        self.install()
        self.assertFalse((self.user_target / "obsolete").exists())
        self.assertEqual((self.user_target / "Contents/MacOS/IDM").read_text(), "next")
        self.assertEqual(len(list(self.backups.glob("*/IDM.app.backup"))), 1)

    def test_rollback_uses_original_name(self):
        self.app(self.previous, PREVIOUS, "previous")
        for failure in ["signature", "running", "replace", "registration"]:
            with self.subTest(failure=failure):
                self.install(failure, expect_success=False)
                self.assertFalse(self.target.exists())
                self.assertFalse(self.user_target.exists())
                self.assertEqual((self.previous / "Contents/MacOS/IDM").read_text(), "previous")

    def test_copy_or_registration_failure_restores_both_installations(self):
        self.app(self.target, CURRENT, "original")
        self.app(self.user_target, CURRENT, "personal")
        for failure in ["copy_signature", "copy_replace", "registration"]:
            with self.subTest(failure=failure):
                self.install(failure, expect_success=False)
                self.assertEqual((self.target / "Contents/MacOS/IDM").read_text(), "original")
                self.assertEqual((self.user_target / "Contents/MacOS/IDM").read_text(), "personal")

    def test_preserves_release_unrelated_app_and_symlink_in_personal_folder(self):
        self.app(self.target, CURRENT, "original")
        for identifier, dev in [(CURRENT, False), ("org.example.other", True)]:
            self.app(self.user_target, identifier, "protected", dev=dev)
            self.install(expect_success=False)
            self.assertEqual((self.user_target / "Contents/MacOS/IDM").read_text(), "protected")
            shutil.rmtree(self.user_target)
        self.user_target.symlink_to(self.source, target_is_directory=True)
        self.install(expect_success=False)
        self.assertTrue(self.user_target.is_symlink())
        self.assertEqual((self.target / "Contents/MacOS/IDM").read_text(), "original")

    def test_leave_official_release_and_unrelated_target_alone(self):
        self.app(self.previous, PREVIOUS, "official", dev=False)
        self.install()
        self.assertTrue(self.previous.exists())
        shutil.rmtree(self.target)
        self.app(self.target, "org.example.unrelated", "unrelated")
        self.install(expect_success=False)
        self.assertEqual((self.target / "Contents/MacOS/IDM").read_text(), "unrelated")

    def test_only_the_existing_tile_at_the_original_location_is_updated(self):
        migrate = runpy.run_path(str(SCRIPTS / "migrate_dock.py"))["migrate"]
        def tile(path):
            return {"tile-data": {"bundle-identifier": PREVIOUS, "book": b"old",
                                  "file-data": {"_CFURLString": path.as_uri() + "/"}}}
        tiles = [tile(self.source), tile(self.previous)]
        self.assertTrue(migrate(tiles, self.previous, self.target))
        self.assertEqual(tiles[0], tile(self.source))
        changed = tiles[1]["tile-data"]
        self.assertEqual(changed["bundle-identifier"], CURRENT)
        self.assertNotIn("book", changed)
        self.assertEqual(changed["file-data"]["_CFURLString"], self.target.as_uri() + "/")
        self.assertFalse(migrate(tiles, self.previous, self.target))
        self.assertFalse(migrate([], self.previous, self.target))


if __name__ == "__main__":
    unittest.main()
