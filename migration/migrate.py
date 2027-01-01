#!/usr/bin/env python3
"""Verify an extraction and prepare a reviewable consumer change. Offline."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys


HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
PINS = json.loads((HERE / "origins.json").read_bytes())
SOURCES = PINS["sources"]


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def git(repo, *args, data=None):
    result = subprocess.run(["git", "-C", str(repo), *args], input=data, capture_output=True)
    if result.returncode:
        raise ValueError(result.stderr.decode(errors="replace").strip() or "git check failed")
    return result.stdout


def blob(raw):
    return hashlib.sha1(f"blob {len(raw)}\0".encode() + raw, usedforsecurity=False).hexdigest()


def audit():
    for source in SOURCES.values():
        for path, origin in source["copies"].items():
            file = ROOT / path
            require(not file.is_symlink() and blob(file.read_bytes()) == source["origins"][origin],
                    f"Kit changed since extraction: {path}")
    model = PINS["wear_models"]
    require(hashlib.sha256((ROOT / model["path"]).read_bytes()).hexdigest() == model["sha256"],
            "Wear OS models changed")
    for name, pin in PINS["patches"].items():
        require(hashlib.sha256((HERE / name).read_bytes()).hexdigest() == pin, f"Patch changed: {name}")


def check_source(repo, consumer):
    require(Path(git(repo, "rev-parse", "--show-toplevel").decode().strip()).resolve() == repo,
            "Use the checkout root")
    require(not git(repo, "status", "--porcelain", "--untracked-files=all"),
            "Use an isolated clean checkout")
    require(git(repo, "config", "--get", "--default", "true", "core.symlinks").strip() != b"false",
            "Symbolic links required")
    require(not (repo / "vendor").is_symlink(), "Unexpected linked vendor directory")
    source = SOURCES[consumer]
    for path, expected in source["origins"].items():
        file = repo / path
        require(file.is_file() and not file.is_symlink() and blob(file.read_bytes()) == expected,
                f"Origin mismatch: {path}")
        require(git(repo, "rev-parse", f"HEAD:{path}").decode().strip() == expected,
                f"Origin is not the tracked revision: {path}")
    if consumer == "smart-agents":
        model = PINS["wear_models"]
        lines = (repo / model["owner"]).read_bytes().splitlines()
        extracted = b"\n".join([lines[0], b"", *(line for line in lines if line.startswith(b"data class "))]) + b"\n"
        require(extracted == (ROOT / model["path"]).read_bytes(), "Wear models diverged")
        folders = ["packages/apple-core"]
    else:
        folders = ["Sources/BoardCore", "Tests/BoardCoreTests"]
    for directory in folders:
        for file in (repo / directory).rglob("*"):
            require(not file.is_symlink() and (file.is_dir() or
                    file.relative_to(repo).as_posix() in source["origins"]),
                    f"Unmigrated or ignored file in {directory}. Use a fresh checkout")


def submodule_patch(url, revision):
    require(re.fullmatch(r"https://github\.com/[a-zA-Z0-9._-]+/[a-zA-Z0-9._-]+", url),
            "Use the HTTPS GitHub URL of the published kit")
    require(re.fullmatch(r"[a-f0-9]{40}", revision), "Expected a full immutable commit ID")
    # Check the package contents of the actual selected commit, not a branch name.
    require(Path(git(ROOT, "rev-parse", "--show-toplevel").decode().strip()).resolve() == ROOT,
            "Run from the Wearables Kit Git checkout")
    paths = [k for source in SOURCES.values() for k in source["copies"]]
    for path in paths + [PINS["wear_models"]["path"]]:
        require(git(ROOT, "show", f"{revision}:{path}") == (ROOT / path).read_bytes(),
                f"Kit revision mismatch: {path}")
    return f"""diff --git a/.gitmodules b/.gitmodules
new file mode 100644
--- /dev/null
+++ b/.gitmodules
@@ -0,0 +1,3 @@
+[submodule "wearables-kit"]
+\tpath = vendor/wearables-kit
+\turl = {url}
diff --git a/vendor/wearables-kit b/vendor/wearables-kit
new file mode 160000
index {'0' * 40}..{revision}
--- /dev/null
+++ b/vendor/wearables-kit
@@ -0,0 +1 @@
+Subproject commit {revision}
""".encode()


def prepare(consumer, repo, *, url=None, revision=None):
    audit()
    check_source(repo, consumer)
    patch = (HERE / f"{consumer}.patch").read_bytes()
    if url is not None or revision is not None:
        require(url and revision, "Both URL and revision are required")
        require(not (repo / ".gitmodules").exists(), "Existing submodules need manual integration")
        marker = b"diff --git a/vendor/wearables-kit b/vendor/wearables-kit\n"
        require(patch.count(marker) == 1, "Unexpected local patch")
        patch = patch.split(marker)[0] + submodule_patch(url, revision)
        if consumer == "smart-agents":
            patch += (HERE / "smart-agents-checkout.patch").read_bytes()
    else:
        require((repo.parent / "wearables-kit").resolve() == ROOT,
                "Local mode needs the kit beside the consumer under the name wearables-kit")
    git(repo, "apply", "--index", "--check", "--whitespace=error-all", "-", data=patch)
    return patch


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("consumer", choices=["audit", *SOURCES])
    parser.add_argument("checkout", type=Path, nargs="?")
    parser.add_argument("--kit-url")
    parser.add_argument("--kit-revision")
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--apply", action="store_true", help="stage the checked patch in a clean checkout")
    action.add_argument("--output", type=Path, help="write the checked patch to a new file")
    args = parser.parse_args()
    try:
        if args.consumer == "audit":
            audit()
            print("Extraction and patch hashes match origins.json")
            return 0
        if args.checkout is None:
            parser.error("Provide the original checkout")
        repo = args.checkout.resolve()
        patch = prepare(args.consumer, repo, url=args.kit_url, revision=args.kit_revision)
        if args.apply:
            git(repo, "apply", "--index", "--whitespace=error-all", "-", data=patch)
            git(repo, "diff", "--cached", "--check")
            print("Staged. Review git diff --cached before committing.")
            if args.kit_url:
                print("After confirming the remote URL, initialize the pinned vendor/wearables-kit submodule.")
        elif args.output:
            with args.output.open("xb") as target:
                target.write(patch)
        else:
            print("Dry run passed. No files written.")
    except (OSError, ValueError) as error:
        print(str(error), file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
