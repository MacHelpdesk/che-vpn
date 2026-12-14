"""Exercise the native IPC without admin rights, real credentials, or a network connection."""
from pathlib import Path
import tempfile
import subprocess

root = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as build:
    out = str(Path(build) / "channel-test")
    subprocess.run(["xcrun", "clang", "-Wall", "-Wextra", "-Werror", "-std=c11", "-D_DARWIN_C_SOURCE",
                    "-I", "Sources/LocalChannel/include", "Sources/LocalChannel/channel.c",
                    "Tests/Native/channel_test.c", "-o", out], cwd=root, check=True)
    subprocess.run([out], check=True, timeout=10)

    tunnel = str(Path(build) / "che-vpn-tunnel")
    subprocess.run(["/bin/sh", "scripts/build_tunnel.sh", tunnel], cwd=root, check=True)
    check = subprocess.run([tunnel, "--check"], capture_output=True, timeout=8)
    assert check.returncode == 0, "OpenConnect or vpnc-script validation failed"
    assert check.stdout.strip() == b"che-vpn/2", "native helper did not confirm its IPC version"
    invalid = subprocess.run([tunnel, "0", "0", "/tmp/no"], capture_output=True, timeout=8)
    assert invalid.returncode != 0 and not invalid.stdout
    print("Tunnel validation and offline OpenConnect initialization OK")
