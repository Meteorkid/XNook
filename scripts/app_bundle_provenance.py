#!/usr/bin/env python3
"""Record the Git source and fingerprint an XNook macOS app bundle."""

import hashlib
import json
import os
import plistlib
from pathlib import Path
import stat
import subprocess
import sys
import tempfile


BUNDLE_ID = "com.meteorkid.xnook"
FINGERPRINT_ALGORITHM = "xnook-app-sha256-v1"
COMMIT_KEY = "XNookBuildCommit"
DIRTY_KEY = "XNookBuildDirty"

# 这些选项可能绕过当前项目、当前构建目录或 release 产品的重新构建。
UNVERIFIABLE_OPTIONS = {
    "--package-path", "-C", "--scratch-path", "--build-path", "--configuration",
    "-c", "--target", "--product", "--test-product", "--skip-build",
    "--show-bin-path", "--print-manifest-job-graph",
}


def git(repo, *args):
    return subprocess.run(
        ["git", "-C", str(repo), *args], text=True, capture_output=True, check=True
    ).stdout.strip()


def capture_source(repo, swift_options=()):
    repo = repo.resolve()
    try:
        if Path(git(repo, "rev-parse", "--show-toplevel")).resolve() != repo:
            # 源码归档可能刚好解压在另一个 Git 仓库内。
            return {"commit": None, "dirty": True}
        commit = git(repo, "rev-parse", "--verify", "HEAD^{commit}")
        dirty = bool(git(repo, "status", "--porcelain", "--untracked-files=normal"))
    except (OSError, subprocess.CalledProcessError):
        return {"commit": None, "dirty": True}
    other_inputs = any(
        option.split("=", 1)[0] in UNVERIFIABLE_OPTIONS
        or (option.startswith(("-C", "-c")) and not option.startswith("--"))
        for option in swift_options
    )
    return {"commit": commit, "dirty": dirty or other_inputs}


def stamp_bundle(repo, info_path, before):
    after = capture_source(repo)
    commit = before["commit"] if before["commit"] == after["commit"] else None
    dirty = before["dirty"] or after["dirty"] or commit is None
    with info_path.open("rb") as stream:
        info = plistlib.load(stream)
    info[COMMIT_KEY] = commit or ""
    info[DIRTY_KEY] = dirty
    with info_path.open("wb") as stream:
        plistlib.dump(info, stream)


def file_sha256(path):
    sha = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            sha.update(block)
    return sha.hexdigest()


def bundle_sha256(bundle):
    """SHA-256 of sorted relative paths, POSIX modes, files and link targets."""
    if bundle.is_symlink() or not bundle.is_dir():
        raise ValueError("App bundle must be a real directory")
    root = bundle.resolve()
    sha = hashlib.sha256((FINGERPRINT_ALGORITHM + "\n").encode("ascii"))

    def walk(directory):
        for path in sorted(directory.iterdir(), key=lambda child: child.name):
            mode = path.lstat().st_mode
            name = path.relative_to(root).as_posix()
            if stat.S_ISLNK(mode):
                target = os.readlink(path)
                if os.path.isabs(target) or not path.resolve().is_relative_to(root):
                    raise ValueError(f"Link points outside the App bundle: {name}")
                entry = ["link", name, target]
            elif stat.S_ISDIR(mode):
                entry = ["directory", name, stat.S_IMODE(mode)]
            elif stat.S_ISREG(mode):
                entry = ["file", name, stat.S_IMODE(mode), file_sha256(path)]
            else:
                raise ValueError(f"Unsupported App bundle entry: {name}")
            sha.update((json.dumps(entry, ensure_ascii=True) + "\n").encode("ascii"))
            if stat.S_ISDIR(mode):
                walk(path)

    walk(root)
    return sha.hexdigest()


def read_info(bundle):
    with (bundle / "Contents" / "Info.plist").open("rb") as stream:
        info = plistlib.load(stream)
    if not isinstance(info, dict):
        raise ValueError("App Info.plist must be a dictionary")
    return info


def write_manifest(bundle):
    sha256 = bundle_sha256(bundle)
    info = read_info(bundle)
    data = {
        "algorithm": FINGERPRINT_ALGORITHM,
        "bundleIdentifier": info["CFBundleIdentifier"],
        "sourceCommit": info.get(COMMIT_KEY) or None,
        "sourceDirty": info.get(DIRTY_KEY, True),
        "bundleSHA256": sha256,
    }
    manifest = bundle.with_name(bundle.name + ".provenance.json")
    with tempfile.NamedTemporaryFile(mode="w", dir=manifest.parent, delete=False) as stream:
        pending = Path(stream.name)
        try:
            json.dump(data, stream, indent=2)
            stream.write("\n")
            stream.close()
            pending.replace(manifest)
        finally:
            pending.unlink(missing_ok=True)
    print(f"App provenance: {manifest}")
    print(f"App SHA-256: {sha256}")


if __name__ == "__main__":
    action, *args = sys.argv[1:]
    if action == "capture":
        repo, *options = args
        print(json.dumps(capture_source(Path(repo), options), separators=(",", ":")))
    elif action == "stamp":
        repo, plist, before = args
        stamp_bundle(Path(repo), Path(plist), json.loads(before))
    elif action == "manifest":
        (app,) = args
        write_manifest(Path(app))
    else:
        raise SystemExit("Expected capture, stamp or manifest")
