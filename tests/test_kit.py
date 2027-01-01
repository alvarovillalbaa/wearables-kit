"""Verify ownership and generation without an Apple runtime or personal data."""
import contextlib
from io import StringIO
import hashlib
import json
from pathlib import Path
import plistlib
import re
import tempfile
import unittest

from ios.prepare import make, PROJECTS, PROFILES
from migration.migrate import audit

ROOT = Path(__file__).resolve().parents[1]


class Kit(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.workspace = Path(temp.name)
        self.out = self.workspace / "ios" / "Generated"
        self.files = {}
        for name, (directory, page, _) in PROJECTS.items():
            path = self.workspace / directory / "dist" / page
            path.parent.mkdir(parents=True)
            app = PROFILES[name][0]
            path.write_text(f"""<html><body>{name} wearables:capture
                <script>window.WearablesBridge.create('{app}')</script></body></html>""")
            self.files[name] = path

    def generate(self, selection=None, prefix="org.example.demo"):
        with contextlib.redirect_stdout(StringIO()):
            return make(self.workspace, selection or list(PROJECTS), prefix, self.out)

    def test_isolated_targets(self):
        config = self.generate()
        self.assertEqual(config, json.loads((self.out.parent / "project.json").read_text()))
        self.assertEqual(set(config["targets"]), {"TravelCompanion", "RealWorldMemory", "Workbench"})
        self.assertEqual(config["packages"]["MetaWearablesDAT"]["exactVersion"], "1.2.0")
        bundles, schemes = set(), set()
        for name, target in config["targets"].items():
            folder = self.out / name
            self.assertEqual((folder / "journal.html").read_bytes(), self.files[name].read_bytes())
            plist = plistlib.loads((folder / "Info.plist").read_bytes())
            self.assertTrue(plist["MWDAT"]["Analytics"]["OptOut"])
            self.assertEqual(plist["AllowEmbeddings"], name == "RealWorldMemory")
            scheme = plist["CFBundleURLTypes"][0]["CFBundleURLSchemes"][0]
            self.assertEqual(plist["MWDAT"]["AppLinkURLScheme"], scheme + "://")
            self.assertEqual({d["product"] for d in target["dependencies"]}, {"MWDATCore", "MWDATCamera"})
            bundles.add(target["settings"]["base"]["PRODUCT_BUNDLE_IDENTIFIER"])
            schemes.add(scheme)
        self.assertEqual(len(bundles), 3)
        self.assertEqual(len(schemes), 3)

    def test_single_app_needs_no_siblings(self):
        self.files["Workbench"].unlink()
        self.files["RealWorldMemory"].unlink()
        self.assertEqual(list(self.generate(["TravelCompanion"])["targets"]), ["TravelCompanion"])

    def test_foreign_interface_refused(self):
        self.files["Workbench"].write_text("<html>wrong</html>")
        with self.assertRaises(ValueError):
            self.generate(["Workbench"])
        self.assertFalse((self.out.parent / "project.json").exists())

    def test_swapped_valid_journals_do_not_replace_the_last_build(self):
        self.generate()
        before = (self.out / "Workbench" / "journal.html").read_bytes()
        self.files["Workbench"].write_bytes(self.files["RealWorldMemory"].read_bytes())
        with self.assertRaisesRegex(ValueError, "workbench"):
            self.generate()
        self.assertEqual((self.out / "Workbench" / "journal.html").read_bytes(), before)

    def test_capabilities_exports_and_staged_bytes(self):
        self.generate()
        expected = {
            "TravelCompanion": ("travel", ["travel/v1"]),
            "RealWorldMemory": ("memory", ["memory/v1", "memory/backup-v1"]),
            "Workbench": ("workbench", ["workbench.v1"]),
        }
        for name, (app, schemas) in expected.items():
            folder = self.out / name
            info = plistlib.loads((folder / "Info.plist").read_bytes())
            self.assertEqual(info["JournalID"], app)
            self.assertEqual(info["ExportSchemas"], schemas)
            self.assertEqual("NSMicrophoneUsageDescription" in info, app == "memory")
            self.assertEqual(info["JournalSHA256"], hashlib.sha256(self.files[name].read_bytes()).hexdigest())

    def test_mixed_build_refused_before_replacing_a_previous_resource(self):
        self.generate()
        before = (self.out / "TravelCompanion" / "journal.html").read_bytes()
        self.files["TravelCompanion"].write_bytes(before + b"<!-- changed -->")
        self.files["Workbench"].write_text("<html>wearables:capture</html>")
        with self.assertRaisesRegex(ValueError, "v1"):
            self.generate()
        self.assertEqual((self.out / "TravelCompanion" / "journal.html").read_bytes(), before)

    def test_no_external_file_via_symlink(self):
        self.files["Workbench"].unlink()
        self.files["Workbench"].symlink_to(self.files["RealWorldMemory"])
        with self.assertRaisesRegex(ValueError, "dist"):
            self.generate()
        self.assertFalse(self.out.exists())

    def test_bad_prefix(self):
        with self.assertRaises(ValueError):
            self.generate(prefix="../test")

    def test_root_package_includes_extracted_sources_exactly_once(self):
        manifest = (ROOT / "Package.swift").read_text()
        paths = re.findall(r'path: "([^"]+)"', manifest)
        self.assertEqual(len(set(paths)), len(paths))
        swift = set((ROOT / "packages").rglob("*.swift"))
        included = {p for path in paths for p in (ROOT / path).rglob("*.swift")}
        self.assertEqual(included, {p for p in swift if p.name != "Package.swift"})

    def test_extraction_and_patches(self):
        audit()


if __name__ == "__main__":
    unittest.main()
