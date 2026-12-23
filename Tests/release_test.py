"""Isolated release tests. No GitHub access or installed app needed."""
import os
import plistlib
import shutil
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
import github_release as release


class Cleanup(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name) / "dist"
        self.zip, self.sha = self.pair("0.2.0")
        self.raw = self.folder / "SheetLite.zip"
        shutil.copyfile(self.zip, self.raw)

    def pair(self, version):
        archive, digest = release.artifact_paths(self.folder, version)
        archive.parent.mkdir(parents=True)
        with zipfile.ZipFile(archive, "w") as z:
            z.writestr("SheetLite.app/Contents/Info.plist", plistlib.dumps({
                "CFBundleIdentifier": release.BUNDLE,
                "CFBundleExecutable": "SheetLite",
                "CFBundleShortVersionString": version,
            }))
            z.writestr("SheetLite.app/Contents/MacOS/SheetLite", b"fixture")
        digest.write_bytes(release.checksum(archive))
        return archive, digest

    def download(self, tag, commit, dest, names):
        for name in names:
            shutil.copyfile(self.zip.parent / name, dest / name)

    def verify(self, download=None, failure=None):
        with patch.object(release, "remote_release", download or self.download), \
             patch.object(release, "package_check", side_effect=failure):
            release.verify_and_clean(self.folder, "0.2.0", "abc")

    def test_success(self):
        old = self.pair("0.1.0")
        newer = self.pair("0.10.0")
        duplicate = self.zip.parent / "downloaded"
        duplicate.mkdir()
        app = duplicate / "SheetLite.app"
        app.mkdir()
        notes = self.zip.parent / "notes.md"
        notes.write_text("keep")
        for p in (self.zip, self.sha):
            shutil.copy(p, duplicate)
        self.verify()
        for path in (*old, self.zip, self.sha, self.raw, duplicate/self.zip.name, duplicate/self.sha.name):
            self.assertFalse(path.exists())
        for path in (*newer, notes, app):
            self.assertTrue(path.exists())

    def test_corrupt_download(self):
        def corrupt(*args):
            self.download(*args)
            (args[2] / self.sha.name).write_bytes(b"wrong")
        with self.assertRaises(ValueError):
            self.verify(corrupt)
        self.assertTrue(all(p.exists() for p in [self.zip, self.sha, self.raw]))

    def test_failed_signature(self):
        with self.assertRaises(ValueError):
            self.verify(failure=ValueError("bad signature"))
        self.assertTrue(self.zip.exists() and self.sha.exists())

    def test_changed_during_verification(self):
        def change(*args):
            self.download(*args)
            self.raw.write_bytes(b"new build")
        with self.assertRaises(ValueError):
            self.verify(change)
        self.assertTrue(self.zip.exists() and self.sha.exists())

    def test_links_and_unrelated_build(self):
        old, _ = self.pair("0.1.0")
        os.link(old, self.folder / "linked")
        self.raw.write_bytes(b"unreleased")
        (self.zip.parent / "downloaded").symlink_to(self.zip.parent)
        self.verify()
        self.assertTrue(old.exists())
        self.assertEqual(self.raw.read_bytes(), b"unreleased")

    def test_invalid_local_digest(self):
        self.sha.write_bytes(b"bad")
        with self.assertRaises(ValueError):
            self.verify()
        self.assertTrue(self.zip.exists() and self.sha.exists())


if __name__ == "__main__":
    unittest.main()
