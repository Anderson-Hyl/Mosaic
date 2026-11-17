import argparse
import hashlib
import json
import os
import importlib.machinery
import importlib.util
from pathlib import Path
import subprocess
import tempfile
import unittest
import xml.etree.ElementTree as ET
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]


def load(name):
    loader = importlib.machinery.SourceFileLoader(name.replace("-", "_"), str(ROOT / "Scripts" / name))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


release = load("release")
tests = load("release-tests")
publish = load("publish-release")


class AppcastFormatTests(unittest.TestCase):
    def feed(self):
        return ET.fromstring('''<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
          <channel><item><sparkle:version>2</sparkle:version>
          <sparkle:shortVersionString>1.0.1</sparkle:shortVersionString>
          <enclosure url="https://example.com/Mosaic-1.0.1-2.dmg"
            sparkle:edSignature="test-signature" length="123" type="application/octet-stream"/>
          </item></channel></rss>''')

    def test_accepts_version_element_emitted_by_sparkle_2_9(self):
        feed = self.feed()
        item = publish.validate_appcast(feed, "https://example.com/Mosaic-1.0.1-2.dmg", "2")
        self.assertIs(item, feed.find("./channel/item"))

    def test_rejects_wrong_build_url_and_missing_signature(self):
        for field in ["build", "url", "signature"]:
            with self.subTest(field=field):
                feed = self.feed()
                if field == "build":
                    feed.find(f"./channel/item/{{{publish.SPARKLE}}}version").text = "1"
                else:
                    key = "url" if field == "url" else f"{{{publish.SPARKLE}}}edSignature"
                    feed.find("./channel/item/enclosure").set(key, "")
                with self.assertRaises(RuntimeError):
                    publish.validate_appcast(feed, "https://example.com/Mosaic-1.0.1-2.dmg", "2")


class ReleaseGateTests(unittest.TestCase):
    def test_runner_executes_pipeline_tests_then_swift_and_records_both(self):
        with tempfile.TemporaryDirectory() as temporary:
            output = Path(temporary)
            summary = {"result": "Passed", "passedTests": 20, "failedTests": 0}
            with patch.object(tests, "validate_targets", return_value=["ExampleTests"]), patch.object(tests.subprocess, "run") as run, patch.object(tests.subprocess, "check_output", side_effect=[json.dumps(summary), "a" * 40, ""]), patch("sys.argv", ["release-tests", "--output", temporary]):
                tests.main()
            receipt = json.loads((output / "passed.json").read_text())
            self.assertTrue(receipt["pipelineTestsPassed"])
            self.assertEqual(receipt["summary"], summary)
            self.assertIn("unittest", run.call_args_list[0].args[0])
            self.assertEqual(run.call_args_list[1].args[0][0], "xcodebuild")

    def test_runner_removes_old_receipt_before_failure(self):
        with tempfile.TemporaryDirectory() as temporary:
            receipt = Path(temporary) / "passed.json"
            receipt.write_text('{"old": true}')
            with patch.object(tests, "validate_targets", return_value=["ExampleTests"]), patch.object(tests.subprocess, "run", side_effect=subprocess.CalledProcessError(1, "unittest")), patch("sys.argv", ["release-tests", "--output", temporary]):
                with self.assertRaises(subprocess.CalledProcessError):
                    tests.main()
            self.assertFalse(receipt.exists())

    def test_failed_tests_stop_before_any_build_or_publication(self):
        calls = []

        def run(*args, **kwargs):
            calls.append(args)
            if str(args[0]).endswith("release-tests"):
                raise subprocess.CalledProcessError(65, args)

        args = argparse.Namespace(validate=True, archive_input=None, profile="mosaic-notary")
        with patch.object(release, "run", side_effect=run), patch.object(release, "git", return_value="a" * 40):
            with self.assertRaises(subprocess.CalledProcessError):
                release.build_checkout(args)
        self.assertEqual(len(calls), 2)
        self.assertEqual(calls[0], ("xcodegen", "generate"))
        self.assertTrue(str(calls[1][0]).endswith("release-tests"))

    def test_main_is_fetched_and_built_in_a_detached_checkout(self):
        calls = []
        sha = "b" * 40
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)

            def run(*args, **kwargs):
                calls.append(tuple(str(arg) for arg in args))
                if args[:3] == ("git", "worktree", "add"):
                    checkout = Path(args[4])
                    (checkout / "Scripts").mkdir(parents=True)
                    (checkout / "Scripts/release-tests").touch()
                    (checkout / "Scripts/release-build").touch()

            args = argparse.Namespace(publish=False, archive_input=None, profile="mosaic-notary")
            with patch.object(release, "ROOT", root), patch.object(release, "run", side_effect=run), patch.object(release, "git", return_value=sha):
                release.source_checkout(args)
        self.assertEqual(calls[0], ("git", "fetch", "origin", "refs/heads/main"))
        self.assertEqual(calls[1][:4], ("git", "worktree", "add", "--detach"))
        self.assertEqual(calls[1][-1], sha)
        self.assertIn("--checkout", calls[2])
        self.assertIn(sha, calls[2])
        self.assertFalse(any("reset" in call or "stash" in call for call in calls))

    def test_missing_pipeline_on_main_does_not_run_old_release_script(self):
        with tempfile.TemporaryDirectory() as temporary, patch.object(release, "ROOT", Path(temporary)), patch.object(release, "run") as run, patch.object(release, "git", return_value="c" * 40):
            args = argparse.Namespace(publish=False, archive_input=None, profile=None)
            with self.assertRaisesRegex(RuntimeError, "not on origin/main"):
                release.source_checkout(args)
            self.assertEqual(run.call_count, 2)

    def test_scheme_covers_every_package_test_target(self):
        self.assertEqual(len(tests.validate_targets(ROOT)), 7)

    def test_incomplete_scheme_is_rejected(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / "MosaicPackage").mkdir()
            (root / "MosaicPackage/Package.swift").write_text('.testTarget(name: "OneTests"), .testTarget(name: "TwoTests")')
            scheme = root / "Mosaic.xcodeproj/xcshareddata/xcschemes/Mosaic.xcscheme"
            scheme.parent.mkdir(parents=True)
            scheme.write_text('<Scheme><TestAction><Testables><TestableReference skipped="NO"><BuildableReference BlueprintName="OneTests"/></TestableReference></Testables></TestAction></Scheme>')
            with self.assertRaises(RuntimeError):
                tests.validate_targets(root)

    def test_zero_failed_or_unknown_results_cannot_satisfy_gate(self):
        for summary in [
            {"result": "Passed", "passedTests": 0},
            {"result": "Failed", "passedTests": 10, "failedTests": 1},
            {"result": "unknown", "passedTests": 10},
            {"result": "Passed", "passedTests": 10, "failedTests": 1},
        ]:
            with self.subTest(summary=summary), self.assertRaises(RuntimeError):
                tests.validate_summary(summary)
        tests.validate_summary({"result": "Passed", "passedTests": 10, "failedTests": 0})


class PublicationTests(unittest.TestCase):
    def fixture(self, root):
        dmg = root / "Mosaic-1.0.1-1.dmg"
        dmg.write_bytes(b"immutable fixture")
        manifest = {
            "version": "1.0.1", "build": "1", "file": dmg.name, "notarized": True,
            "architecture": "arm64", "sourceCommit": "d" * 40,
            "minimumSystemVersion": "15.0",
            "tests": {"dirty": False, "commit": "d" * 40, "pipelineTestsPassed": True, "targets": tests.validate_targets(ROOT), "summary": {"result": "Passed", "passedTests": 10, "failedTests": 0}},
            "sha256": hashlib.sha256(dmg.read_bytes()).hexdigest(), "bytes": dmg.stat().st_size,
        }
        return manifest, dmg

    def test_changed_dmg_cannot_be_published(self):
        with tempfile.TemporaryDirectory() as temporary:
            manifest, dmg = self.fixture(Path(temporary))
            publish.validate_manifest(manifest, dmg)
            dmg.write_bytes(b"changed")
            with self.assertRaisesRegex(RuntimeError, "changed after validation"):
                publish.validate_manifest(manifest, dmg)

    def test_dirty_or_failed_or_unnotarized_release_cannot_be_published(self):
        for change in ["dirty", "failed", "unnotarized"]:
            with self.subTest(change=change), tempfile.TemporaryDirectory() as temporary:
                manifest, dmg = self.fixture(Path(temporary))
                if change == "dirty":
                    manifest["tests"]["dirty"] = True
                elif change == "failed":
                    manifest["tests"]["summary"]["result"] = "Failed"
                else:
                    manifest["notarized"] = False
                with self.assertRaises(RuntimeError):
                    publish.validate_manifest(manifest, dmg)

    def test_unnotarized_release_can_be_published_with_skip_notarize(self):
        with tempfile.TemporaryDirectory() as temporary:
            manifest, dmg = self.fixture(Path(temporary))
            manifest["notarized"] = False
            # Should succeed without raising
            publish.validate_manifest(manifest, dmg, skip_notarize=True)

    def test_preview_release_must_skip_notarization(self):
        with tempfile.TemporaryDirectory() as temporary:
            manifest, dmg = self.fixture(Path(temporary))
            with self.assertRaises(RuntimeError):
                publish.validate_manifest(manifest, dmg, preview=True)
            publish.validate_manifest(manifest, dmg, skip_notarize=True, preview=True)

    def test_latest_metadata_records_notarization_and_preview(self):
        with tempfile.TemporaryDirectory() as temporary:
            manifest, dmg = self.fixture(Path(temporary))
            url = "https://example.test/v1.0.1/Mosaic-1.0.1-1.dmg"
            released = publish.latest_metadata(manifest, url)
            self.assertTrue(released["notarized"])
            self.assertFalse(released["preview"])
            self.assertEqual(released["url"], url)
            self.assertEqual(released["build"], "1")
            self.assertNotIn("downloadCount", released)
            carried = publish.latest_metadata(manifest, url, previous={"downloadCount": 11})
            self.assertEqual(carried["downloadCount"], 11)
            for bad in ["11", -1, True, None]:
                self.assertNotIn("downloadCount", publish.latest_metadata(manifest, url, previous={"downloadCount": bad}))
            manifest["notarized"] = False
            preview = publish.latest_metadata(manifest, url, preview=True)
            self.assertFalse(preview["notarized"])
            self.assertTrue(preview["preview"])

    def page(self, hero_button, download_button=None):
        download_button = hero_button if download_button is None else download_button
        return (
            f'<div class="hero">{hero_button}'
            '<span class="cta-note" id="mosaic-download-note">macOS 15+<br>Local-first. No account.</span></div>'
            f'<section id="download">{download_button}'
            '<p class="muted" id="mosaic-download-disclaimer">Requires macOS 15+. No account, no sync.</p></section>'
        )

    def test_download_page_updates_first_and_subsequent_releases(self):
        source = self.page('<span class="btn btn-disabled" aria-disabled="true">Download coming soon</span>')
        first = publish.update_download_page(source, "https://example.test/v1.dmg", "1.0.1")
        second = publish.update_download_page(first, "https://example.test/v2.dmg", "1.0.2")
        self.assertNotIn("v1.dmg", second)
        self.assertIn("v2.dmg", second)
        self.assertEqual(second.count('id="mosaic-download-link"'), 2)
        self.assertNotIn("preview", second)
        self.assertNotIn("not notarized", second)

    def test_download_page_updates_multiple_coming_soon_buttons(self):
        source = self.page(
            '<span class="btn btn-lg btn-disabled" aria-disabled="true">Download coming soon</span>',
            '<span class="btn btn-lg btn-xl btn-disabled" aria-disabled="true">Download coming soon</span>',
        )
        updated = publish.update_download_page(source, "https://example.test/v1.dmg", "1.0.1")
        self.assertNotIn("Download coming soon", updated)
        self.assertEqual(updated.count('id="mosaic-download-link"'), 2)
        self.assertIn('Download Mosaic 1.0.1', updated)

    def test_preview_download_page_is_labeled_and_a_later_release_clears_it(self):
        source = self.page('<span class="btn btn-disabled" aria-disabled="true">Download coming soon</span>')
        preview = publish.update_download_page(source, "https://example.test/v1.dmg", "1.0.0", preview=True)
        self.assertIn("Download Mosaic 1.0.0 preview", preview)
        self.assertIn("not notarized", preview)
        self.assertEqual(preview.lower().count("preview"), 4)
        released = publish.update_download_page(preview, "https://example.test/v2.dmg", "1.0.1")
        self.assertIn("Download Mosaic 1.0.1", released)
        self.assertNotIn("preview", released)
        self.assertNotIn("not notarized", released)
        self.assertIn("Local-first. No account.", released)
        # The build is arm64-only; a released page must still say so.
        self.assertEqual(released.count("Apple silicon"), 2)
        self.assertEqual(released.count('class="btn btn-lg btn-xl mosaic-download-link"'), 2)

    def test_preview_without_download_notes_stops_publication(self):
        source = '<span class="btn btn-disabled" aria-disabled="true">Download coming soon</span>'
        with self.assertRaisesRegex(RuntimeError, "unlabeled download page"):
            publish.update_download_page(source, "https://example.test/v1.dmg", "1.0.0", preview=True)

    def test_ambiguous_download_markup_stops_publication(self):
        with self.assertRaises(RuntimeError):
            publish.update_download_page("<p>Redesigned website</p>", "https://example.test/a.dmg", "1.0.1")


class CloudHookTests(unittest.TestCase):
    def test_pre_hook_does_not_access_source_during_test_without_building(self):
        environment = {"PATH": os.environ["PATH"], "CI_XCODEBUILD_ACTION": "test-without-building"}
        result = subprocess.run(["sh", str(ROOT / "ci_scripts/ci_pre_xcodebuild.sh")], env=environment, capture_output=True)
        self.assertEqual(result.returncode, 0)

    def test_post_hook_preserves_action_failure(self):
        for code in ["1", "65"]:
            with self.subTest(code=code):
                environment = {"PATH": os.environ["PATH"], "CI_XCODEBUILD_ACTION": "archive", "CI_XCODEBUILD_EXIT_CODE": code}
                result = subprocess.run(["sh", str(ROOT / "ci_scripts/ci_post_xcodebuild.sh")], env=environment, capture_output=True)
                self.assertNotEqual(result.returncode, 0)
                self.assertNotIn(b"finished", result.stdout)


if __name__ == "__main__":
    unittest.main()
