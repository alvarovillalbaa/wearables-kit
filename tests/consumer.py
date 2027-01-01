"""Compile and run one fresh Swift package importing every product. No DAT dependency."""
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PRODUCTS = ["AgentHubCore", "AgentHubWidgetModel", "AgentHubUI", "BoardCore"]


def run():
    with tempfile.TemporaryDirectory(prefix="wearables consumer ") as tmp:
        base = Path(tmp)
        (base / "wearables-kit").symlink_to(ROOT, target_is_directory=True)
        client = base / "Sample"
        src = client / "Sources" / "Sample"
        src.mkdir(parents=True)
        deps = ",\n".join(f'.product(name: "{name}", package: "wearables-kit")' for name in PRODUCTS)
        (client / "Package.swift").write_text(f"""// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "Sample", platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../wearables-kit")],
    targets: [.executableTarget(name: "Sample", dependencies: [{deps}])])
""")
        (src / "main.swift").write_text("""
import AgentHubCore
import AgentHubWidgetModel
import AgentHubUI
import BoardCore

let status = RunStatus.running
_ = RunStatusBadge(status: status)
precondition(!WidgetSnapshot.unpaired.paired)
precondition(BoardRect(width: 8, height: 6).center == BoardPoint(x: 4, y: 3))
print("Swift consumer OK")
""")
        env = os.environ.copy()
        env.setdefault("CLANG_MODULE_CACHE_PATH", str(base / "clang"))
        env.setdefault("SWIFTPM_MODULECACHE_OVERRIDE", str(base / "clang"))
        command = ["swift", "run", "--cache-path", str(base / "cache"),
                   "--config-path", str(base / "config"), "--security-path", str(base / "security")]
        if env.get("KIT_LOCAL_CLT") == "1":
            command.append("--disable-sandbox")
        subprocess.run([*command, "Sample"], cwd=client, env=env, check=True)


if __name__ == "__main__":
    run()
