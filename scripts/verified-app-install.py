#!/usr/bin/env python3
"""Verify an XNook app against expected build information before installing it."""

import argparse
import fcntl
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile

# 执行安装校验不应在源码目录留下影响后续构建来源判定的缓存。
sys.dont_write_bytecode = True
from app_bundle_provenance import BUNDLE_ID, COMMIT_KEY, DIRTY_KEY, bundle_sha256, git, read_info


def check_lineage(repo, commit, required_commits):
    if not re.fullmatch(r"[a-f0-9]{40}|[a-f0-9]{64}", commit):
        raise ValueError("Expected Git commit must be a full lowercase commit hash")
    if git(repo, "cat-file", "-t", commit) != "commit":
        raise ValueError("Expected Git object must be a commit")
    # 即使在独立 worktree 中运行，本地 main 的修复也必须存在于候选包。
    for required in ["refs/heads/main", *required_commits]:
        if required != "refs/heads/main" and not re.fullmatch(r"[a-f0-9]{40}|[a-f0-9]{64}", required):
            raise ValueError("Required Git commits must be full lowercase commit hashes")
        result = subprocess.run(
            ["git", "-C", str(repo), "merge-base", "--is-ancestor", required, commit],
            capture_output=True,
        )
        if result.returncode != 0:
            raise ValueError(f"Candidate commit does not contain required Git history: {required}")


def verify_bundle(app, expected_commit, expected_sha256):
    if not re.fullmatch(r"[a-f0-9]{64}", expected_sha256):
        raise ValueError("Expected App SHA-256 must be a 64-digit lowercase hash")
    actual = bundle_sha256(app)
    if actual != expected_sha256:
        raise ValueError(f"App SHA-256 mismatch (actual {actual})")
    info = read_info(app)
    if info.get("CFBundleIdentifier") != BUNDLE_ID:
        raise ValueError("App bundle identifier is not XNook")
    if info.get(DIRTY_KEY) is not False or not info.get(COMMIT_KEY):
        raise ValueError("App lacks clean, verifiable Git provenance")
    if info[COMMIT_KEY] != expected_commit:
        raise ValueError(f"App Git commit mismatch (embedded {info[COMMIT_KEY]})")
    subprocess.run(
        ["/usr/bin/codesign", "--verify", "--deep", "--strict", "-R", f'=identifier "{BUNDLE_ID}"', str(app)],
        check=True,
    )


def require_stopped():
    result = subprocess.run(
        ["/usr/bin/pgrep", "-x", "-u", str(os.getuid()), "X Nook"], capture_output=True
    )
    if result.returncode == 0:
        raise ValueError("Quit X Nook before replacing the running app")
    if result.returncode != 1:
        raise ValueError("Could not verify whether X Nook is running")


def existing_app_identity(target):
    try:
        state = target.lstat()
    except FileNotFoundError:
        return None
    if target.is_symlink() or not target.is_dir() or read_info(target).get("CFBundleIdentifier") != BUNDLE_ID:
        raise ValueError("Install destination would replace a non-XNook item")
    return state.st_dev, state.st_ino


def install_app(app, destination, repo, commit, sha256, required_commits):
    if destination.suffix != ".app" or destination.is_symlink():
        raise ValueError("Install destination must be a real .app path")
    parent = destination.parent.resolve(strict=True)
    target = parent / destination.name
    source = app.resolve(strict=True)
    if source == target or source.is_relative_to(target) or target.is_relative_to(source):
        raise ValueError("Candidate and destination must be independent App paths")

    # 保留锁文件，避免并行安装在删除锁后锁住不同的 inode。
    fd = os.open(parent / f".{target.name}.install.lock", os.O_CREAT | os.O_NOFOLLOW | os.O_RDWR, 0o600)
    with os.fdopen(fd, "w"):
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        require_stopped()
        original = existing_app_identity(target)

        transaction = Path(tempfile.mkdtemp(prefix=".xnook-install-", dir=parent))
        stage = transaction / "candidate.app"
        backup = transaction / "previous.app"
        promoted = False
        try:
            subprocess.run(["/usr/bin/ditto", str(app), str(stage)], check=True)
            verify_bundle(stage, commit, sha256)
            check_lineage(repo, commit, required_commits)
            require_stopped()
            if existing_app_identity(target) != original:
                raise ValueError("Install destination changed during verification")
            if original is not None:
                target.rename(backup)
            stage.rename(target)
            promoted = True
            verify_bundle(target, commit, sha256)
        except BaseException:
            if promoted:
                target.rename(stage)
            if backup.exists():
                backup.rename(target)
            shutil.rmtree(transaction)
            raise
        if backup.exists():
            return backup
        transaction.rmdir()
        return None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("--commit", required=True, help="independently expected full Git commit")
    parser.add_argument("--sha256", required=True, help="expected bundleSHA256 from the verified build")
    parser.add_argument("--repo", type=Path, default=Path(__file__).resolve().parents[1],
                        help="XNook repository containing local main")
    parser.add_argument("--require-commit", action="append", default=[],
                        help="additional full Git commit required in candidate history")
    parser.add_argument("--destination", type=Path, default=Path("/Applications/X Nook.app"))
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--verify-only", action="store_true", help="verify without installing (default)")
    modes.add_argument("--install", action="store_true", help="stage, verify and replace the app")
    args = parser.parse_args()

    try:
        check_lineage(args.repo, args.commit, args.require_commit)
        verify_bundle(args.app.absolute(), args.commit, args.sha256)
        print(f"Verified XNook commit {args.commit}; App SHA-256 {args.sha256}")
        if args.install:
            backup = install_app(args.app.absolute(), args.destination.absolute(), args.repo,
                                 args.commit, args.sha256, args.require_commit)
            print(f"Installed: {args.destination}")
            if backup is not None:
                print(f"Previous App backup: {backup}")
    except (OSError, RuntimeError, ValueError, plistlib.InvalidFileException, subprocess.CalledProcessError) as error:
        parser.exit(1, f"XNook verification or install failed: {error}\n")


if __name__ == "__main__":
    main()
