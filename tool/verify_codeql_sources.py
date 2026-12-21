"""Require CodeQL to archive every tracked Java/Kotlin file in this checkout."""

from pathlib import Path
import subprocess
import sys
from zipfile import ZipFile


def verify(archive):
    files = subprocess.check_output(
        ["git", "ls-files", "-z", "--", "*.kt", "*.java"]
    ).decode("utf-8").split("\0")
    sources = [name for name in files if name]
    if not any(
        name.startswith("android/app/src/main/") and name.endswith(".kt")
        for name in sources
    ):
        raise SystemExit("No tracked Kotlin application sources found")

    # CodeQL stores absolute paths without the leading slash (C_ on Windows).
    root = Path.cwd().as_posix().lstrip("/").replace(":", "_")
    with ZipFile(archive) as database:
        entries = database.infolist()
        for source in sources:
            expected = f"{root}/{source}"
            matches = [e for e in entries if e.filename.lstrip("/") == expected]
            if len(matches) != 1:
                raise SystemExit(f"Expected one CodeQL copy of {source}, found {len(matches)}")
            if database.read(matches[0]) != Path(source).read_bytes():
                raise SystemExit(f"CodeQL source differs from the checkout: {source}")
    print(f"Verified {len(sources)} Java/Kotlin sources in the CodeQL database")


if __name__ == "__main__":
    verify(sys.argv[1])
