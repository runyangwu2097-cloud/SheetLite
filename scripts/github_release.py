"""Publish a public SheetLite build and prune local archives only after verification."""
import argparse
import fcntl
import hashlib
import json
import os
import stat
import plistlib
import re
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

BUNDLE = "cloud.runyangwu2097.SheetLite"


def run(*args, **kwargs):
    return subprocess.run(args, check=True, **kwargs)


def output(*args):
    return run(*args, stdout=subprocess.PIPE, text=True).stdout.strip()


REPO = "runyangwu2097-cloud/SheetLite"
VERSION = r"[0-9]+\.[0-9]+\.[0-9]+"


def version_numbers(version):
    if not re.fullmatch(VERSION, version):
        raise ValueError("Expected a numeric release version")
    return tuple(map(int, version.split(".")))


def checksum(archive):
    digest = hashlib.sha256(archive.read_bytes()).hexdigest()
    return f"{digest}  {archive.name}\n".encode()


def regular(path):
    return not path.is_symlink() and path.is_file() and path.stat().st_nlink == 1


def archive_version(path):
    with zipfile.ZipFile(path) as archive:
        prefix = "SheetLite.app/Contents/"
        entry = archive.getinfo(prefix + "Info.plist")
        if entry.file_size > 65536 or any(not n.startswith("SheetLite.app/") for n in archive.namelist()):
            raise ValueError("Unexpected archive structure")
        for item in archive.infolist():
            if ".." in Path(item.filename).parts or stat.S_ISLNK(item.external_attr >> 16):
                raise ValueError("Unsafe archive member")
        info = plistlib.loads(archive.read(entry))
        if info["CFBundleIdentifier"] != BUNDLE or info["CFBundleExecutable"] != "SheetLite":
            raise ValueError("Unexpected app")
        archive.getinfo(prefix + "MacOS/SheetLite")
        return info["CFBundleShortVersionString"]


def artifact_paths(folder, version):
    archive = folder / ("v" + version) / f"SheetLite-{version}-macOS-arm64.zip"
    return archive, archive.with_name(archive.name + ".sha256")


def candidates(folder, version):
    """Only published-layout pairs and a byte-identical local build copy."""
    if folder.is_symlink():
        raise ValueError("Refusing a linked dist folder")
    files = []
    current, _ = artifact_paths(folder, version)
    for sub in folder.iterdir():
        if not re.fullmatch("v" + VERSION, sub.name) or sub.is_symlink() or not sub.is_dir():
            continue
        actual = sub.name[1:]
        if version_numbers(actual) > version_numbers(version):
            continue
        for parent in (sub, sub / "downloaded"):
            if parent.is_symlink() or not parent.is_dir():
                continue
            path = parent / artifact_paths(folder, actual)[0].name
            sidecar = path.with_name(path.name + ".sha256")
            if not regular(path) or not regular(sidecar):
                continue
            try:
                if archive_version(path) != actual or sidecar.read_bytes() != checksum(path):
                    continue
                if actual == version and path != current and path.read_bytes() != current.read_bytes():
                    continue
                files.extend([sidecar, path])
            except (ValueError, KeyError, OSError, TypeError, zipfile.BadZipFile, plistlib.InvalidFileException):
                print("Skipping unrecognized file:", path)
    copy = folder / "SheetLite.zip"
    if current in files and regular(copy) and copy.read_bytes() == current.read_bytes():
        files.append(copy)
    return files


def package_check(path, version):
    if archive_version(path) != version:
        raise ValueError("Unexpected package version")
    with tempfile.TemporaryDirectory() as tmp:
        run("ditto", "-x", "-k", path, tmp)
        app = Path(tmp) / "SheetLite.app"
        run("codesign", "--verify", "--deep", "--strict", app)
        if output("lipo", "-archs", app / "Contents/MacOS/SheetLite") != "arm64":
            raise ValueError("Expected Apple Silicon build")


def remote_release(tag, commit, folder, names):
    metadata = json.loads(output("gh", "api", f"repos/{REPO}/releases/tags/{tag}"))
    if metadata["draft"] or metadata["prerelease"] or metadata["tag_name"] != tag:
        raise ValueError("Expected a published stable release")
    ref = output("gh", "api", f"repos/{REPO}/commits/{tag}", "--jq", ".sha")
    if ref != commit:
        raise ValueError("Release tag points to a different commit")
    run("gh", "release", "download", tag, "--repo", REPO, "--dir", folder,
        "--pattern", names[0], "--pattern", names[1])


def fingerprint(path):
    stat = path.lstat()
    return stat.st_dev, stat.st_ino, stat.st_size, stat.st_mtime_ns, stat.st_ctime_ns


def verify_and_clean(folder, version, commit):
    archive, sidecar = artifact_paths(folder, version)
    files = candidates(folder, version)
    if archive not in files or sidecar not in files:
        raise ValueError("Missing or invalid local archive and checksum")
    snapshot = {p: fingerprint(p) for p in files}
    with tempfile.TemporaryDirectory() as tmp:
        remote = Path(tmp)
        remote_release("v" + version, commit, remote, [archive.name, sidecar.name])
        downloaded = remote / archive.name
        if (downloaded.read_bytes() != archive.read_bytes()
                or (remote / sidecar.name).read_bytes() != sidecar.read_bytes()
                or checksum(downloaded) != sidecar.read_bytes()):
            raise ValueError("Download or SHA-256 mismatch. Local archives retained.")
        package_check(downloaded, version)
    if set(candidates(folder, version)) != set(files) or any(not regular(p) or fingerprint(p) != old for p, old in snapshot.items()):
        raise ValueError("Local artifacts changed during verification. Cleanup canceled.")
    print("Verified GitHub release v" + version, checksum(archive).decode().strip())
    for path in files:
        path.unlink()
        print("Removed", path)


def release(notes):
    folder = Path("dist")
    if folder.is_symlink():
        raise ValueError("Refusing a linked dist folder")
    version = plistlib.loads(Path("Info.plist").read_bytes())["CFBundleShortVersionString"]
    version_numbers(version)
    commit = output("git", "rev-parse", "HEAD")
    if output("git", "status", "--porcelain"):
        raise ValueError("Commit pending changes first")
    if notes:
        if not notes.is_file() or not notes.read_text().strip():
            raise ValueError("Provide a nonempty release notes file")
        if output("gh", "api", f"repos/{REPO}/commits/main", "--jq", ".sha") != commit:
            raise ValueError("Push the release commit to main first")
        archive, sidecar = artifact_paths(folder, version)
        if archive.parent.is_symlink():
            raise ValueError("Refusing linked version folder")
        archive.parent.mkdir(parents=True, exist_ok=True)
        if any(p.is_symlink() or p.exists() for p in (archive, sidecar)):
            raise ValueError("Existing package retained. Use --verify-only for published releases.")
        run("scripts/build", env={**os.environ, "SHEETLITE_SIGN_ID": "-",
                                  "SHEETLITE_BUILD_OUTPUT": str(archive)})
        package_check(archive, version)
        with sidecar.open("xb") as stream:
            stream.write(checksum(archive))
        if output("git", "rev-parse", "HEAD") != commit or output("git", "status", "--porcelain"):
            raise ValueError("Source changed during build")
        run("gh", "release", "create", "v" + version, archive, sidecar, "--repo", REPO,
            "--target", commit, "--title", "SheetLite " + version, "--notes-file", notes, "--latest")
    else:
        # The workflow can be added after publication or retried from a later commit.
        run("git", "fetch", "origin", f"refs/tags/v{version}:refs/tags/v{version}")
        commit = output("git", "rev-parse", f"refs/tags/v{version}^{{commit}}")
        run("git", "merge-base", "--is-ancestor", commit, "HEAD")
    verify_and_clean(folder, version, commit)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--notes", type=Path, help="Publish with the given Markdown release notes")
    mode.add_argument("--verify-only", action="store_true", help="Retry verification and cleanup without uploading")
    args = parser.parse_args()
    Path(".build").mkdir(exist_ok=True)
    try:
        with open(".build/release.lock", "a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            release(args.notes)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
