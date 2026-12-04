import importlib.util
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest import mock


SCRIPTS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SCRIPTS))
from app_bundle_provenance import (  # noqa: E402
    BUNDLE_ID, COMMIT_KEY, DIRTY_KEY, bundle_sha256, capture_source, git, read_info,
    stamp_bundle, write_manifest,
)

spec = importlib.util.spec_from_file_location("verified_app_install", SCRIPTS / "verified-app-install.py")
installer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(installer)


class AppBundleProvenanceTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.repo = self.root / "source"
        self.repo.mkdir()
        git(self.repo, "init", "-b", "main")
        self.tracked = self.repo / "main.swift"
        self.tracked.write_text("first")
        self.first = self.commit()
        self.tracked.write_text("contains the main fix")
        self.main = self.commit()

    def commit(self):
        git(self.repo, "add", "main.swift")
        git(self.repo, "-c", "user.name=XNook Test", "-c", "user.email=tests@example.invalid",
            "-c", "commit.gpgsign=false", "commit", "-m", "Build fixture")
        return git(self.repo, "rev-parse", "HEAD")

    def make_app(self, name, commit, *, dirty=False):
        bundle = self.root / f"{name}.app"
        executable = bundle / "Contents" / "MacOS" / "X Nook"
        executable.parent.mkdir(parents=True)
        shutil.copyfile("/usr/bin/true", executable)
        executable.chmod(0o755)
        info = {
            "CFBundleIdentifier": BUNDLE_ID,
            "CFBundleExecutable": "X Nook",
            "CFBundleVersion": "1",
            "CFBundlePackageType": "APPL",
            COMMIT_KEY: commit,
            DIRTY_KEY: dirty,
        }
        (bundle / "Contents" / "Info.plist").write_bytes(plistlib.dumps(info))
        subprocess.run(
            ["/usr/bin/codesign", "--force", "--sign", "-", str(bundle)],
            check=True, capture_output=True,
        )
        return bundle

    def test_clean_stamp_and_changes_during_build(self):
        bundle = self.make_app("Stamp", self.main)
        plist = bundle / "Contents" / "Info.plist"
        before = capture_source(self.repo)
        self.assertEqual(before, {"commit": self.main, "dirty": False})
        stamp_bundle(self.repo, plist, before)
        self.assertIs(read_info(bundle)[DIRTY_KEY], False)
        self.tracked.write_text("changed during build")
        stamp_bundle(self.repo, plist, before)
        self.assertIs(read_info(bundle)[DIRTY_KEY], True)
        self.assertIs(capture_source(self.repo, ["--package-path", "/tmp/another"])["dirty"], True)
        archive = self.repo / "archive-source"
        archive.mkdir()
        self.assertEqual(capture_source(archive), {"commit": None, "dirty": True})

    def test_signed_bundle_and_hash_follow_all_resources(self):
        bundle = self.make_app("Candidate", self.main)
        sha = bundle_sha256(bundle)
        write_manifest(bundle)
        manifest = json.loads(bundle.with_name(bundle.name + ".provenance.json").read_text())
        self.assertEqual(manifest["bundleSHA256"], sha)
        self.assertEqual(manifest["sourceCommit"], self.main)
        clone = self.root / "Moved candidate.app"
        subprocess.run(["/usr/bin/ditto", str(bundle), str(clone)], check=True)
        installer.check_lineage(self.repo, self.main, [self.first])
        installer.verify_bundle(clone, self.main, sha)
        original = clone / "Contents" / "MacOS" / "X Nook"
        original.chmod(0o700)
        with self.assertRaisesRegex(ValueError, "SHA-256 mismatch"):
            installer.verify_bundle(clone, self.main, sha)
        original.chmod(0o755)
        self.assertEqual(bundle_sha256(clone), sha)
        (clone / "Contents" / "outside").symlink_to("/usr/bin/true")
        with self.assertRaisesRegex(ValueError, "outside"):
            bundle_sha256(clone)

    def test_wrong_commit_dirty_bundle_old_branch_and_bad_signature(self):
        old = self.make_app("Old", self.first)
        with self.assertRaisesRegex(ValueError, "required Git history"):
            installer.check_lineage(self.repo, self.first, [])
        with self.assertRaisesRegex(ValueError, "commit mismatch"):
            installer.verify_bundle(old, self.main, bundle_sha256(old))
        dirty = self.make_app("Dirty", self.main, dirty=True)
        with self.assertRaisesRegex(ValueError, "clean"):
            installer.verify_bundle(dirty, self.main, bundle_sha256(dirty))
        unsigned = self.make_app("Invalid signature", self.main)
        (unsigned / "Contents" / "Info.plist").write_bytes(
            plistlib.dumps({**read_info(unsigned), "CFBundleVersion": "2"})
        )
        with self.assertRaises(subprocess.CalledProcessError):
            installer.verify_bundle(unsigned, self.main, bundle_sha256(unsigned))

    def test_install_preserves_old_package_and_rolls_back_on_failure(self):
        bundle = self.make_app("Candidate", self.main)
        destination = self.make_app("Destination", self.first)
        old_sha = bundle_sha256(destination)
        new_sha = bundle_sha256(bundle)
        original_verify = installer.verify_bundle

        def fail_after_promotion(path, commit, sha):
            if path.resolve() == destination.resolve():
                raise ValueError("post-promotion verification failed")
            original_verify(path, commit, sha)

        with mock.patch.object(installer, "require_stopped"):
            with mock.patch.object(installer, "verify_bundle", side_effect=fail_after_promotion):
                with self.assertRaisesRegex(ValueError, "post-promotion"):
                    installer.install_app(bundle, destination, self.repo, self.main, new_sha, [])
            self.assertEqual(bundle_sha256(destination), old_sha)
            backup = installer.install_app(bundle, destination, self.repo, self.main, new_sha, [])
        self.assertEqual(bundle_sha256(backup), old_sha)
        self.assertEqual(bundle_sha256(destination), new_sha)

    def test_verify_only_cli_does_not_write_bytecode_or_install(self):
        bundle = self.make_app("Candidate", self.main)
        scripts = self.root / "scripts"
        scripts.mkdir()
        for name in ("verified-app-install.py", "app_bundle_provenance.py"):
            shutil.copy2(SCRIPTS / name, scripts / name)
        environment = {**os.environ}
        environment.pop("PYTHONDONTWRITEBYTECODE", None)
        environment.pop("PYTHONPYCACHEPREFIX", None)
        destination = self.root / "Unused.app"
        subprocess.run(
            [sys.executable, str(scripts / "verified-app-install.py"), str(bundle),
             "--verify-only", "--repo", str(self.repo), "--destination", str(destination),
             "--commit", self.main, "--sha256", bundle_sha256(bundle)],
            check=True, env=environment, capture_output=True,
        )
        self.assertFalse((scripts / "__pycache__").exists())
        self.assertFalse(destination.exists())


if __name__ == "__main__":
    unittest.main()
