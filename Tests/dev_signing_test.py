"""不接触真实签名身份或钥匙串，验证正式版不能初始化、补建或更换组件。"""
from pathlib import Path
import plistlib
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "script"))
import dev_signing


class LocalReleaseSigningTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="idm-release-signing-")
        self.addCleanup(temp.cleanup)
        root = Path(temp.name)
        self.app = root / "IDM.app"
        (self.app / "Contents/MacOS").mkdir(parents=True)
        self.info = self.app / "Contents/Info.plist"
        self.info.write_bytes(plistlib.dumps({"SDDevBuild": "0", "CFBundleShortVersionString": "1.1.0"}))
        self.pin = root / "signing"
        self.chain = root / "fixture.keychain-db"

    def test_missing_files_never_create_an_identity_or_build_a_helper(self):
        entries = ("identity", "digest", dev_signing.NAME)
        with mock.patch.object(dev_signing, "create_identity") as create, mock.patch.object(dev_signing, "run") as run:
            with self.assertRaises(SystemExit):
                dev_signing.prepare(self.app, self.pin, self.chain)
            self.assertFalse(self.pin.exists())
            self.pin.mkdir(mode=0o700)
            for missing in entries:
                with self.subTest(missing=missing):
                    for name in entries:
                        (self.pin / name).write_text("fixture")
                    (self.pin / missing).unlink()
                    with self.assertRaises(SystemExit):
                        dev_signing.prepare(self.app, self.pin, self.chain)
                    self.assertFalse((self.pin / missing).exists())
            create.assert_not_called()
            run.assert_not_called()

    def test_unknown_build_cannot_initialize_a_signing_identity(self):
        self.info.write_bytes(plistlib.dumps({"CFBundleShortVersionString": "1.1.0"}))
        with mock.patch.object(dev_signing, "create_identity") as create:
            with self.assertRaises(SystemExit):
                dev_signing.prepare(self.app, self.pin, self.chain)
            self.assertFalse(self.pin.exists())
            create.assert_not_called()

    def test_changed_helper_stops_before_modifying_release(self):
        self.pin.mkdir(mode=0o700)
        (self.pin / "identity").write_text("A" * 40)
        (self.pin / "digest").write_text("0" * 64 + " " + "1" * 64)
        (self.pin / dev_signing.NAME).write_bytes(b"changed")
        before = self.info.read_bytes()
        with mock.patch.object(dev_signing, "run", return_value="A" * 40) as run:
            with self.assertRaises(SystemExit):
                dev_signing.prepare(self.app, self.pin, self.chain)
            self.assertEqual(run.call_count, 1)
        self.assertEqual(self.info.read_bytes(), before)
        self.assertFalse((self.app / "Contents/MacOS" / dev_signing.NAME).exists())


if __name__ == "__main__":
    unittest.main()
