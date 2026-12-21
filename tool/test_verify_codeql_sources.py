"""Regression checks for the CodeQL source archive guard."""

from io import BytesIO
from pathlib import Path
import unittest
from unittest.mock import patch
from zipfile import ZipFile

from verify_codeql_sources import verify


APP = "android/app/src/main/kotlin/App.kt"
JAVA = "android/app/src/main/java/Entry.java"
TEST = "android/app/src/test/kotlin/AppTest.kt"
TRACKED = (APP, JAVA, TEST)


class SourceCoverageTest(unittest.TestCase):
    def check_archive(self, files, tracked=TRACKED, *, altered=None, duplicate=None):
        root = Path.cwd().as_posix().lstrip("/").replace(":", "_")
        contents = BytesIO()
        with ZipFile(contents, "w") as archive:
            # A matching file in an external dependency must never count.
            archive.writestr("external/" + APP, b"source")
            for name in files:
                data = b"changed" if name == altered else b"source"
                archive.writestr(f"{root}/{name}", data)
            if duplicate:
                archive.writestr(f"/{root}/{duplicate}", b"source")

        listing = b"".join(name.encode() + b"\0" for name in tracked)
        with patch("subprocess.check_output", return_value=listing), patch.object(
            Path, "read_bytes", return_value=b"source"
        ):
            verify(contents)

    def test_complete_archive(self):
        self.check_archive(TRACKED)

    def test_missing_source(self):
        for missing in TRACKED:
            with self.subTest(missing=missing), self.assertRaisesRegex(SystemExit, "found 0"):
                self.check_archive([name for name in TRACKED if name != missing])

    def test_changed_source(self):
        with self.assertRaisesRegex(SystemExit, "differs"):
            self.check_archive(TRACKED, altered=APP)

    def test_duplicate_source(self):
        with self.assertRaisesRegex(SystemExit, "found 2"):
            self.check_archive(TRACKED, duplicate=JAVA)

    def test_requires_kotlin_application_sources(self):
        for tracked in ((), (TEST,), (JAVA, TEST)):
            with self.subTest(tracked=tracked), self.assertRaisesRegex(SystemExit, "No tracked"):
                self.check_archive(tracked, tracked)


if __name__ == "__main__":
    unittest.main()
