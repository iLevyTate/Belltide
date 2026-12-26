"""Check Android SDK compatibility without installing Flutter or an emulator."""

from pathlib import Path
import re
import unittest


GRADLE = Path(__file__).resolve().parents[1] / "android" / "app" / "build.gradle.kts"


class AndroidSdkTest(unittest.TestCase):
    def test_androidx_compile_floor_preserves_device_support(self):
        build = GRADLE.read_text(encoding="utf-8")
        # AndroidX Core 1.20 requires API 37 even when Flutter defaults to 36.
        floor = re.search(
            r"^\s*compileSdk\s*=\s*maxOf\(\s*(\d+)\s*,\s*flutter\.compileSdkVersion\s*\)",
            build,
            re.MULTILINE,
        )
        self.assertIsNotNone(floor, "Keep an explicit API floor alongside Flutter's SDK")
        self.assertGreaterEqual(int(floor.group(1)), 37)
        self.assertRegex(build, r"(?m)^\s*minSdk\s*=\s*26\s*$")
        self.assertRegex(build, r"(?m)^\s*targetSdk\s*=\s*flutter\.targetSdkVersion\s*$")


if __name__ == "__main__":
    unittest.main()
