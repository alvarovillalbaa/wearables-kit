"""Generate and build unsigned targets on a Mac with full Xcode and XcodeGen."""
import argparse
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from prepare import HERE, PROJECTS, make


def check(siblings, prefix, simulator):
    config = make(siblings, list(PROJECTS), prefix, HERE / "Generated")
    if not shutil.which("xcodegen"):
        raise RuntimeError("Instala XcodeGen para generar Wearables.xcodeproj")
    subprocess.run(["xcodegen", "generate", "--spec", "project.json"], cwd=HERE, check=True)
    sdk = "iphonesimulator" if simulator else "iphoneos"
    destination = "generic/platform=iOS Simulator" if simulator else "generic/platform=iOS"
    subprocess.run(["xcrun", "--sdk", sdk, "--show-sdk-version"], check=True)
    with tempfile.TemporaryDirectory(prefix="kit unsigned ") as tmp:
        base = Path(tmp)
        for scheme in config["schemes"]:
            root = base / scheme
            cmd = ["xcodebuild", "-project", "Wearables.xcodeproj", "-scheme", scheme,
                   "-configuration", "Debug", "-destination", destination,
                   "-derivedDataPath", str(root), "-clonedSourcePackagesDirPath", str(base / "Packages"),
                   "CODE_SIGNING_ALLOWED=NO", "CODE_SIGNING_REQUIRED=NO", "build"]
            subprocess.run(cmd, check=True, cwd=HERE)
            copied = root / "Build" / "Products" / ("Debug-" + sdk) / (scheme + ".app") / "journal.html"
            folder, page, _ = PROJECTS[scheme]
            if copied.read_bytes() != (siblings / folder / "dist" / page).read_bytes():
                raise RuntimeError(f"{scheme} contiene un HTML distinto")
            print(scheme, sdk, "PASS")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--prefix", default="dev.alvarovillalba.field")
    parser.add_argument("--siblings", type=Path, default=HERE.parent.parent)
    parser.add_argument("--simulator", action="store_true")
    args = parser.parse_args()
    try:
        check(args.siblings.resolve(), args.prefix, args.simulator)
    except (OSError, RuntimeError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
