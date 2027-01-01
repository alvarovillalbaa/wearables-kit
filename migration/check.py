#!/usr/bin/env python3
"""Rehearse both migration modes on isolated copies, without signing or network."""
import argparse
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from migrate import HERE, PINS, ROOT, SOURCES, audit, git, require


def snapshot(path):
    git(path, "init", "-q")
    git(path, "add", "-A")
    git(path, "-c", "user.email=fixture@example.invalid", "-c", "user.name=Fixture",
        "commit", "-qm", "source fixture")
    return git(path, "rev-parse", "HEAD").decode().strip()


def run(originals):
    audit()
    with tempfile.TemporaryDirectory() as temporary:
        work = Path(temporary)
        kit = work / "wearables-kit"
        for path in [k for source in SOURCES.values() for k in source["copies"]] + [
                PINS["wear_models"]["path"]]:
            (kit / path).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / path, kit / path)
        shutil.copytree(HERE, kit / "migration", ignore=shutil.ignore_patterns("__pycache__"))
        revision = snapshot(kit)
        git(kit, "diff", "--check", "--root", "HEAD^!")
        for consumer, source in SOURCES.items():
            repo = work / consumer
            for path in source["origins"]:
                (repo / path).parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(originals / consumer / path, repo / path)
            # A pre-existing unrelated editor fixture must survive both migrations.
            sentinel = repo / "Tests/EditorChecks/preserved.txt"
            sentinel.parent.mkdir(parents=True, exist_ok=True)
            sentinel.write_text("unchanged")
            snapshot(repo)
            cli = [sys.executable, "-B", str(kit / "migration/migrate.py"), consumer, str(repo)]
            for remote in (False, True):
                args = cli.copy()
                if remote:
                    args += ["--kit-url", "https://github.com/example/wearables-kit.git",
                             "--kit-revision", revision]
                patch = work / f"{consumer}-{remote}.patch"
                subprocess.run([*args, "--output", str(patch)], check=True)
                require(not git(repo, "status", "--porcelain"), "export changed checkout")
                subprocess.run([*args, "--apply"], check=True, stdout=subprocess.PIPE)
                git(repo, "diff", "--cached", "--check")
                vendor = repo / "vendor/wearables-kit"
                if remote:
                    link = git(repo, "ls-files", "-s", "vendor/wearables-kit")
                    require(link.startswith(f"160000 {revision} ".encode()), "submodule not pinned")
                    # Place known files directly at the gitlink. No remote or GitHub token.
                    git(repo, "clone", "-q", "--local", str(kit), str(vendor))
                    if consumer == "smart-agents":
                        ci = (repo / ".github/workflows/ci.yml").read_text()
                        require("submodules: true" in ci and "swift test --package-path packages/apple-core" in ci,
                                "workflow check lost")
                for path, origin in source["copies"].items():
                    if origin != "LICENSE":
                        require((repo / origin).resolve() == (vendor / path).resolve(), "non-shared source")
                        require((repo / origin).read_bytes() == (kit / path).read_bytes(), "changed source")
                if consumer == "smart-agents":
                    models = PINS["wear_models"]
                    api = repo / models["owner"]
                    require(api.with_name("WearModels.kt").read_bytes() == (kit / models["path"]).read_bytes(),
                            "Kotlin extraction missing")
                    require("data class " not in api.read_text(), "duplicated models")
                require(sentinel.read_text() == "unchanged", "unrelated file modified")
                if remote:
                    # Only this disposable, test-owned local clone is removed.
                    shutil.rmtree(vendor)
                git(repo, "apply", "--index", "--reverse", "--check", str(patch))
                git(repo, "apply", "--index", "--reverse", str(patch))
                require(not git(repo, "status", "--porcelain"), "reverse patch left a delta")
                print(consumer, "pinned" if remote else "local", "PASS")
            sentinel.write_text("dirty")
            result = subprocess.run([*cli, "--apply"], capture_output=True)
            require(result.returncode == 2 and sentinel.read_text() == "dirty" and
                    not git(repo, "diff", "--cached", "--name-only"), "dirty checkout modified")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("originals", type=Path, help="parent of original smart-agents and spatial-whiteboard")
    run(parser.parse_args().originals)
