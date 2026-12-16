"""Stage a self-contained local layout. Each binary is ad-hoc signed on this Mac."""
from pathlib import Path
import argparse
import hashlib
import os
import plistlib
import shutil
import subprocess
import tempfile
import uuid

project = Path(__file__).resolve().parents[1]
build = project / ".build"

def run(*cmd):
    subprocess.run(list(cmd), check=True, cwd=project)

def same(a, b):
    """A path with two slashes at the start, which Path keeps, is the same as with one, as the plugin writes it.
    A path without a slash at the start is relative to the link, and so another place."""
    a, b = str(a), str(b)
    if not (a.startswith("/") and b.startswith("/")):
        return a == b
    return "/" + a.lstrip("/") == "/" + b.lstrip("/")

def link(destination, target, permitted):
    if destination.is_symlink():
        if not permitted(Path(os.readlink(destination))):
            raise SystemExit(f"保留原有連結，未覆寫 {destination}")
    elif destination.exists():
        raise SystemExit(f"保留原有檔案，未覆寫 {destination}")
    pending = destination.with_name(".che-vpn-" + uuid.uuid4().hex)
    pending.symlink_to(target)
    os.replace(pending, destination)

def sign(path, name):
    run("/usr/bin/codesign", "--force", "--sign", "-", "--identifier", name, path)

def assemble(root):
    # Never combine a stale agent with a new tunnel helper while a release build is running.
    components = {
        "che-vpn": ["VPNCore", "CheVPN"],
        "che-vpn-login": ["VPNCore", "CheVPNLogin", "NativePulse", "LocalChannel"],
        "che-vpn-tunnel": ["CheVPNTunnel", "NativePulse", "LocalChannel"],
    }
    for binary, modules in components.items():
        sources = [src for component in modules for src in (project / "Sources" / component).rglob("*")
                   if src.suffix in {".swift", ".c", ".h"}]
        executable = build / "release" / binary
        if not executable.is_file() or max(x.stat().st_mtime for x in sources) > executable.stat().st_mtime:
            raise SystemExit("請先完成 swift build -c release。")
    app = root / "Che VPN.app"
    mac = app / "Contents/MacOS"
    mac.mkdir(parents=True)
    resources = app / "Contents/Resources"
    resources.mkdir()
    shutil.copyfile(project / "Resources/CheVPN.icns", resources / "CheVPN.icns")
    for name, out in [("che-vpn", root), ("che-vpn-login", mac)]:
        target = out / name
        shutil.copyfile(build / "release" / name, target)
        target.chmod(0o755)
    helper = mac / "che-vpn-tunnel"
    shutil.copyfile(build / "release" / "che-vpn-tunnel", helper)
    helper.chmod(0o755)
    version = subprocess.check_output([root / "che-vpn", "--version"], text=True).split()[1]
    info = {
        "CFBundleDevelopmentRegion": "zh_TW", "CFBundleName": "Che VPN",
        "CFBundleDisplayName": "Che VPN", "CFBundlePackageType": "APPL", "CFBundleIconFile": "CheVPN.icns",
        "CFBundleExecutable": "che-vpn-login", "CFBundleIdentifier": "org.psychquant.che-vpn.login",
        "CFBundleShortVersionString": version, "CFBundleVersion": "5",
        "NSHighResolutionCapable": True, "LSMinimumSystemVersion": "14.0",
        "NSPrincipalClass": "NSApplication", "NSSupportsAutomaticTermination": False,
        "NSSupportsSuddenTermination": False,
    }
    with (app / "Contents/Info.plist").open("wb") as f:
        plistlib.dump(info, f)
    sign(helper, "org.psychquant.che-vpn.tunnel")
    sign(root / "che-vpn", "org.psychquant.che-vpn.cli")
    sign(app, info["CFBundleIdentifier"])
    run("/usr/bin/python3", "scripts/test_bundle.py", root)

def install(root):
    local = Path.home() / ".local"
    base = local / "libexec"
    dest = base / root.name
    active = base / "che-vpn"
    cli = local / "bin" / "che-vpn"
    base.mkdir(exist_ok=True, parents=True)
    cli.parent.mkdir(exist_ok=True, parents=True)
    if not dest.exists():
        shutil.copytree(root, dest)
    run("/usr/bin/python3", "scripts/test_bundle.py", dest)
    link(active, dest, lambda p: same(p.parent, base) and p.name.startswith("che-vpn-build-"))
    link(cli, active / "che-vpn", lambda p: same(p, active / "che-vpn"))
    print(f"已安裝 {cli}")

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--install", action="store_true")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(dir=build) as temp:
        root = Path(temp) / "output"
        assemble(root)
        digest = hashlib.sha256()
        for path in sorted(root.rglob("*")):
            if path.is_file():
                digest.update(path.relative_to(root).as_posix().encode())
                digest.update(path.read_bytes())
        artifact = build / ("che-vpn-build-" + digest.hexdigest()[:16])
        if not artifact.exists():
            root.rename(artifact)
        link(build / "package", artifact, lambda p: p.parent == build and p.name.startswith("che-vpn-build-"))
    if args.install:
        install(artifact)
