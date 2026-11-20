import hashlib
import importlib.machinery
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile
import textwrap
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]


def load(name):
    loader = importlib.machinery.SourceFileLoader(name.replace("-", "_"), str(ROOT / "Scripts" / name))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


cleanup = load("build-cleanup")
agent_build = load("agent-build")
release = load("release")


def git(root, *args):
    return subprocess.run(["git", "-C", str(root), *args], check=True, capture_output=True, text=True).stdout


class Repo:
    """A throwaway repository with real release worktrees."""

    def __init__(self, directory):
        self.root = Path(directory).resolve()
        git(self.root, "init", "-q", "-b", "main")
        git(self.root, "config", "user.email", "t@example.com")
        git(self.root, "config", "user.name", "t")
        (self.root / "README.md").write_text("source\n")
        (self.root / ".gitignore").write_text(".build/\n.release-archive/\n")
        git(self.root, "add", ".")
        git(self.root, "commit", "-q", "-m", "init")
        self.commit = git(self.root, "rev-parse", "HEAD").strip()

    def snapshot(self, index, published=True, built=None):
        name = f"2026111{index}T000000Z-{self.commit[:12]}-{index:06x}"
        directory = self.root / ".build/Releases" / name
        source = directory / "source"
        directory.mkdir(parents=True)
        git(self.root, "worktree", "add", "-q", "--detach", str(source), self.commit)
        build = source / ".build"
        for cache in cleanup.SNAPSHOT_CACHES:
            (build / cache).mkdir(parents=True)
            (build / cache / "blob").write_bytes(b"x" * 64)
        (build / "Archives/Mosaic.xcarchive/dSYMs/Mosaic.dSYM").mkdir(parents=True)
        (build / "ReleaseLogs").mkdir(parents=True)
        (build / "ReleaseLogs/tests.log").write_text("ok\n")
        (build / "ReleaseTests/Tests-1.xcresult").mkdir(parents=True)
        if built if built is not None else published:
            dist = build / "Distribution"
            dist.mkdir(parents=True)
            dmg = dist / f"Mosaic-1.{index}.0-{index}.dmg"
            dmg.write_bytes(f"dmg {index}".encode())
            (dist / "release.json").write_text(json.dumps({
                "file": dmg.name, "sha256": hashlib.sha256(dmg.read_bytes()).hexdigest(),
                "version": f"1.{index}.0", "build": str(index), "sourceCommit": self.commit,
            }))
            if published:
                publication = dist / "publication-abc"
                (publication / "appcast").mkdir(parents=True)
                (publication / "release-notes.md").write_text("notes\n")
        return directory

    def worktrees(self):
        return [line.split(" ", 1)[1] for line in git(self.root, "worktree", "list", "--porcelain").splitlines()
                if line.startswith("worktree ")]


class SafeRemoveTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.repo = Repo(self.temporary.name)
        (self.repo.root / ".build").mkdir()

    def tearDown(self):
        self.temporary.cleanup()

    def test_refuses_outside_build_and_build_itself(self):
        for target in [self.repo.root, self.repo.root / ".git", self.repo.root / ".build", Path("/tmp")]:
            with self.subTest(target=target), self.assertRaises(cleanup.CleanupRefused):
                cleanup.safe_remove(target, self.repo.root, executables=[])
        self.assertTrue((self.repo.root / "README.md").is_file())
        self.assertTrue((self.repo.root / ".git").is_dir())

    def test_refuses_symlink_that_escapes(self):
        outside = Path(self.temporary.name) / "outside"
        outside.mkdir()
        (outside / "keep").write_text("keep")
        link = self.repo.root / ".build/escape"
        link.symlink_to(outside)
        with self.assertRaises(cleanup.CleanupRefused):
            cleanup.safe_remove(link, self.repo.root, executables=[])
        self.assertTrue((outside / "keep").is_file())

    def test_refuses_release_archive_and_nested_repository(self):
        nested = self.repo.root / ".build/vendor"
        (nested / ".git").mkdir(parents=True)
        with self.assertRaises(cleanup.CleanupRefused):
            cleanup.safe_remove(nested, self.repo.root, executables=[])
        archive = self.repo.root / ".release-archive/Mosaic-1.0.0-1"
        archive.mkdir(parents=True)
        with self.assertRaises(cleanup.CleanupRefused):
            cleanup.safe_remove(archive, self.repo.root, executables=[])

    def test_refuses_folder_a_running_app_comes_from(self):
        folder = self.repo.root / ".build/DerivedDataKiro"
        app = folder / "Build/Products/Debug/Mosaic.app/Contents/MacOS"
        app.mkdir(parents=True)
        with self.assertRaisesRegex(cleanup.CleanupRefused, "running process"):
            cleanup.safe_remove(folder, self.repo.root, executables=[str(app / "Mosaic")])
        self.assertTrue(folder.is_dir())
        cleanup.safe_remove(folder, self.repo.root, executables=["/Applications/Mosaic.app/Contents/MacOS/Mosaic"])
        self.assertFalse(folder.exists())


class ReleasePruneTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.repo = Repo(self.temporary.name)

    def tearDown(self):
        self.temporary.cleanup()

    def test_dry_run_changes_nothing(self):
        for index in range(1, 6):
            self.repo.snapshot(index)
        before = sorted(str(path) for path in self.repo.root.rglob("*"))
        plan = cleanup.prune_releases(self.repo.root, keep=2, apply=False, executables=[])
        self.assertTrue(any(action.startswith("remove snapshot") for action in plan.actions))
        self.assertEqual(sorted(str(path) for path in self.repo.root.rglob("*")), before)
        self.assertFalse((self.repo.root / ".release-archive").exists())

    def test_keeps_newest_archives_published_and_removes_worktrees_through_git(self):
        directories = [self.repo.snapshot(index) for index in range(1, 6)]
        cleanup.prune_releases(self.repo.root, keep=2, apply=True, executables=[])
        remaining = sorted(path.name for path in (self.repo.root / ".build/Releases").iterdir())
        self.assertEqual(remaining, [directories[3].name, directories[4].name])
        registered = self.repo.worktrees()
        self.assertEqual(len(registered), 3)  # main + two snapshots
        for index in range(1, 6):
            archived = self.repo.root / f".release-archive/Mosaic-1.{index}.0-{index}-{self.repo.commit[:12]}"
            self.assertEqual((archived / f"Mosaic-1.{index}.0-{index}.dmg").read_bytes(), f"dmg {index}".encode())
            for name in ["release.json", "release-notes.md", "ReleaseLogs/tests.log", "dSYMs/Mosaic.dSYM", "appcast"]:
                self.assertTrue((archived / name).exists(), name)
        # Kept snapshots lose their build caches, not their release files.
        kept = directories[4] / "source/.build"
        for cache in cleanup.SNAPSHOT_CACHES:
            self.assertFalse((kept / cache).exists(), cache)
        self.assertFalse((kept / "ReleaseTests/Tests-1.xcresult").exists())
        self.assertTrue((kept / "Distribution/release.json").is_file())
        self.assertTrue((kept / "ReleaseLogs/tests.log").is_file())
        self.assertTrue((self.repo.root / "README.md").is_file())
        self.assertEqual(git(self.repo.root, "status", "--porcelain"), "")

    def test_default_keeps_no_snapshot_once_everything_is_archived(self):
        directories = [self.repo.snapshot(index) for index in range(1, 4)]
        cleanup.prune_releases(self.repo.root, apply=True, executables=[])
        self.assertEqual(list((self.repo.root / ".build/Releases").iterdir()), [])
        self.assertEqual(len(self.repo.worktrees()), 1)  # main only
        for index in range(1, 4):
            archived = self.repo.root / f".release-archive/Mosaic-1.{index}.0-{index}-{self.repo.commit[:12]}"
            self.assertTrue((archived / f"Mosaic-1.{index}.0-{index}.dmg").is_file())
        self.assertTrue((self.repo.root / "README.md").is_file())
        self.assertEqual(git(self.repo.root, "status", "--porcelain"), "")
        self.assertTrue(all(not d.exists() for d in directories))

    def test_default_keeps_a_failed_run_after_the_last_release_for_a_retry(self):
        old_failure = self.repo.snapshot(1, published=False, built=False)
        self.repo.snapshot(2)
        retry = self.repo.snapshot(3, published=False, built=False)
        cleanup.prune_releases(self.repo.root, apply=True, executables=[])
        remaining = [path.name for path in (self.repo.root / ".build/Releases").iterdir()]
        self.assertEqual(remaining, [retry.name])
        self.assertFalse(old_failure.exists())
        for cache in cleanup.SNAPSHOT_CACHES:
            self.assertTrue((retry / "source/.build" / cache).is_dir(), cache)

    def test_failed_snapshot_in_window_keeps_everything_for_a_retry(self):
        self.repo.snapshot(1)
        failed = self.repo.snapshot(2, published=False, built=False)
        cleanup.prune_releases(self.repo.root, keep=3, apply=True, executables=[])
        for cache in cleanup.SNAPSHOT_CACHES:
            self.assertTrue((failed / "source/.build" / cache).is_dir(), cache)

    def test_failed_snapshot_replaced_by_a_later_release_loses_its_caches(self):
        failed = self.repo.snapshot(1, published=False, built=False)
        self.repo.snapshot(2)
        cleanup.prune_releases(self.repo.root, keep=3, apply=True, executables=[])
        self.assertTrue(failed.is_dir())
        for cache in cleanup.SNAPSHOT_CACHES:
            self.assertFalse((failed / "source/.build" / cache).exists(), cache)
        self.assertTrue((failed / "source/.build/ReleaseLogs/tests.log").is_file())
        self.assertTrue((failed / "source/README.md").is_file())

    def test_failed_snapshot_after_the_last_release_keeps_its_caches(self):
        self.repo.snapshot(1)
        failed = self.repo.snapshot(2, published=False, built=True)
        cleanup.prune_releases(self.repo.root, keep=3, apply=True, executables=[])
        self.assertTrue((failed / "source/.build/Archives/Mosaic.xcarchive/dSYMs").is_dir())

    def test_unpublished_build_keeps_its_dsyms(self):
        built = self.repo.snapshot(1, published=False, built=True)
        cleanup.prune_releases(self.repo.root, keep=3, apply=True, executables=[])
        self.assertTrue((built / "source/.build/Archives/Mosaic.xcarchive/dSYMs").is_dir())
        self.assertFalse((built / "source/.build/DerivedDataRelease").exists())
        self.assertFalse((self.repo.root / ".release-archive").exists())

    def test_snapshot_with_local_changes_is_not_removed(self):
        dirty = self.repo.snapshot(1)
        (dirty / "source/README.md").write_text("edited\n")
        for index in range(2, 4):
            self.repo.snapshot(index)
        plan = cleanup.prune_releases(self.repo.root, keep=1, apply=True, executables=[])
        self.assertTrue((dirty / "source/README.md").is_file())
        self.assertTrue(any("local changes" in reason for reason in plan.skipped))

    def test_changed_dmg_is_not_archived_and_its_snapshot_is_kept(self):
        broken = self.repo.snapshot(1)
        (broken / "source/.build/Distribution/Mosaic-1.1.0-1.dmg").write_bytes(b"tampered")
        for index in range(2, 4):
            self.repo.snapshot(index)
        cleanup.prune_releases(self.repo.root, keep=1, apply=True, executables=[])
        self.assertTrue(broken.is_dir())
        self.assertFalse((self.repo.root / f".release-archive/Mosaic-1.1.0-1-{self.repo.commit[:12]}/Mosaic-1.1.0-1.dmg").exists())

    def test_archive_is_never_pruned(self):
        for index in range(1, 4):
            self.repo.snapshot(index)
        cleanup.prune_releases(self.repo.root, keep=1, apply=True, executables=[])
        cleanup.prune_releases(self.repo.root, keep=1, apply=True, executables=[])
        self.assertEqual(len(list((self.repo.root / ".release-archive").iterdir())), 3)

    def test_release_runs_cleanup_only_after_success(self):
        root = self.repo.root
        args = type("Args", (), {"publish": False, "archive_input": None, "profile": None, "keep_snapshots": 2})()

        def fake_run(*command, **kwargs):
            if command[:3] == ("git", "worktree", "add"):
                checkout = Path(command[4])
                (checkout / "Scripts").mkdir(parents=True)
                (checkout / "Scripts/release-tests").touch()
                (checkout / "Scripts/release-build").touch()
            elif "--checkout" in [str(part) for part in command]:
                raise subprocess.CalledProcessError(1, command)

        with patch.object(release, "ROOT", root), patch.object(release, "run", side_effect=fake_run), \
                patch.object(release, "git", return_value="d" * 40), patch.object(release, "load_cleanup") as loader:
            with self.assertRaises(subprocess.CalledProcessError):
                release.source_checkout(args)
            loader.assert_not_called()

        def succeed(*command, **kwargs):
            if command[:3] == ("git", "worktree", "add"):
                fake_run(*command)

        with patch.object(release, "ROOT", root), patch.object(release, "run", side_effect=succeed), \
                patch.object(release, "git", return_value="e" * 40), patch.object(release, "load_cleanup") as loader:
            release.source_checkout(args)
            loader.return_value.after_release.assert_called_once_with(root, keep=2)


class LegacyAndLogTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.repo = Repo(self.temporary.name)
        self.build = self.repo.root / ".build"

    def tearDown(self):
        self.temporary.cleanup()

    def test_legacy_lists_validation_folders_but_not_fixed_ones(self):
        for name in ["TaskValidation", "DerivedDataMenuTest", "DerivedData", "Releases", "AgentBuilds", "SourcePackages"]:
            (self.build / name).mkdir(parents=True)
        names = [item.name for item in cleanup.legacy_folders(self.repo.root)]
        self.assertEqual(names, ["DerivedDataMenuTest", "TaskValidation"])
        cleanup.prune_legacy(self.repo.root, apply=True, executables=[])
        self.assertTrue((self.build / "DerivedData").is_dir())
        self.assertFalse((self.build / "TaskValidation").exists())

    def test_legacy_includes_swift_test_scratch_folders_but_not_swiftpm_ones(self):
        package = self.repo.root / "MosaicPackage/.build"
        for name in ["PrimeCanaryValidation", "out", "checkouts", "repositories"]:
            (package / name).mkdir(parents=True)
        names = [str(item.relative_to(self.repo.root)) for item in cleanup.legacy_folders(self.repo.root)]
        self.assertEqual(names, ["MosaicPackage/.build/PrimeCanaryValidation"])
        cleanup.prune_legacy(self.repo.root, apply=True, executables=[])
        self.assertFalse((package / "PrimeCanaryValidation").exists())
        for name in ["out", "checkouts", "repositories"]:
            self.assertTrue((package / name).is_dir(), name)
        with self.assertRaises(cleanup.CleanupRefused):
            cleanup.safe_remove(package, self.repo.root, executables=[], apply=False)
        with self.assertRaises(cleanup.CleanupRefused):
            cleanup.safe_remove(self.repo.root / "MosaicPackage", self.repo.root, executables=[], apply=False)

    def test_failure_logs_are_capped(self):
        logs = self.build / "AgentBuilds/logs"
        for index in range(5):
            (logs / f"2026111{index}T000000Z-build-{index:06x}").mkdir(parents=True)
        cleanup.prune_agent_logs(self.repo.root, keep=2, apply=True, executables=[])
        self.assertEqual(len(list(logs.iterdir())), 2)
        self.assertTrue((logs / "20261114T000000Z-build-000004").is_dir())

    def test_abandoned_run_is_removed_but_a_live_one_is_not(self):
        runs = self.build / "AgentBuilds/runs"
        dead, live = runs / "dead", runs / "live"
        for run, pid in [(dead, 999_999), (live, os.getpid())]:
            run.mkdir(parents=True)
            (run / "owner.pid").write_text(f"{pid}\n")
        cleanup.prune_agent_leftovers(self.repo.root, apply=True, executables=[])
        self.assertFalse(dead.exists())
        self.assertTrue(live.is_dir())


class AgentBuildTests(unittest.TestCase):
    """Runs Scripts/agent-build against a stub xcodebuild."""

    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.repo = Repo(self.temporary.name)
        (self.repo.root / "MosaicPackage").mkdir()
        (self.repo.root / "MosaicPackage/Package.resolved").write_text('{"pins": []}\n')
        self.calls = Path(self.temporary.name) / "calls.log"
        stub = Path(self.temporary.name) / "xcodebuild"
        stub.write_text(textwrap.dedent(f"""\
            #!/bin/sh
            echo "$@" >> {self.calls}
            case " $* " in *" -resolvePackageDependencies "*) exit 0 ;; esac
            derived=""; result=""
            while [ $# -gt 0 ]; do
              case "$1" in
                -derivedDataPath) derived="$2"; shift ;;
                -resultBundlePath) result="$2"; shift ;;
              esac
              shift
            done
            [ -n "$derived" ] && mkdir -p "$derived/Build" && echo built > "$derived/Build/product"
            [ -n "$result" ] && mkdir -p "$result"
            echo "stub output"
            exit "${{STUB_EXIT:-0}}"
            """))
        stub.chmod(0o755)
        self.environment = patch.dict(os.environ, {"MOSAIC_AGENT_BUILD_XCODEBUILD": str(stub)})
        self.environment.start()

    def tearDown(self):
        self.environment.stop()
        self.temporary.cleanup()

    def agent_builds(self):
        return self.repo.root / ".build/AgentBuilds"

    def swift_stub(self, exit_code):
        stub = Path(self.temporary.name) / "swift"
        stub.write_text(f"#!/bin/sh\necho \"$PWD $@\" >> {self.calls}\necho swift output\nexit {exit_code}\n")
        stub.chmod(0o755)
        return patch.dict(os.environ, {"MOSAIC_AGENT_BUILD_SWIFT": str(stub)})

    def test_swift_test_reuses_the_package_build_and_leaves_nothing(self):
        with self.swift_stub(0):
            agent_build.run_swift_test(self.repo.root, extra=["--filter", "X"])
        call = self.calls.read_text()
        self.assertIn(str(self.repo.root / "MosaicPackage"), call)
        self.assertIn("test --force-resolved-versions --filter X", call)
        self.assertEqual(list((self.agent_builds() / "runs").iterdir()), [])

    def test_swift_test_failure_keeps_its_log(self):
        with self.swift_stub(1), self.assertRaises(agent_build.BuildFailed) as raised:
            agent_build.run_swift_test(self.repo.root)
        self.assertIn("swift output", (raised.exception.log_dir / "build.log").read_text())
        self.assertEqual(list((self.agent_builds() / "runs").iterdir()), [])

    def test_swift_test_refuses_a_private_scratch_path(self):
        for extra in (["--scratch-path", ".build/NewValidation"], ["--build-path=.build/X"]):
            with self.swift_stub(0), self.assertRaises(agent_build.BuildFailed):
                agent_build.run_swift_test(self.repo.root, extra=extra)
        self.assertFalse(self.calls.exists())

    def test_throwaway_success_leaves_no_build_folder(self):
        self.assertIsNone(agent_build.run(self.repo.root, "build"))
        self.assertEqual(list((self.agent_builds() / "runs").iterdir()), [])
        self.assertFalse((self.agent_builds() / "logs").exists())

    def test_failure_keeps_log_and_result_but_not_derived_data(self):
        with patch.dict(os.environ, {"STUB_EXIT": "1"}):
            with self.assertRaises(agent_build.BuildFailed) as raised:
                agent_build.run(self.repo.root, "test")
        logs = raised.exception.log_dir
        self.assertIn("stub output", (logs / "build.log").read_text())
        self.assertTrue((logs / "Result.xcresult").is_dir())
        self.assertEqual(list((self.agent_builds() / "runs").iterdir()), [])

    def test_slot_is_reused_and_kept(self):
        first = agent_build.run(self.repo.root, "build", slot="app")
        second = agent_build.run(self.repo.root, "build", slot="app")
        self.assertEqual(first, second)
        self.assertTrue((first / "Build/product").is_file())

    def test_busy_slot_is_not_shared(self):
        lock = self.agent_builds() / "slot-app.lock"
        with agent_build.locked(lock, agent_build.fcntl.LOCK_EX, wait=0):
            with self.assertRaisesRegex(agent_build.BuildFailed, "held by another build"):
                agent_build.run(self.repo.root, "build", slot="app", wait=0)

    def test_packages_are_shared_and_resolved_once_per_resolved_file(self):
        agent_build.run(self.repo.root, "build")
        agent_build.run(self.repo.root, "build")
        calls = self.calls.read_text().splitlines()
        self.assertEqual(sum("-resolvePackageDependencies" in call for call in calls), 1)
        packages = str(self.repo.root / ".build/SourcePackages")
        builds = [call for call in calls if call.startswith("build ")]
        self.assertEqual(len(builds), 2)
        for call in builds:
            self.assertIn(f"-clonedSourcePackagesDirPath {packages}", call)
            self.assertIn("-disableAutomaticPackageResolution", call)
            self.assertIn("-onlyUsePackageVersionsFromResolvedFile", call)
        (self.repo.root / "MosaicPackage/Package.resolved").write_text('{"pins": [1]}\n')
        agent_build.run(self.repo.root, "build")
        calls = self.calls.read_text().splitlines()
        self.assertEqual(sum("-resolvePackageDependencies" in call for call in calls), 2)

    def test_resolution_waits_for_a_build_holding_the_package_lock(self):
        lock = self.repo.root / ".build/SourcePackages.lock"
        with agent_build.locked(lock, agent_build.fcntl.LOCK_SH, wait=0):
            with self.assertRaisesRegex(agent_build.BuildFailed, "held by another build"):
                agent_build.run(self.repo.root, "build", wait=0)
        # The failed run cleaned its folder and kept a log.
        self.assertEqual(list((self.agent_builds() / "runs").iterdir()), [])
        self.assertEqual(len(list((self.agent_builds() / "logs").iterdir())), 1)


if __name__ == "__main__":
    unittest.main()
