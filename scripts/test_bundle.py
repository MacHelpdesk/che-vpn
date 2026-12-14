"""Verify a staged or installed build without opening the login page."""
import os
from pathlib import Path
import plistlib
import subprocess
import sys

root = Path(sys.argv[1]).expanduser()
cli = root / "che-vpn"
app = root / "Che VPN.app"
login = app / "Contents/MacOS/che-vpn-login"
tunnel = app / "Contents/MacOS/che-vpn-tunnel"
assert all(x.is_file() and os.access(x, os.X_OK) for x in (cli, login, tunnel)), "missing executable"
with (app / "Contents/Info.plist").open("rb") as f:
    info = plistlib.load(f)
assert info["CFBundleExecutable"] == login.name
icon = app / "Contents/Resources" / info.get("CFBundleIconFile", "missing.icns")
assert icon.is_file() and icon.read_bytes().startswith(b"icns"), "missing native app icon"
assert info["CFBundleIdentifier"] == "org.psychquant.che-vpn.login"
subprocess.run(["/usr/bin/codesign", "--verify", "--strict", "--deep", app], check=True)
subprocess.run(["/usr/bin/codesign", "--verify", "--strict", cli], check=True)
assert subprocess.check_output([tunnel, "--check"], timeout=8).strip() == b"che-vpn/3"
reject = subprocess.run([tunnel, "--prepare-pulse"], input=b"", capture_output=True, timeout=5)
assert reject.returncode == 64 and not reject.stdout and not reject.stderr
assert subprocess.check_output([login, "--check"], text=True, timeout=10).strip() == "Che VPN login ready"
assert subprocess.check_output([cli, "--version"], text=True).strip() == "che-vpn " + info["CFBundleShortVersionString"]
assert subprocess.run([login, "--session", "invalid"], timeout=8).returncode != 0
for executable in [cli, login, tunnel]:
    linked = subprocess.check_output(["otool", "-L", executable], text=True).lower()
    assert not any(name in linked for name in ("ivanti","pulse secure","openconnect","gnutls","/opt/homebrew/","/usr/local/"))
    if executable in (login,tunnel):
        assert "network.framework" in linked and "security.framework" in linked
    imports = subprocess.check_output(["nm", "-u", executable], text=True)
    assert ("_SecItemCopyMatching" in imports) == (executable == login)
    if executable == cli:
        assert "webkit.framework" not in linked and "openconnect." not in linked
    assert not (executable.stat().st_mode & 0o6022)
print("Bundle OK")
